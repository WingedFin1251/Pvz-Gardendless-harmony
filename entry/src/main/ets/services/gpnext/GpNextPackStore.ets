import { fileIo as fs } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';
import { BusinessError } from '@kit.BasicServicesKit';
import { GpNextFsService } from './GpNextFsService';
import { GpNextPathGuard } from './GpNextPathGuard';
import {
  GpNextCaptureResult, GpNextLocalPackEntry, GpNextOptions, GpNextPackFile, GpNextPackIndex,
  GpNextPackIndexEnvelope, GpNextPackIndexFile, GpNextSourceRef
} from './GpNextTypes';

export type GpNextPackLog = (line: string) => void;

/**
 * GP-Next 本地包存储：内容寻址的 installed 包目录与 packs 本地包源。
 * 不解析 Tauri 命令；移植自 GpNextBridge 的 gp_next_* 包存储分支。
 */
export class GpNextPackStore {
  private readonly pathGuard: GpNextPathGuard;
  private readonly fsService: GpNextFsService;
  private readonly logLine: GpNextPackLog;
  private readonly base64: util.Base64Helper = new util.Base64Helper();
  private readonly root: string;

  constructor(pathGuard: GpNextPathGuard, fsService: GpNextFsService, logLine: GpNextPackLog) {
    this.pathGuard = pathGuard;
    this.fsService = fsService;
    this.logLine = logLine;
    this.root = pathGuard.getRoot();
  }

  /** 列出 gp-next/packs 下本地包源的路径与大小-时间指纹。 */
  localPackageInventory(): GpNextLocalPackEntry[] {
    const inventory: GpNextLocalPackEntry[] = [];
    const packsDir: string = `${this.root}/packs`;
    try {
      if (fs.accessSync(packsDir)) {
        const names: string[] = fs.listFileSync(packsDir);
        for (let index = 0; index < names.length; index++) {
          const name: string = names[index];
          const full: string = `${packsDir}/${name}`;
          try {
            const info = fs.statSync(full);
            // 指纹只用于"是否变化"的相等比较：大小 + 修改时间（毫秒）
            inventory.push({
              path: `gp-next/packs/${name}`,
              fingerprint: `${info.size}-${Math.floor(info.mtime * 1000)}`
            });
          } catch (statErr) {
            console.warn(`[gp-next-bridge] 读取本地包信息失败: ${full}`);
          }
        }
      }
    } catch (listErr) {
      console.warn(`[gp-next-bridge] 列本地包目录失败: ${errText(listErr as Object)}`);
    }
    return inventory;
  }

  /** 删除模组卸载后遗留的本地包源；只允许删 packs/ 下的内容，失败只留痕不抛错。 */
  removeLocalSources(rawSources: Object[]): string[] {
    const removed: string[] = [];
    for (let index = 0; index < rawSources.length; index++) {
      const entry: Object = rawSources[index];
      // 0.16.31 传的是 `[{path, fingerprint}]`；早期实现传纯字符串，两种都兼容
      let source: string = '';
      if (typeof entry === 'string') {
        source = entry as string;
      } else if (entry !== null && entry !== undefined) {
        const reference = entry as GpNextSourceRef;
        source = reference.path ? reference.path : '';
      }
      if (source.length === 0) {
        continue;
      }
      // `gp-next/` 长 8 个字符（含末尾斜杠），少截一位会残留前导 `/` 并误判为越界跳过。
      const relative: string = source.startsWith('gp-next/') ? source.substring(8) : source;
      // 只允许删 packs/ 下的内容：存档、配置、关卡库一律不碰
      if (!relative.startsWith('packs/')) {
        this.logLine(`[remove-sources-skip] ${source}`);
        continue;
      }
      const full: string = `${this.root}/${relative}`;
      try {
        if (fs.accessSync(full)) {
          this.fsService.removePath(full, true);
          removed.push(source);
          this.logLine(`[remove-sources] ${source}`);
        } else {
          this.logLine(`[remove-sources-miss] ${source}`);
        }
      } catch (removeErr) {
        this.logLine(`[remove-sources-fail] ${source}: ${errText(removeErr as Object)}`);
      }
    }
    return removed;
  }

  /**
   * 读取已安装包索引。
   * 返回结构必须是 `{ index: { digest, files: [{path, length}] }, eager: [] }`：
   * 负载的重建函数按 `{index, eager}` 解包，直接返回 `{digest, files}` 会触发
   * `Installed package is corrupt`。缺失或 digest 为空时返回 null。
   * @throws { BusinessError } 文件系统调用失败时向上抛出，由 invoke 统一转成失败响应
   */
  readPackageIndex(digest: string): GpNextPackIndexEnvelope | null {
    if (digest.length === 0) {
      return null;
    }
    const packDir: string = this.pathGuard.packDirOf(digest);
    if (!fs.accessSync(packDir)) {
      this.logLine(`[index-miss] digest=${digest} dir=${packDir}`);
      return null;
    }
    const entries: GpNextPackIndexFile[] = [];
    this.collectIndexFiles(packDir, '', entries, 0);
    const index: GpNextPackIndex = { digest: digest, files: entries };
    this.logLine(`[index] digest=${digest} dir=${packDir} files=${entries.length}`);
    const wrapped: GpNextPackIndexEnvelope = { index: index, eager: [] };
    return wrapped;
  }

  /**
   * 读取已安装包的顶层文件（path + base64）；目录不存在或读取失败返回 null。
   * 注意这里只列顶层文件（目录跳过），与历史桥行为保持一致。
   * @throws { BusinessError } 文件系统调用失败时向上抛出，由 invoke 统一转成失败响应
   */
  readInstalledPack(digest: string): GpNextPackFile[] | null {
    const packDir: string = this.pathGuard.packDirOf(digest);
    if (digest.length === 0 || !fs.accessSync(packDir)) {
      return null;
    }
    const files: GpNextPackFile[] = [];
    try {
      const names: string[] = fs.listFileSync(packDir);
      for (let index = 0; index < names.length; index++) {
        const name: string = names[index];
        const full: string = `${packDir}/${name}`;
        const info = fs.statSync(full);
        if (!info.isFile()) {
          continue;
        }
        files.push({ path: name, base64: this.base64.encodeToStringSync(this.fsService.readBytes(full)) });
      }
    } catch (readErr) {
      console.warn(`[gp-next-bridge] 读取已安装包失败: ${errText(readErr as Object)}`);
      return null;
    }
    this.logLine('[pack] digest=' + digest + ' files=' + files.length + ' dir=' + packDir);
    return files;
  }

  /**
   * 读取已安装包内的单个文件字节（相对路径经 PathGuard 限制在沙箱内）。
   * @throws { BusinessError } 文件系统调用失败时向上抛出，由 invoke 统一转成失败响应
   */
  readPackageFile(digest: string, relative: string): Uint8Array {
    const full: string = `${this.pathGuard.packDirOf(digest)}/${relative}`;
    const resolved: string = this.pathGuard.resolve(full, undefined);
    return this.fsService.readBytes(resolved);
  }

  /**
   * 安装本地包：把 files 写入内容寻址的 installed/<digest>/ 目录。
   * @throws { BusinessError } 文件系统调用失败时向上抛出，由 invoke 统一转成失败响应
   */
  installPack(digest: string, files: GpNextPackFile[]): void {
    if (digest.length === 0) {
      return;
    }
    const packDir: string = this.pathGuard.packDirOf(digest);
    this.fsService.ensureDir(packDir);
    for (let index = 0; index < files.length; index++) {
      const entry: GpNextPackFile = files[index];
      const relative: string = entry.path.replace(/^\/+/, '');
      if (relative.length === 0) {
        continue;
      }
      const target: string = this.pathGuard.resolve(`${packDir}/${relative}`, undefined);
      this.fsService.ensureDir(this.pathGuard.dirname(target));
      const bytes: Uint8Array = this.base64.decodeSync(entry.base64);
      const file = fs.openSync(target, fs.OpenMode.CREATE | fs.OpenMode.READ_WRITE | fs.OpenMode.TRUNC);
      try {
        fs.writeSync(file.fd, bytes.buffer as ArrayBuffer);
      } finally {
        fs.closeSync(file);
      }
    }
    console.info(`[gp-next-bridge] 已安装本地包 ${digest}（${files.length} 个文件）`);
    this.logLine(`[install] digest=${digest} files=${files.length} dir=${packDir}`);
  }

  /**
   * 安装原生暂存快照：逐文件做内核级 copyFileSync，不把内容编码成 base64 过桥。
   * 先在 installed/ 的同级临时目录准备，全部成功后再 rename 发布。
   * @returns 已存在同 digest 包时为 true（reused）
   */
  installPreparedSnapshot(digest: string, entries: GpNextPreparedInstallEntry[]): boolean {
    if (digest.length === 0) {
      throw new Error('安装大包失败: digest 为空');
    }
    const packDir: string = this.pathGuard.packDirOf(digest);
    if (fs.accessSync(packDir)) {
      this.logLine(`[install-native-reuse] digest=${digest} dir=${packDir}`);
      return true;
    }
    const installedDir: string = this.pathGuard.dirname(packDir);
    this.fsService.ensureDir(installedDir);
    const tempDir: string =
      `${installedDir}/.pending-native-${Date.now()}-${Math.floor(Math.random() * 1000000)}`;
    this.fsService.ensureDir(tempDir);
    let published: boolean = false;
    try {
      for (let index = 0; index < entries.length; index++) {
        const entry: GpNextPreparedInstallEntry = entries[index];
        const relative: string = entry.path.replace(/^\/+/, '');
        if (relative.length === 0) {
          continue;
        }
        const target: string = this.pathGuard.resolve(`${tempDir}/${relative}`, undefined);
        this.fsService.ensureDir(this.pathGuard.dirname(target));
        fs.copyFileSync(entry.source, target);
      }
      try {
        fs.renameSync(tempDir, packDir);
      } catch (renameErr) {
        if (fs.accessSync(packDir)) {
          this.logLine(`[install-native-reuse] digest=${digest} dir=${packDir}`);
          return true;
        }
        throw renameErr as Error;
      }
      published = true;
      console.info(`[gp-next-bridge] 已原生安装大包 ${digest}（${entries.length} 个文件）`);
      this.logLine(`[install-native] digest=${digest} files=${entries.length} dir=${packDir}`);
      return false;
    } catch (installErr) {
      console.warn(`[gp-next-bridge] 原生安装大包失败: ${errText(installErr as Object)}`);
      throw installErr as Error;
    } finally {
      if (!published) {
        try {
          if (fs.accessSync(tempDir)) {
            this.fsService.removeDirectoryRecursive(tempDir);
          }
        } catch (cleanupErr) {
          console.warn(`[gp-next-bridge] 清理安装临时目录失败: ${tempDir}`);
        }
      }
    }
  }

  /**
   * 抓取本地包源：目录返回递归文件列表，单个文件返回 zip 的 base64；越界返回空结果。
   * @throws { BusinessError } 文件系统调用失败时向上抛出，由 invoke 统一转成失败响应
   */
  captureLocalPack(source: string): GpNextCaptureResult {
    const captured: GpNextCaptureResult = { zip: null, files: [] };
    if (source.length === 0) {
      return captured;
    }
    let resolved: string;
    try {
      const options: GpNextOptions = { baseDir: 14 };
      resolved = this.pathGuard.resolve(source, options);
    } catch (resolveErr) {
      console.warn(`[gp-next-bridge] capture 路径越界: ${source}`);
      return captured;
    }
    if (!fs.accessSync(resolved)) {
      return captured;
    }
    const info = fs.statSync(resolved);
    if (info.isFile()) {
      captured.zip = this.base64.encodeToStringSync(this.fsService.readBytes(resolved));
      return captured;
    }
    const collected: GpNextPackFile[] = [];
    this.collectFiles(resolved, '', collected, 0);
    captured.files = collected;
    return captured;
  }

  /** 递归收集索引文件（深度上限 12、文件数上限 4000）。 */
  private collectIndexFiles(dir: string, prefix: string, out: GpNextPackIndexFile[], depth: number): void {
    if (depth > 12 || out.length >= 4000) {
      return;
    }
    let names: string[];
    try {
      names = fs.listFileSync(dir);
    } catch (listErr) {
      return;
    }
    for (let index = 0; index < names.length; index++) {
      if (out.length >= 4000) {
        return;
      }
      const name: string = names[index];
      const full: string = `${dir}/${name}`;
      const relative: string = prefix.length === 0 ? name : `${prefix}/${name}`;
      try {
        const info = fs.statSync(full);
        if (info.isDirectory()) {
          this.collectIndexFiles(full, relative, out, depth + 1);
        } else if (info.isFile()) {
          out.push({ path: relative, length: info.size });
        }
      } catch (statErr) {
        continue;
      }
    }
  }

  /** 递归收集包内文件及 base64 内容（深度上限 8、文件数上限 4000）。 */
  private collectFiles(dir: string, prefix: string, out: GpNextPackFile[], depth: number): void {
    if (depth > 8 || out.length >= 4000) {
      return;
    }
    let names: string[];
    try {
      names = fs.listFileSync(dir);
    } catch (listErr) {
      return;
    }
    for (let index = 0; index < names.length; index++) {
      if (out.length >= 4000) {
        return;
      }
      const name: string = names[index];
      const full: string = `${dir}/${name}`;
      const relative: string = prefix.length === 0 ? name : `${prefix}/${name}`;
      try {
        const info = fs.statSync(full);
        if (info.isDirectory()) {
          this.collectFiles(full, relative, out, depth + 1);
        } else if (info.isFile()) {
          out.push({ path: relative, base64: this.base64.encodeToStringSync(this.fsService.readBytes(full)) });
        }
      } catch (statErr) {
        continue;
      }
    }
  }
}

function errText(err: Object): string {
  const businessError = err as BusinessError;
  if (businessError && businessError.message) {
    return businessError.message;
  }
  return String(err);
}

export interface GpNextPreparedInstallEntry {
  path: string;
  source: string;
}
