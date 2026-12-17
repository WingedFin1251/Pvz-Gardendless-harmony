import { fileIo as fs } from '@kit.CoreFileKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { GpNextPathGuard } from './GpNextPathGuard';
import { GpNextDirEntry, GpNextFileInfo, GpNextSettingsFile } from './GpNextTypes';

function errorText(err: Object): string {
  const businessError = err as BusinessError;
  if (businessError && businessError.message) {
    return businessError.message;
  }
  return String(err);
}

/**
 * GP-Next 文件系统基础能力：目录初始化、旧导出迁移、默认设置、读写/stat/列目录/删除。
 * 不解析 Tauri 命令，也不处理另存为登记；路径边界统一由 GpNextPathGuard 提供。
 */
export class GpNextFsService {
  private readonly pathGuard: GpNextPathGuard;
  private readonly baseDir: string;
  private readonly root: string;
  private readonly exportDir: string;
  private readonly incomingDir: string;

  constructor(pathGuard: GpNextPathGuard) {
    this.pathGuard = pathGuard;
    this.baseDir = pathGuard.getBaseDir();
    this.root = pathGuard.getRoot();
    this.exportDir = pathGuard.getExportDir();
    this.incomingDir = pathGuard.getIncomingDir();
  }

  /**
   * 一次性把旧版 `.exports/` 里残留的导出件搬进持久目录 `exports/`。
   * 旧版交付成功后就会删源，所以这里通常没什么可搬；搬不动的只记日志，不阻塞启动。
   */
  migrateLegacyExports(): void {
    const legacyDir: string = this.pathGuard.getLegacyExportDir();
    try {
      if (!fs.accessSync(legacyDir)) {
        return;
      }
      const names: string[] = fs.listFileSync(legacyDir);
      let moved: number = 0;
      for (let index = 0; index < names.length; index++) {
        const name: string = names[index];
        const from: string = `${legacyDir}/${name}`;
        try {
          if (!fs.statSync(from).isFile()) {
            continue;
          }
          this.ensureDir(this.exportDir);
          fs.renameSync(from, `${this.exportDir}/${name}`);
          moved++;
        } catch (moveErr) {
          console.warn(`[gp-next-bridge] 迁移旧导出件失败: ${name}`);
        }
      }
      if (moved > 0) {
        console.info(`[gp-next-bridge] 已迁移 ${moved} 个旧导出件到 ${this.exportDir}`);
      }
    } catch (err) {
      console.warn(`[gp-next-bridge] 旧导出目录迁移跳过: ${errorText(err as Object)}`);
    }
  }

  /**
   * 预建 gp-next 目录树（桌面版由安装器负责）。
   *
   * 两点考虑：
   *  1. 每个 ensureDir 单独 try/catch —— 它是 @throws 方法，而 IDE 的 ArkTSCheck 会在调用点
   *     报 28040（Function_may_throw_exceptions_Special_handling_is_required）；编译器对构造函数
   *     里的调用点是豁免的，两边规则不一致，包起来两边都干净。
   *  2. 更重要的是健壮性：构造函数抛异常会让原生桥整个注册不上，面板就彻底失去文件能力；
   *     某个目录建不出来时只记日志、继续走，剩下的能力仍然可用。
   */
  ensureBaseDirs(): void {
    const dirs: string[] = [
      this.root,
      `${this.root}/packs`,
      `${this.root}/patches`,
      this.exportDir,
      this.incomingDir
    ];
    for (const dir of dirs) {
      try {
        this.ensureDir(dir);
      } catch (err) {
        console.error(`[gp-next-bridge] 创建目录失败: ${dir} (${errorText(err as Object)})`);
      }
    }
  }

  /**
   * 首次启动预置 gp-next/settings.json。
   *
   * 必要性：GP-Next 加载补丁的第一步就是读这个文件，而且**没有兜底捕获**——桌面版由安装器/首次保存
   * 保证它存在。页面自带的 polyfill 会把读失败吞成默认值，所以这个前提被掩盖；原生桥按 Tauri 语义
   * 抛错后，首次启动该读取失败会中断整个面板初始化（补丁 / 修改器 / 模组 / 数据页全部不加载）。
   * 因此这里按 polyfill 当初的默认结构预置一份；已存在则原样保留用户的设置。
   */
  seedDefaultSettings(): void {
    const settingsPath = `${this.root}/settings.json`;
    try {
      if (fs.accessSync(settingsPath)) {
        return;
      }
      const defaults: GpNextSettingsFile = {
        version: 1,
        packOrder: [],
        disabledPacks: [],
        scrollSensitivity: {
          enabled: true,
          wheel: 1,
          discreteMinIntervalMs: 0
        }
      };
      const file = fs.openSync(settingsPath, fs.OpenMode.CREATE | fs.OpenMode.READ_WRITE | fs.OpenMode.TRUNC);
      try {
        fs.writeSync(file.fd, JSON.stringify(defaults));
      } finally {
        fs.closeSync(file);
      }
      console.info(`[gp-next-bridge] 已预置默认设置文件: ${settingsPath}`);
    } catch (err) {
      console.error(`[gp-next-bridge] 预置默认设置文件失败: ${errorText(err as Object)}`);
    }
  }

  /**
   * @throws { BusinessError } 文件系统调用失败时向上抛出，由 invoke 统一转成失败响应
   */
  ensureDir(path: string, recursive: boolean = true): void {
    if (path.length === 0 || path === '/') {
      return;
    }
    if (fs.accessSync(path)) {
      return;
    }
    try {
      fs.mkdirSync(path, recursive);
    } catch (err) {
      if (!fs.accessSync(path)) {
        throw err as Error;
      }
    }
  }

  // ==================== 文件读写 ====================

  /**
   * @throws { BusinessError } 文件系统调用失败时向上抛出，由 invoke 统一转成失败响应
   */
  readBytes(path: string): Uint8Array {
    if (!fs.accessSync(path)) {
      throw new Error(`File not found: ${path}`);
    }
    const stat = fs.statSync(path);
    if (!stat.isFile()) {
      throw new Error(`Not a file: ${path}`);
    }
    const file = fs.openSync(path, fs.OpenMode.READ_ONLY);
    try {
      const buffer = new ArrayBuffer(stat.size);
      const readLength = fs.readSync(file.fd, buffer);
      return new Uint8Array(buffer.slice(0, readLength));
    } finally {
      fs.closeSync(file);
    }
  }

  /** Tauri FileInfo：lstat/stat 的返回值（见 GpNextFileInfo 的说明） */
  statInfo(path: string, noFollow: boolean): GpNextFileInfo {
    // ⚠️ fs.*Sync 必须**字面落在 try 内**：ArkTS Check 看的是"调用点所在的作用域"，
    // 把它们挪到另一个函数里、再由 try 包住调用方 —— 检查器照样报"函数可能抛异常"（实测）。
    try {
      const stat = noFollow ? fs.lstatSync(path) : fs.statSync(path);
      const info: GpNextFileInfo = {
        isFile: stat.isFile(),
        isDirectory: stat.isDirectory(),
        isSymlink: stat.isSymbolicLink(),
        size: stat.size,
        // Tauri 的 FileInfo 用毫秒；HarmonyOS 的 Stat.mtime/atime/ctime 是秒
        mtime: stat.mtime * 1000,
        atime: stat.atime * 1000,
        birthtime: stat.ctime * 1000,
        readonly: false
      };
      return info;
    } catch (err) {
      const error = err as BusinessError;
      console.warn(`stat 失败: ${path}: code=${error.code}, message=${error.message}`);
      throw new Error(`stat 失败: ${path}: code=${error.code}, message=${error.message}`);
    }
  }

  /**
   * 原子写入：同目录写 `xxx.tmp-<ts>` → close → 校验大小 → rename 覆盖目标。
   * 返回写入字节数；失败时清理 tmp 并抛出（由 invoke 统一转成失败响应）。
   * @throws { BusinessError } 文件系统调用失败时向上抛出
   */
  writeBytesAtomic(target: string, bytes: Uint8Array): number {
    const dir: string = this.pathGuard.dirname(target);
    const stamp: number = Date.now();
    const tmpPath: string = `${target}.tmp-${stamp}`;
    const file = fs.openSync(tmpPath, fs.OpenMode.CREATE | fs.OpenMode.READ_WRITE | fs.OpenMode.TRUNC);
    try {
      // ⚠️ 不能写 bytes.buffer：那会忽略视图的 byteOffset/byteLength。
      // 也不能用 WriteOptions.offset —— 官方语义是"**文件**写入位置"，不是缓冲区偏移。
      if (bytes.byteOffset === 0 && bytes.byteLength === bytes.buffer.byteLength) {
        fs.writeSync(file.fd, bytes.buffer as ArrayBuffer);
      } else {
        const exact = bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength);
        fs.writeSync(file.fd, exact as ArrayBuffer);
      }
    } catch (writeErr) {
      try {
        fs.closeSync(file);
      } catch (closeErr) {
        // 忽略：下面统一清理
      }
      try {
        fs.unlinkSync(tmpPath);
      } catch (cleanupErr) {
        // 忽略：残留的 .tmp-* 由 P3 的 TTL 清理兜底
      }
      throw writeErr as Error;
    }
    fs.closeSync(file);
    // 校验：大小必须完全一致，否则不发布
    const landedSize: number = fs.statSync(tmpPath).size;
    if (landedSize !== bytes.byteLength) {
      try {
        fs.unlinkSync(tmpPath);
      } catch (cleanupErr2) {
        // 忽略
      }
      throw new Error(`原子写入校验失败：期望 ${bytes.byteLength} 字节，实际 ${landedSize}`);
    }
    fs.renameSync(tmpPath, target);
    this.ensureDir(dir);
    return landedSize;
  }

  /**
   * @throws { BusinessError } 文件系统调用失败时向上抛出，由 invoke 统一转成失败响应
   */
  readDir(path: string): GpNextDirEntry[] {
    if (!fs.accessSync(path)) {
      throw new Error(`File not found: ${path}`);
    }
    const entries: GpNextDirEntry[] = [];
    for (const name of fs.listFileSync(path)) {
      const full = `${path}/${name}`;
      try {
        const stat = fs.lstatSync(full);
        entries.push({
          name: name,
          isDirectory: stat.isDirectory(),
          isFile: stat.isFile(),
          isSymlink: stat.isSymbolicLink()
        });
      } catch (err) {
        console.warn(`[gp-next-bridge] 跳过无法访问的条目: ${full} (${errorText(err as Object)})`);
      }
    }
    return entries;
  }

  /**
   * @throws { BusinessError } 文件系统调用失败时向上抛出，由 invoke 统一转成失败响应
   */
  removePath(path: string, recursive: boolean): void {
    // 先判根目录：原来这一步在"路径是否存在"之后，路径不存在时根本走不到
    if (path === this.root || path === this.baseDir) {
      throw new Error('拒绝删除 GP-Next 根目录');
    }
    if (!fs.accessSync(path)) {
      // Tauri 的 remove 对不存在的路径报 NotFound；此处不再"静默成功"，让面板看到明确失败
      throw new Error(`要删除的路径不存在: ${path}`);
    }
    const stat = fs.lstatSync(path);
    if (stat.isSymbolicLink()) {
      throw new Error(`拒绝操作符号链接: ${path}`);
    }
    if (stat.isDirectory()) {
      if (recursive) {
        this.removeDirectoryRecursive(path);
      } else {
        // 非递归：只允许删空目录（fs.rmdirSync 对非空目录会报错）
        try {
          fs.rmdirSync(path);
        } catch (err) {
          console.warn(`[gp-next-bridge] 非递归删除失败（目录可能非空，需 recursive:true）: ${path}`);
          throw err as Error;
        }
      }
    } else {
      fs.unlinkSync(path);
    }
  }

  /**
   * 手动递归删除目录（先删子项、再删目录自身）。
   * 注意：本版本 SDK **没有** fs.rmSync，rmdirSync 只能删空目录，所以只能自己递归。
   */
  removeDirectoryRecursive(path: string): void {
    // ⚠️ 同 statInfo：fs.*Sync 必须字面落在 try 内，否则 ArkTS Check 仍会报"可能抛异常"。
    try {
      const children: string[] = fs.listFileSync(path);
      for (let index = 0; index < children.length; index++) {
        const childPath = `${path}/${children[index]}`;
        const childStat = fs.lstatSync(childPath);
        if (childStat.isSymbolicLink()) {
          throw new Error(`拒绝操作符号链接: ${childPath}`);
        }
        if (childStat.isDirectory()) {
          this.removeDirectoryRecursive(childPath);
        } else {
          fs.unlinkSync(childPath);
        }
      }
      fs.rmdirSync(path);
    } catch (err) {
      const error = err as BusinessError;
      console.error(`删除目录失败: ${path}: code=${error.code}, message=${error.message}`);
      throw new Error(`删除目录失败: ${path}: code=${error.code}, message=${error.message}`);
    }
  }

  safeRemove(path: string): void {
    try {
      if (!fs.accessSync(path)) {
        return;
      }
      const stat = fs.lstatSync(path);
      if (stat.isDirectory()) {
        fs.rmdirSync(path);
      } else {
        fs.unlinkSync(path);
      }
    } catch (err) {
      console.warn(`[gp-next-bridge] 清理失败: ${path} (${errorText(err as Object)})`);
    }
  }
}
