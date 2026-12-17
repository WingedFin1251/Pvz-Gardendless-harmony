import { GpNextOptions } from './GpNextTypes';

/** 壳层 GP-Next 在 filesDir 下的目录布局（不触 IO，纯路径规则）。 */
const GP_NEXT_DIR: string = 'gp-next';
const EXPORT_DIR: string = 'exports';
const LEGACY_EXPORT_DIR: string = '.exports';
const INCOMING_DIR: string = '.incoming';

/**
 * GP-Next 的路径规则与沙箱边界（从 GpNextBridge 拆出，不读写文件）。
 * 负责 baseDir 映射、目录布局、dirname/join/pack 目录以及 resolve 越界拒绝。
 */
export class GpNextPathGuard {
  private readonly baseDir: string;
  private readonly root: string;
  private readonly exportDir: string;
  private readonly incomingDir: string;

  constructor(filesDir: string) {
    this.baseDir = GpNextPathGuard.trimTrailingSlash(filesDir);
    this.root = `${this.baseDir}/${GP_NEXT_DIR}`;
    this.exportDir = `${this.root}/${EXPORT_DIR}`;
    this.incomingDir = `${this.root}/${INCOMING_DIR}`;
  }

  getBaseDir(): string {
    return this.baseDir;
  }

  getRoot(): string {
    return this.root;
  }

  getExportDir(): string {
    return this.exportDir;
  }

  getIncomingDir(): string {
    return this.incomingDir;
  }

  getLegacyExportDir(): string {
    return `${this.root}/${LEGACY_EXPORT_DIR}`;
  }

  private static trimTrailingSlash(path: string): string {
    return path.endsWith('/') ? path.substring(0, path.length - 1) : path;
  }

  dirname(path: string): string {
    const index = path.lastIndexOf('/');
    if (index <= 0) {
      return '/';
    }
    return path.substring(0, index);
  }

  /**
   * Tauri `path.join(...segments)` 的语义（= Rust `PathBuf::push`）：
   * 逐段拼接；遇到**绝对段**（以 `/` 开头）就丢弃之前的结果重新开始；
   * 空段忽略；重复斜杠折叠。
   * 注意：这里不做 `..` 归一（Rust 的 push 也不做），交给后续 resolve() 去拒绝越界。
   */
  joinPath(segments: string[]): string {
    let joined: string = '';
    for (let index = 0; index < segments.length; index++) {
      const raw: string = segments[index];
      if (raw === undefined || raw === null) {
        continue;
      }
      const segment: string = raw.trim().replace(/\\/g, '/');
      if (segment.length === 0) {
        continue;
      }
      if (segment.startsWith('/')) {
        joined = segment;
        continue;
      }
      if (joined.length === 0) {
        joined = segment;
      } else if (joined.endsWith('/')) {
        joined = joined + segment;
      } else {
        joined = joined + '/' + segment;
      }
    }
    return joined;
  }

  /**
   * digest → 实际目录。
   * ⚠️ 0.16.27 的负载在预检时会用 **view 路径** 当 digest：
   *   `installed/.views/<hex(mod id)>/<真实 digest>`
   * 物理内容只在 `installed/<真实 digest>/` 下，所以这里取最后一段作为真实 digest。
   * 返回的索引里仍原样回显请求的 digest，以满足 payload 的 `snapshot.digest === 请求值` 校验。
   */
  packDirOf(digest: string): string {
    let real: string = digest;
    const slash: number = digest.lastIndexOf('/');
    if (slash >= 0 && slash < digest.length - 1) {
      real = digest.substring(slash + 1);
    }
    return `${this.root}/installed/${real}`;
  }

  /**
   * 归一化并把路径限制在应用私有目录内：
   * 相对路径挂在 filesDir 下（Tauri 的 baseDir=14 语义），绝对路径必须落在沙箱内；
   * 拒绝任何 . / .. 段，避免越过沙箱。
   */
  resolve(rawPath: string, options: GpNextOptions | undefined): string {
    if (options && options.baseDir !== undefined && options.baseDir !== 14) {
      throw new Error(`不允许访问 Tauri baseDir ${options.baseDir}`);
    }
    let raw: string = rawPath.trim().replace(/\\/g, '/');
    if (raw.startsWith('file://')) {
      raw = raw.substring(7);
    }
    const combined: string = raw.startsWith('/') ? raw : `${this.baseDir}/${raw}`;
    const parts: string[] = [];
    const segments: string[] = combined.split('/');
    for (const segment of segments) {
      if (segment.length === 0) {
        continue;
      }
      if (segment === '.' || segment === '..') {
        throw new Error(`GP-Next 路径非法: ${rawPath}`);
      }
      parts.push(segment);
    }
    const normalized: string = `/${parts.join('/')}`;
    if (normalized !== this.baseDir && !normalized.startsWith(`${this.baseDir}/`)) {
      throw new Error(`GP-Next 路径越界: ${rawPath}`);
    }
    return normalized;
  }
}
