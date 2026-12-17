import { fileIo as fs } from '@kit.CoreFileKit';
import { BusinessError } from '@kit.BasicServicesKit';

/** 应用目录中的一个条目（仅查看所需元数据，不提供删除/修改能力）。 */
export interface AppDirectoryEntry {
  name: string;
  relativePath: string;
  isDirectory: boolean;
  size: number;
  itemCount: number;
}

export interface AppDirectoryListing {
  path: string;
  entries: AppDirectoryEntry[];
  error: string;
  truncated: boolean;
}

const MAX_ENTRIES: number = 200;

function errorText(err: Object): string {
  const businessError = err as BusinessError;
  if (businessError && businessError.message) {
    return businessError.message;
  }
  return String(err);
}

/**
 * 应用内目录的只读服务：把列出范围限制在给定 root（gp-next）内。
 * 当前只提供列目录能力，不提供删除/重命名/写入方法。
 */
export class AppDirectoryService {
  private readonly root: string;

  constructor(rootPath: string) {
    const trimmed: string = rootPath.trim();
    this.root = trimmed.length > 1 && trimmed.endsWith('/') ? trimmed.substring(0, trimmed.length - 1) : trimmed;
  }

  private normalizeRelative(relativePath: string): string | null {
    const raw: string = relativePath.trim();
    if (raw.length === 0) {
      return '';
    }
    if (raw.startsWith('/') || raw.indexOf('\\') >= 0 || raw.indexOf('\u0000') >= 0) {
      return null;
    }
    const parts: string[] = raw.split('/');
    const clean: string[] = [];
    for (const part of parts) {
      if (part.length === 0 || part === '.' || part === '..') {
        return null;
      }
      clean.push(part);
    }
    return clean.join('/');
  }

  private resolve(relativePath: string): string | null {
    const rel: string | null = this.normalizeRelative(relativePath);
    if (rel === null) {
      return null;
    }
    const target: string = rel.length === 0 ? this.root : `${this.root}/${rel}`;
    if (target !== this.root && !target.startsWith(`${this.root}/`)) {
      return null;
    }
    return target;
  }

  private static emptyListing(path: string, error: string): AppDirectoryListing {
    return { path: path, entries: [], error: error, truncated: false };
  }

  /**
   * 列出相对 root 的某个目录（根目录用空字符串 ''）。
   * 永远是"失败返回 error 列表"而不是抛异常；不跟随外部路径。
   */
  listDirectory(relativePath: string): AppDirectoryListing {
    const rel: string | null = this.normalizeRelative(relativePath);
    if (rel === null) {
      return AppDirectoryService.emptyListing('', '目录路径无效');
    }
    const target: string | null = this.resolve(rel);
    if (target === null) {
      return AppDirectoryService.emptyListing('', '目录路径超出应用数据目录');
    }
    try {
      if (!fs.accessSync(target)) {
        return AppDirectoryService.emptyListing(rel, '目录不存在，可能已被移除');
      }
      const stat: fs.Stat = fs.lstatSync(target);
      if (!stat.isDirectory()) {
        return AppDirectoryService.emptyListing(rel, '目标不是文件夹');
      }
      const names: string[] = fs.listFileSync(target);
      names.sort();
      const dirEntries: AppDirectoryEntry[] = [];
      const fileEntries: AppDirectoryEntry[] = [];
      for (const name of names) {
        const childPath: string = `${target}/${name}`;
        let entry: AppDirectoryEntry | null = null;
        try {
          const childStat: fs.Stat = fs.lstatSync(childPath);
          const childRelative: string = rel.length === 0 ? name : `${rel}/${name}`;
          const isDir: boolean = childStat.isDirectory();
          entry = {
            name: name,
            relativePath: childRelative,
            isDirectory: isDir,
            size: isDir ? 0 : childStat.size,
            itemCount: 0
          };
        } catch (err) {
          // 某个条目在遍历期间消失/无权限时跳过它，不影响其他条目展示。
          continue;
        }
        if (entry === null) {
          continue;
        }
        if (entry.isDirectory) {
          dirEntries.push(entry);
        } else {
          fileEntries.push(entry);
        }
      }
      const ordered: AppDirectoryEntry[] = [];
      const truncated: boolean = dirEntries.length + fileEntries.length > MAX_ENTRIES;
      for (const item of dirEntries) {
        if (ordered.length >= MAX_ENTRIES) {
          break;
        }
        try {
          item.itemCount = fs.listFileSync(`${target}/${item.name}`).length;
        } catch (err) {
          item.itemCount = 0;
        }
        ordered.push(item);
      }
      for (const item of fileEntries) {
        if (ordered.length >= MAX_ENTRIES) {
          break;
        }
        ordered.push(item);
      }
      return { path: rel, entries: ordered, error: '', truncated: truncated };
    } catch (err) {
      return AppDirectoryService.emptyListing(rel, `读取目录失败：${errorText(err as Object)}`);
    }
  }
}
