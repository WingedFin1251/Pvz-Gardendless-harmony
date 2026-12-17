import { fileIo as fs } from '@kit.CoreFileKit';
import fileUri from '@ohos.file.fileuri';
import { BusinessError, zlib } from '@kit.BasicServicesKit';
import { GpNextFsService } from './GpNextFsService';
import { GpNextPathGuard } from './GpNextPathGuard';

function errorText(err: Object): string {
  const businessError = err as BusinessError;
  if (businessError && businessError.message) {
    return businessError.message;
  }
  return String(err);
}

/**
 * GP-Next 包导入与文件复制：单文件补丁、本地 zip 数据包导入，以及从选择器 URI 复制文件/文件夹。
 * 不解析 Tauri 命令；保留 GpNextBridge 公开 importPackages 入口。
 */
export class GpNextPackageImporter {
  private readonly pathGuard: GpNextPathGuard;
  private readonly fsService: GpNextFsService;
  private readonly root: string;
  private readonly incomingDir: string;

  constructor(pathGuard: GpNextPathGuard, fsService: GpNextFsService) {
    this.pathGuard = pathGuard;
    this.fsService = fsService;
    this.root = pathGuard.getRoot();
    this.incomingDir = pathGuard.getIncomingDir();
  }

  /**
   * 导入用户选中的数据包（.zip）与单文件补丁（.json/.json5）。
   * 移动端没有"数据包目录"可让用户丢文件，只能由壳层代劳。
   */
  async importPackages(uris: string[]): Promise<string> {
    let imported = 0;
    const failures: string[] = [];
    for (const uri of uris) {
      const name = this.fileNameOf(uri);
      try {
        const lower = name.toLowerCase();
        if (lower.endsWith('.json') || lower.endsWith('.json5')) {
          const destination = this.uniquePath(`${this.root}/patches`, name);
          this.copyPath(uri, destination);
          imported++;
          console.info(`[gp-next-bridge] 单文件补丁已导入: ${destination}`);
        } else if (lower.endsWith('.zip')) {
          await this.importArchive(uri, name);
          imported++;
        } else {
          throw new Error('仅支持 .zip / .json / .json5');
        }
      } catch (err) {
        failures.push(`${name}: ${errorText(err as Object)}`);
      }
    }
    if (failures.length === 0) {
      return imported > 0 ? `已导入 ${imported} 个数据包` : '没有可导入的文件';
    }
    console.error(`[gp-next-bridge] 导入失败: ${failures.join(' | ')}`);
    return `成功 ${imported} 个，失败 ${failures.length} 个：${failures.join('；')}`;
  }

  /**
   * @throws { BusinessError } 文件系统调用失败时向上抛出，由 invoke 统一转成失败响应
   */
  private async importArchive(uri: string, name: string): Promise<void> {
    const incoming = `${this.incomingDir}/${Date.now()}-${name}`;
    const staging = `${this.incomingDir}/unzip-${Date.now()}`;
    this.copyPath(uri, incoming);
    try {
      this.fsService.ensureDir(staging);
      // GP-Next 支持"文件夹形式"的数据包，所以这里直接解压成目录，省掉重写 zip 的麻烦
      await zlib.decompressFile(incoming, staging);
      this.flattenPack(staging);
      if (!fs.accessSync(`${staging}/pack.json`)) {
        throw new Error('压缩包内缺少 pack.json（既不在根目录，也不在唯一的单层目录下）');
      }
      const destination = this.uniquePath(`${this.root}/packs`, name.replace(/\.zip$/i, ''));
      fs.renameSync(staging, destination);
      console.info(`[gp-next-bridge] 数据包已导入: ${destination}`);
    } catch (err) {
      this.fsService.safeRemove(staging);
      throw err as Error;
    } finally {
      this.fsService.safeRemove(incoming);
    }
  }

  /**
   * 兼容"整个包被套在一层目录里"的压缩包：把内容提上来。
   * @throws { BusinessError } 文件系统调用失败时向上抛出，由 invoke 统一转成失败响应
   */
  private flattenPack(staging: string): void {
    if (fs.accessSync(`${staging}/pack.json`)) {
      return;
    }
    const children: string[] = fs.listFileSync(staging)
      .filter((item: string) => item !== '__MACOSX' && item !== '.DS_Store');
    if (children.length !== 1) {
      return;
    }
    const wrapper = `${staging}/${children[0]}`;
    let isWrapper = false;
    try {
      isWrapper = fs.lstatSync(wrapper).isDirectory() && fs.accessSync(`${wrapper}/pack.json`);
    } catch (err) {
      isWrapper = false;
    }
    if (!isWrapper) {
      return;
    }
    for (const item of fs.listFileSync(wrapper)) {
      fs.renameSync(`${wrapper}/${item}`, `${staging}/${item}`);
    }
    fs.rmdirSync(wrapper);
    this.fsService.safeRemove(`${staging}/__MACOSX`);
    this.fsService.safeRemove(`${staging}/.DS_Store`);
  }

  /**
   * @throws { BusinessError } 文件系统调用失败时向上抛出，由 invoke 统一转成失败响应
   */
  uniquePath(directory: string, baseName: string): string {
    let candidate = `${directory}/${baseName}`;
    let index = 2;
    while (fs.accessSync(candidate) && index <= 99) {
      candidate = `${directory}/${baseName}-${index}`;
      index++;
    }
    // 99 次都没找到空位：绝不能把已存在的路径返回给 copyPath（那边是 TRUNCATE，会静默覆盖用户文件）
    if (fs.accessSync(candidate)) {
      const stamp = Date.now();
      candidate = `${directory}/${baseName}-${stamp}`;
      let tieBreaker = 1;
      while (fs.accessSync(candidate) && tieBreaker <= 999) {
        candidate = `${directory}/${baseName}-${stamp}-${tieBreaker}`;
        tieBreaker++;
      }
      if (fs.accessSync(candidate)) {
        throw new Error(`无法为 ${baseName} 找到可用的唯一文件名`);
      }
      console.warn(`[gp-next-bridge] 同名文件已达上限，改用时间戳命名: ${candidate}`);
    }
    return candidate;
  }

  fileNameOf(uri: string): string {
    const withoutQuery = uri.split('?')[0];
    const segments = withoutQuery.split('/');
    const name = segments[segments.length - 1];
    try {
      return decodeURIComponent(name);
    } catch (err) {
      return name;
    }
  }

  /**
   * @throws { BusinessError } 文件系统调用失败时向上抛出，由 invoke 统一转成失败响应
   */
  copyPath(source: string, destination: string): void {
    // ⚠️ 只有目标是**沙箱路径**时才建父目录。目标是选择器给的 `file://docs/...` 时：
    //    · 父目录已存在（系统选择器保证），建目录纯属多余；
    //    · 那层权限只覆盖"这一个文件"，别去碰它的父目录。
    const isExternal: boolean = destination.startsWith('file://');
    if (!isExternal) {
      this.fsService.ensureDir(this.pathGuard.dirname(destination));
    }
    // 外部 URI：跨文件系统、不支持 rename ⇒ 直接写（WRITE_ONLY：picker 只授予"写"权限）
    // 沙箱目标：写同目录 tmp → 校验大小 → rename ⇒ 原子发布（RC-3）
    const tmpPath: string = isExternal ? destination : `${destination}.tmp-${Date.now()}`;
    const sourceFile = fs.openSync(source, fs.OpenMode.READ_ONLY);
    try {
      const destinationFile = fs.openSync(tmpPath,
        fs.OpenMode.WRITE_ONLY | fs.OpenMode.CREATE | fs.OpenMode.TRUNC);
      try {
        fs.copyFileSync(sourceFile.fd, destinationFile.fd);
      } finally {
        fs.closeSync(destinationFile);
      }
    } catch (copyErr) {
      if (!isExternal) {
        try {
          fs.unlinkSync(tmpPath);
        } catch (cleanupErr) {
          // 残留 tmp 由 P3 的 TTL 清理兜底
        }
      }
      throw copyErr as Error;
    } finally {
      fs.closeSync(sourceFile);
    }
    if (isExternal) {
      return;
    }
    let sourceSize: number = -1;
    let copiedSize: number = -1;
    try {
      sourceSize = fs.statSync(source).size;
    } catch (srcErr) {
      sourceSize = -1;
    }
    try {
      copiedSize = fs.statSync(tmpPath).size;
    } catch (dstErr) {
      copiedSize = -1;
    }
    if (sourceSize >= 0 && copiedSize !== sourceSize) {
      try {
        fs.unlinkSync(tmpPath);
      } catch (cleanupErr2) {
        // 忽略
      }
      throw new Error(`复制校验失败：源 ${sourceSize} 字节，副本 ${copiedSize} 字节`);
    }
    fs.renameSync(tmpPath, destination);
  }

  /**
   * 把用户选中的**整个目录**（picker 给的 uri）复制进沙箱的 incomingDir，返回复制后的沙箱路径。
   *
   * 踩过的坑：
   *  1) fs.copyFileSync(目录uri, 沙箱路径) ⇒ 13900002：copyFileSync 的 dest 也必须是 URI；
   *  2) fs.copy(目录uri, 不存在的目标uri) ⇒ 13900020 Invalid argument：
   *     目标 URI 必须指向**已存在**的目录，让系统把源目录**复制进去**（而不是当作"目标路径"）。
   * 所以这里固定复制进 incomingDir（存在），再把实际落地路径算出来返回给负载。
   * @throws { BusinessError } 复制失败时向上抛出，由 invoke 统一转成失败响应
   */
  async copyDirectoryFromUri(sourceUri: string, incomingParent: string): Promise<string> {
    const detail: string[] = [];
    const parentUri: string = fileUri.getUriFromPath(incomingParent);
    const src: string = sourceUri.endsWith('/') ? sourceUri.substring(0, sourceUri.length - 1) : sourceUri;
    const attempts: string[] = [];
    try {
      await fs.copy(src, parentUri);
      attempts.push('copy-intro-existing-ok');
    } catch (first) {
      detail.push(`copy(${src} → ${parentUri}) 失败: ${errorText(first as Object)}`);
      try {
        const parentWithSlash: string = parentUri.endsWith('/') ? parentUri : `${parentUri}/`;
        await fs.copy(`${src}/`, parentWithSlash);
        attempts.push('copy-with-trailing-slash-ok');
      } catch (second) {
        detail.push(`copy(${src}/ → ${parentUri}/) 失败: ${errorText(second as Object)}`);
        throw new Error(`复制文件夹失败（incoming=${incomingParent}）：${detail.join(' | ')}`);
      }
    }
    const landed: string = `${incomingParent}/${this.fileNameOf(src)}`;
    let exists = false;
    try {
      exists = fs.accessSync(landed);
    } catch (inner) {
      exists = false;
    }
    if (!exists) {
      // 个别实现会把目录内容直接铺进父目录，而不建同名子目录
      throw new Error(`复制文件夹失败：落地路径不存在（${landed}）；尝试=${attempts.join(',')}`);
    }
    return landed;
  }
}
