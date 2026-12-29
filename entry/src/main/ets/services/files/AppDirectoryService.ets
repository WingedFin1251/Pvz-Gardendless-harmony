import { fileIo as fs } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';
import { image } from '@kit.ImageKit';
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

/** 应用内只读文件预览结果；图片预览附带已按上限缩放的 PixelMap。 */
export interface AppFilePreview {
  relativePath: string;
  name: string;
  kind: string;       // text | image | binary | error
  size: number;
  text: string;
  truncated: boolean;
  message: string;
  image: image.PixelMap | null;
}

const MAX_ENTRIES: number = 200;
const MAX_TEXT_PREVIEW_BYTES: number = 1024 * 1024;
const MAX_IMAGE_PREVIEW_BYTES: number = 8 * 1024 * 1024;
const MAX_IMAGE_PREVIEW_SIDE: number = 1600;
const TEXT_EXTENSIONS: string[] = [
  'json', 'json5', 'map', 'txt', 'log', 'md', 'markdown', 'js', 'mjs', 'cjs',
  'ts', 'tsx', 'jsx', 'html', 'htm', 'css', 'xml', 'csv', 'yaml', 'yml', 'toml',
  'ini', 'conf', 'cfg', 'svg', 'sh', 'bat', 'ps1', 'py', 'java', 'kt', 'c', 'h',
  'cpp', 'hpp', 'cs', 'rs', 'go', 'php', 'lua'
];
const IMAGE_EXTENSIONS: string[] = ['png', 'jpg', 'jpeg', 'gif', 'webp', 'bmp'];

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

  private static previewError(relativePath: string, message: string): AppFilePreview {
    const slash: number = relativePath.lastIndexOf('/');
    const name: string = slash >= 0 ? relativePath.substring(slash + 1) : relativePath;
    return {
      relativePath: relativePath,
      name: name,
      kind: 'error',
      size: 0,
      text: '',
      truncated: false,
      message: message,
      image: null
    };
  }

  private fileExtension(name: string): string {
    const dot: number = name.lastIndexOf('.');
    if (dot <= 0 || dot >= name.length - 1) {
      return '';
    }
    return name.substring(dot + 1).toLowerCase();
  }

  private readTextPrefix(fullPath: string, fileSize: number): string {
    const readLength: number = Math.min(fileSize, MAX_TEXT_PREVIEW_BYTES);
    if (readLength <= 0) {
      return '';
    }
    const file = fs.openSync(fullPath, fs.OpenMode.READ_ONLY);
    try {
      const buffer: ArrayBuffer = new ArrayBuffer(readLength);
      const readCount: number = fs.readSync(file.fd, buffer);
      const bytes: Uint8Array = new Uint8Array(buffer, 0, readCount);
      return util.TextDecoder.create('utf-8').decodeToString(bytes);
    } finally {
      fs.closeSync(file);
    }
  }

  private async decodeImagePreview(fullPath: string): Promise<image.PixelMap> {
    const file: fs.File = await fs.open(fullPath, fs.OpenMode.READ_ONLY);
    try {
      const source: image.ImageSource = image.createImageSource(file.fd);
      try {
        const info: image.ImageInfo = await source.getImageInfo();
        const longestSide: number = Math.max(info.size.width, info.size.height, 1);
        const scale: number = Math.min(1, MAX_IMAGE_PREVIEW_SIDE / longestSide);
        const desiredWidth: number = Math.max(1, Math.round(info.size.width * scale));
        const desiredHeight: number = Math.max(1, Math.round(info.size.height * scale));
        const options: image.DecodingOptions = {
          desiredSize: {
            width: desiredWidth,
            height: desiredHeight
          }
        };
        return await source.createPixelMap(options);
      } finally {
        await source.release();
      }
    } finally {
      await fs.close(file);
    }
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

  /**
   * 只读读取单个文件的预览信息。
   * 文本最多读前 1MB；图片按文件大小和最大边长限制后解码；其余文件只返回元信息。
   * 任何错误都通过 kind='error' 返回，不抛异常。
   */
  async readFilePreview(relativePath: string): Promise<AppFilePreview> {
    const rel: string | null = this.normalizeRelative(relativePath);
    if (rel === null || rel.length === 0) {
      return AppDirectoryService.previewError('', '文件路径无效');
    }
    const target: string | null = this.resolve(rel);
    if (target === null) {
      return AppDirectoryService.previewError(rel, '文件路径超出应用数据目录');
    }
    const slash: number = rel.lastIndexOf('/');
    const name: string = slash >= 0 ? rel.substring(slash + 1) : rel;
    let fileSize: number = 0;
    try {
      if (!fs.accessSync(target)) {
        return AppDirectoryService.previewError(rel, '文件不存在，可能已被移除');
      }
      const stat = fs.lstatSync(target);
      if (stat.isSymbolicLink()) {
        return AppDirectoryService.previewError(rel, '不支持预览符号链接');
      }
      if (stat.isDirectory()) {
        return AppDirectoryService.previewError(rel, '目标是文件夹，请先进入文件夹');
      }
      if (!stat.isFile()) {
        return AppDirectoryService.previewError(rel, '仅支持预览普通文件');
      }
      fileSize = stat.size;
    } catch (err) {
      return AppDirectoryService.previewError(rel, `读取文件信息失败：${errorText(err as Object)}`);
    }

    const extension: string = this.fileExtension(name);
    if (IMAGE_EXTENSIONS.indexOf(extension) >= 0) {
      if (fileSize > MAX_IMAGE_PREVIEW_BYTES) {
        return {
          relativePath: rel,
          name: name,
          kind: 'binary',
          size: fileSize,
          text: '',
          truncated: false,
          message: '图片文件较大，暂不预览（应用内预览上限 8 MB）。',
          image: null
        };
      }
      try {
        const pixelMap: image.PixelMap = await this.decodeImagePreview(target);
        return {
          relativePath: rel,
          name: name,
          kind: 'image',
          size: fileSize,
          text: '',
          truncated: false,
          message: '',
          image: pixelMap
        };
      } catch (err) {
        return AppDirectoryService.previewError(rel, `图片预览失败：${errorText(err as Object)}`);
      }
    }

    if (TEXT_EXTENSIONS.indexOf(extension) >= 0) {
      try {
        const text: string = this.readTextPrefix(target, fileSize);
        return {
          relativePath: rel,
          name: name,
          kind: 'text',
          size: fileSize,
          text: text,
          truncated: fileSize > MAX_TEXT_PREVIEW_BYTES,
          message: '',
          image: null
        };
      } catch (err) {
        return AppDirectoryService.previewError(rel, `读取文本失败：${errorText(err as Object)}`);
      }
    }

    return {
      relativePath: rel,
      name: name,
      kind: 'binary',
      size: fileSize,
      text: '',
      truncated: false,
      message: '此文件为二进制或暂不支持预览的格式。',
      image: null
    };
  }
}
