import { fileIo as fs } from '@kit.CoreFileKit';
import { BusinessError } from '@kit.BasicServicesKit';

/** 存储管理中的单个分类占用。 */
export interface AppStorageItem {
  kind: string;
  label: string;
  bytes: number;
  clearable: boolean;
}

export interface AppStorageReport {
  totalBytes: number;
  items: AppStorageItem[];
  error: string;
}

export interface AppStorageClearResult {
  ok: boolean;
  kind: string;
  label: string;
  freedBytes: number;
  error: string;
}

export function formatStorageBytes(bytes: number): string {
  if (bytes >= 1024 * 1024 * 1024) {
    return `${(bytes / (1024 * 1024 * 1024)).toFixed(2)} GB`;
  }
  if (bytes >= 1024 * 1024) {
    return `${(bytes / (1024 * 1024)).toFixed(1)} MB`;
  }
  if (bytes >= 1024) {
    return `${(bytes / 1024).toFixed(1)} KB`;
  }
  return `${bytes > 0 ? bytes : 0} B`;
}

function errorText(err: Object): string {
  const businessError = err as BusinessError;
  if (businessError && businessError.message) {
    return businessError.message;
  }
  return String(err);
}

/**
 * 应用存储占用统计与缓存清理服务。
 * 只清理白名单中的三个缓存目录内容：.incoming（导入缓存）、exports（导出缓存）、logs（运行日志）；
 * installed/packs/patches/save-backups 等用户数据不提供清理入口。清理后保留空目录本身。
 */
export class AppStorageService {
  private readonly root: string;

  constructor(rootPath: string) {
    const trimmed: string = rootPath.trim();
    this.root = trimmed.length > 1 && trimmed.endsWith('/') ? trimmed.substring(0, trimmed.length - 1) : trimmed;
  }

  private pathSize(path: string): number {
    try {
      if (!fs.accessSync(path)) {
        return 0;
      }
      const stat: fs.Stat = fs.lstatSync(path);
      if (!stat.isDirectory()) {
        return stat.size;
      }
      let total: number = 0;
      const names: string[] = fs.listFileSync(path);
      for (const name of names) {
        total += this.pathSize(`${path}/${name}`);
      }
      return total;
    } catch (err) {
      return 0;
    }
  }

  private labelOf(kind: string): string {
    if (kind === 'incoming') {
      return '导入缓存';
    }
    if (kind === 'exports') {
      return '导出缓存';
    }
    if (kind === 'logs') {
      return '运行日志';
    }
    if (kind === 'installed') {
      return '已安装模组';
    }
    if (kind === 'packs') {
      return '数据包';
    }
    if (kind === 'patches') {
      return '补丁';
    }
    if (kind === 'saveBackups') {
      return '存档备份';
    }
    return '其他数据';
  }

  private targetOf(kind: string): string {
    if (kind === 'incoming') {
      return `${this.root}/.incoming`;
    }
    if (kind === 'exports') {
      return `${this.root}/exports`;
    }
    if (kind === 'logs') {
      return `${this.root}/logs`;
    }
    return '';
  }

  /** 只有导入缓存、导出缓存、运行日志允许清理；其他分类始终返回 false。 */
  isClearable(kind: string): boolean {
    return this.targetOf(kind).length > 0;
  }

  /** 统计 gp-next 应用的各个部分占用；失败时以 0 计入对应部分，不抛异常。 */
  measure(): AppStorageReport {
    if (this.root.length === 0) {
      return {
        totalBytes: 0,
        items: [],
        error: '应用数据目录无效'
      };
    }
    const incoming: number = this.pathSize(`${this.root}/.incoming`);
    const exportsSize: number = this.pathSize(`${this.root}/exports`);
    const logs: number = this.pathSize(`${this.root}/logs`);
    const installed: number = this.pathSize(`${this.root}/installed`);
    const packs: number = this.pathSize(`${this.root}/packs`);
    const patches: number = this.pathSize(`${this.root}/patches`);
    const saveBackups: number = this.pathSize(`${this.root}/save-backups`);
    const totalBytes: number = this.pathSize(this.root);
    const known: number = incoming + exportsSize + logs + installed + packs + patches + saveBackups;
    const other: number = totalBytes > known ? totalBytes - known : 0;
    const items: AppStorageItem[] = [
      { kind: 'incoming', label: this.labelOf('incoming'), bytes: incoming, clearable: true },
      { kind: 'exports', label: this.labelOf('exports'), bytes: exportsSize, clearable: true },
      { kind: 'logs', label: this.labelOf('logs'), bytes: logs, clearable: true },
      { kind: 'installed', label: this.labelOf('installed'), bytes: installed, clearable: false },
      { kind: 'packs', label: this.labelOf('packs'), bytes: packs, clearable: false },
      { kind: 'patches', label: this.labelOf('patches'), bytes: patches, clearable: false },
      { kind: 'saveBackups', label: this.labelOf('saveBackups'), bytes: saveBackups, clearable: false },
      { kind: 'other', label: this.labelOf('other'), bytes: other, clearable: false }
    ];
    return { totalBytes: totalBytes, items: items, error: '' };
  }

  /** 递归删除单个条目；返回空串表示成功，否则返回错误信息。 */
  private removeTree(path: string): string {
    try {
      const stat: fs.Stat = fs.lstatSync(path);
      if (stat.isDirectory()) {
        const names: string[] = fs.listFileSync(path);
        for (const name of names) {
          const childError: string = this.removeTree(`${path}/${name}`);
          if (childError.length > 0) {
            return childError;
          }
        }
        fs.rmdirSync(path);
      } else {
        fs.unlinkSync(path);
      }
      return '';
    } catch (err) {
      return errorText(err as Object);
    }
  }

  /**
   * 清理白名单缓存目录内的内容，保留目录本身。
   * 不支持清理的类别直接拒绝；不会触碰白名单以外的任何路径。
   */
  clearCache(kind: string): AppStorageClearResult {
    const label: string = this.labelOf(kind);
    const target: string = this.targetOf(kind);
    if (target.length === 0) {
      return {
        ok: false,
        kind: kind,
        label: label,
        freedBytes: 0,
        error: '该类别不支持清理'
      };
    }
    const before: number = this.pathSize(target);
    let error: string = '';
    try {
      if (fs.accessSync(target)) {
        const names: string[] = fs.listFileSync(target);
        for (const name of names) {
          const entryError: string = this.removeTree(`${target}/${name}`);
          if (entryError.length > 0) {
            error = entryError;
            break;
          }
        }
      }
    } catch (err) {
      error = errorText(err as Object);
    }
    const after: number = this.pathSize(target);
    const freedBytes: number = before > after ? before - after : 0;
    return {
      ok: error.length === 0,
      kind: kind,
      label: label,
      freedBytes: freedBytes,
      error: error
    };
  }
}
