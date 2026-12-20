import { fileIo as fs } from '@kit.CoreFileKit';
import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { zlib } from '@kit.BasicServicesKit';
import { util } from '@kit.ArkTS';
import { GpNextFsService } from './GpNextFsService';
import { GpNextPathGuard } from './GpNextPathGuard';
import { GpNextPackStore, GpNextPreparedInstallEntry } from './GpNextPackStore';

const HASH_CHUNK_BYTES: number = 1024 * 1024;
const FOLDER_NATIVE_THRESHOLD_BYTES: number = 16 * 1024 * 1024;
const SYNC_PACK_JSON_LIMIT_BYTES: number = 4 * 1024 * 1024;
const SYNC_THUMBNAIL_LIMIT_BYTES: number = 131072;
const MAX_PREPARED_CHUNK_BYTES: number = 2 * 1024 * 1024;
const MAX_WALK_DEPTH: number = 32;
const MAX_PREPARED_FILES: number = 20000;
const IGNORED_NAMES: Set<string> = new Set<string>([
  '__macosx', 'thumbs.db', 'ehthumbs.db', 'ehthumbs_vista.db', 'desktop.ini',
  '$recycle.bin', 'system volume information', 'icon\r'
]);

export type GpNextPreparedLog = (line: string) => void;

function errorText(err: Object): string {
  const error = err as Error;
  if (error && error.message) {
    return error.message;
  }
  return String(err);
}

/** 按 payload 的 pack-snapshot 规则过滤隐藏段与系统垃圾文件。 */
function isIgnoredSegment(segment: string): boolean {
  if (segment.length === 0) {
    return true;
  }
  if (segment !== '.' && segment !== '..' && segment.startsWith('.')) {
    return true;
  }
  return IGNORED_NAMES.has(segment.toLowerCase());
}

function asciiBytes(text: string): Uint8Array {
  const bytes: Uint8Array = new Uint8Array(text.length);
  for (let index = 0; index < text.length; index++) {
    bytes[index] = text.charCodeAt(index) & 0xFF;
  }
  return bytes;
}

/** JS TextEncoder 的 UTF-8 编码等价实现（含代理对），用于 snapshot 路径字节。 */
function utf8Bytes(text: string): Uint8Array {
  const out: number[] = [];
  for (let index = 0; index < text.length; index++) {
    let code: number = text.charCodeAt(index);
    if (code >= 0xD800 && code <= 0xDBFF && index + 1 < text.length) {
      const next: number = text.charCodeAt(index + 1);
      if (next >= 0xDC00 && next <= 0xDFFF) {
        code = 0x10000 + ((code - 0xD800) << 10) + (next - 0xDC00);
        index++;
      }
    }
    if (code < 0x80) {
      out.push(code);
    } else if (code < 0x800) {
      out.push(0xC0 | (code >> 6));
      out.push(0x80 | (code & 0x3F));
    } else if (code < 0x10000) {
      out.push(0xE0 | (code >> 12));
      out.push(0x80 | ((code >> 6) & 0x3F));
      out.push(0x80 | (code & 0x3F));
    } else {
      out.push(0xF0 | (code >> 18));
      out.push(0x80 | ((code >> 12) & 0x3F));
      out.push(0x80 | ((code >> 6) & 0x3F));
      out.push(0x80 | (code & 0x3F));
    }
  }
  return new Uint8Array(out);
}

function writeUint32LE(target: Uint8Array, offset: number, value: number): void {
  let current: number = value;
  for (let index = 0; index < 4; index++) {
    target[offset + index] = Math.floor(current / Math.pow(256, index)) % 256;
  }
}

function writeUint64LE(target: Uint8Array, offset: number, value: number): void {
  let current: number = value;
  for (let index = 0; index < 8; index++) {
    target[offset + index] = Math.floor(current / Math.pow(256, index)) % 256;
  }
}

function bytesToHex(bytes: Uint8Array): string {
  let result: string = '';
  for (let index = 0; index < bytes.length; index++) {
    result += bytes[index].toString(16).padStart(2, '0');
  }
  return result;
}

/**
 * 大模组原生暂存与按需读取。
 *
 * 109MB ZIP 经 `read_file` 整文件 base64 返回时，ArkTS 主进程需要一次性分配 152MB 字符串而 OOM。
 * 这里把大包直接解压/留在 `.incoming` 的暂存目录，只在内存保存路径、长度和 SHA-256；
 * 页面需要元数据时按小块读取，安装时由原生逐文件复制进 installed/<digest>。
 */
export class GpNextPreparedSnapshots {
  private readonly pathGuard: GpNextPathGuard;
  private readonly fsService: GpNextFsService;
  private readonly packStore: GpNextPackStore;
  private readonly logLine: GpNextPreparedLog;
  private readonly incomingDir: string;
  private readonly records: Map<string, PreparedRecord> = new Map<string, PreparedRecord>();
  private readonly base64: util.Base64Helper = new util.Base64Helper();
  private sequence: number = 0;

  constructor(pathGuard: GpNextPathGuard, fsService: GpNextFsService,
    packStore: GpNextPackStore, logLine: GpNextPreparedLog) {
    this.pathGuard = pathGuard;
    this.fsService = fsService;
    this.packStore = packStore;
    this.logLine = logLine;
    this.incomingDir = pathGuard.getIncomingDir();
  }

  /**
   * 判断选择源是否需要走原生大包路径：
   * - ZIP：始终走原生解压（压缩包体积不代表解压后体积，避免压缩炸弹把 JS 堆打满）
   * - 文件夹：内容超过 16MB 才走原生，小文件夹保留原 payload 链路
   */
  async prepare(source: string): Promise<GpNextPreparedSnapshotInfo> {
    const resolved: string = this.resolveIncomingSource(source);
    let isDirectory: boolean = false;
    let isFile: boolean = false;
    try {
      const sourceStat = fs.statSync(resolved);
      isDirectory = sourceStat.isDirectory();
      isFile = sourceStat.isFile();
    } catch (statErr) {
      throw new Error(`读取模组导入源失败: ${errorText(statErr as Object)}`);
    }
    if (isDirectory) {
      const rawFiles: PreparedFileInternal[] = [];
      this.collectDirectory(resolved, '', rawFiles, 0);
      let total: number = 0;
      for (let index = 0; index < rawFiles.length; index++) {
        total += rawFiles[index].length;
      }
      if (total <= FOLDER_NATIVE_THRESHOLD_BYTES) {
        this.logLine(`[prepare-native-skip] kind=directory bytes=${total} threshold=${FOLDER_NATIVE_THRESHOLD_BYTES}`);
        return { useNative: false };
      }
      const files: PreparedFileInternal[] = this.normalizeFiles(rawFiles, false);
      const id: string = this.nextSnapshotId();
      const record: PreparedRecord = await this.buildRecord(id, resolved, files, 'directory');
      return this.toInfo(record);
    }
    if (!isFile) {
      return { useNative: false };
    }
    // ⚠️ 不能按 .zip 后缀判断：incoming 重名时 uniquePath 会产出 `xxx.zip-2`；
    // 文件选择器已经只允许选 zip，普通文件一律按 ZIP 解压。

    const id: string = this.nextSnapshotId();
    const staging: string = `${this.incomingDir}/.prepared-${id}`;
    this.fsService.ensureDir(staging);
    let keepStaging: boolean = false;
    try {
      await zlib.decompressFile(resolved, staging);
      const rawFiles: PreparedFileInternal[] = [];
      this.collectDirectory(staging, '', rawFiles, 0);
      if (rawFiles.length === 0) {
        throw new Error('压缩包内没有可导入的文件');
      }
      // payload 的 ZIP snapshot 会剥掉唯一顶层公共目录；目录选择则不剥。
      const files: PreparedFileInternal[] = this.normalizeFiles(rawFiles, true);
      const record: PreparedRecord = await this.buildRecord(id, staging, files, 'zip');
      keepStaging = true;
      return this.toInfo(record);
    } catch (prepareErr) {
      throw new Error(`大包解压/快照失败: ${errorText(prepareErr as Object)}`);
    } finally {
      if (!keepStaging) {
        try {
          this.fsService.removeDirectoryRecursive(staging);
        } catch (cleanupErr) {
          console.warn(`[gp-next-bridge] 清理暂存目录失败: ${staging}`);
        }
      }
    }
  }

  /** 按路径返回暂存快照的一个小块；长度上限由 Dispatcher 再兜一层。 */
  readChunk(snapshotId: string, path: string, offset: number, length: number): Uint8Array {
    const record: PreparedRecord | undefined = this.records.get(snapshotId);
    if (record === undefined) {
      throw new Error('大包暂存快照不存在或已过期');
    }
    const file: PreparedFileInternal | undefined = record.fileByPath.get(path.trim().replace(/\\/g, '/'));
    if (file === undefined) {
      throw new Error(`暂存快照中不存在文件: ${path}`);
    }
    if (!Number.isInteger(offset) || offset < 0) {
      throw new Error(`暂存快照读取偏移非法: ${offset}`);
    }
    if (!Number.isInteger(length) || length <= 0 || length > MAX_PREPARED_CHUNK_BYTES) {
      throw new Error(`暂存快照分块大小非法: ${length}`);
    }
    if (offset >= file.length) {
      return new Uint8Array(0);
    }
    const want: number = Math.min(length, file.length - offset);
    const fullPath: string = this.pathGuard.resolve(`${record.rootDir}/${file.physical}`, undefined);
    const buffer: ArrayBuffer = new ArrayBuffer(want);
    const fileHandle = fs.openSync(fullPath, fs.OpenMode.READ_ONLY);
    try {
      const readLength: number = fs.readSync(fileHandle.fd, buffer, { offset: offset, length: want });
      return new Uint8Array(buffer, 0, readLength);
    } catch (readErr) {
      throw new Error(`读取暂存文件失败: ${errorText(readErr as Object)}`);
    } finally {
      fs.closeSync(fileHandle);
    }
  }

  /** 校验暂存记录与请求 digest，再由原生直接复制进内容寻址 installed 目录。 */
  install(snapshotId: string, digest: string): GpNextPreparedInstallResult {
    const record: PreparedRecord | undefined = this.records.get(snapshotId);
    if (record === undefined) {
      throw new Error('大包暂存快照不存在或已过期');
    }
    if (!/^[a-f0-9]{64}$/.test(digest) || record.digest !== digest) {
      throw new Error('大包暂存快照 digest 不匹配');
    }
    const entries: GpNextPreparedInstallEntry[] = [];
    for (let index = 0; index < record.files.length; index++) {
      const file: PreparedFileInternal = record.files[index];
      entries.push({
        path: file.path,
        source: `${record.rootDir}/${file.physical}`
      });
    }
    const reused: boolean = this.packStore.installPreparedSnapshot(digest, entries);
    return { digest: digest, reused: reused };
  }

  private async buildRecord(id: string, rootDir: string, files: PreparedFileInternal[],
    kind: string): Promise<PreparedRecord> {
    const digest: string = await this.computeDigest(rootDir, files);
    const fileByPath: Map<string, PreparedFileInternal> = new Map<string, PreparedFileInternal>();
    let total: number = 0;
    for (let index = 0; index < files.length; index++) {
      fileByPath.set(files[index].path, files[index]);
      total += files[index].length;
    }
    const record: PreparedRecord = {
      id: id,
      digest: digest,
      rootDir: rootDir,
      files: files,
      fileByPath: fileByPath,
      kind: kind,
      totalBytes: total
    };
    this.records.set(id, record);
    this.logLine(`[prepare-native] id=${id} kind=${kind} files=${files.length} bytes=${total} digest=${digest}`);
    return record;
  }

  private toInfo(record: PreparedRecord): GpNextPreparedSnapshotInfo {
    const files: GpNextPreparedFileInfo[] = [];
    for (let index = 0; index < record.files.length; index++) {
      const file: PreparedFileInternal = record.files[index];
      files.push({ path: file.path, length: file.length });
    }
    const syncFiles: GpNextPreparedSyncFile[] = [];
    this.addSyncFile(record, syncFiles, 'pack.json', SYNC_PACK_JSON_LIMIT_BYTES);
    this.addSyncFile(record, syncFiles, 'thumbnail.png', SYNC_THUMBNAIL_LIMIT_BYTES);
    this.addSyncFile(record, syncFiles, 'thumbnail.ico', SYNC_THUMBNAIL_LIMIT_BYTES);
    return {
      useNative: true,
      snapshotId: record.id,
      digest: record.digest,
      files: files,
      syncFiles: syncFiles
    };
  }

  private addSyncFile(record: PreparedRecord, out: GpNextPreparedSyncFile[],
    path: string, limit: number): void {
    const file: PreparedFileInternal | undefined = record.fileByPath.get(path);
    if (file === undefined || file.length > limit) {
      return;
    }
    const fullPath: string = `${record.rootDir}/${file.physical}`;
    const bytes: Uint8Array = this.fsService.readBytes(fullPath);
    out.push({ path: path, base64: this.base64.encodeToStringSync(bytes) });
  }

  private async computeDigest(rootDir: string, files: PreparedFileInternal[]): Promise<string> {
    const md = cryptoFramework.createMd('SHA256');
    await md.update({ data: asciiBytes(`gp-next-pack-snapshot-v1${String.fromCharCode(0)}`) });
    for (let index = 0; index < files.length; index++) {
      const file: PreparedFileInternal = files[index];
      const pathBytes: Uint8Array = utf8Bytes(file.path);
      const header: Uint8Array = new Uint8Array(12);
      writeUint32LE(header, 0, pathBytes.length);
      writeUint64LE(header, 4, file.length);
      await md.update({ data: header });
      await md.update({ data: pathBytes });
      await this.hashFile(md, `${rootDir}/${file.physical}`, file.length);
    }
    const digestBlob = await md.digest();
    return bytesToHex(digestBlob.data);
  }

  private async hashFile(md: cryptoFramework.Md, filePath: string, expectedLength: number): Promise<void> {
    let actualLength: number = -1;
    try {
      actualLength = fs.statSync(filePath).size;
    } catch (statErr) {
      throw new Error(`快照读取文件失败: ${filePath}`);
    }
    if (actualLength !== expectedLength) {
      throw new Error(`快照过程中文件大小变化: ${filePath}`);
    }
    try {
      const fileHandle = fs.openSync(filePath, fs.OpenMode.READ_ONLY);
      try {
        const buffer: ArrayBuffer = new ArrayBuffer(HASH_CHUNK_BYTES);
        let remaining: number = expectedLength;
        while (remaining > 0) {
          const readLength: number = fs.readSync(fileHandle.fd, buffer);
          if (readLength <= 0) {
            throw new Error(`快照读取提前结束: ${filePath}`);
          }
          const useLength: number = Math.min(readLength, remaining);
          await md.update({ data: new Uint8Array(buffer, 0, useLength) });
          remaining -= useLength;
        }
      } finally {
        fs.closeSync(fileHandle);
      }
    } catch (hashErr) {
      throw new Error(`计算快照指纹失败: ${errorText(hashErr as Object)}`);
    }
  }

  private collectDirectory(rootDir: string, relative: string,
    out: PreparedFileInternal[], depth: number): void {
    if (depth > MAX_WALK_DEPTH) {
      throw new Error(`模组目录层数过深: ${rootDir}/${relative}`);
    }
    const dir: string = relative.length === 0 ? rootDir : `${rootDir}/${relative}`;
    let names: string[];
    try {
      names = fs.listFileSync(dir);
    } catch (listErr) {
      throw new Error(`列模组目录失败: ${dir}`);
    }
    for (let index = 0; index < names.length; index++) {
      const name: string = names[index];
      if (name.length === 0 || name.includes('/') || name.includes('\\') ||
        name === '.' || name === '..' || isIgnoredSegment(name)) {
        continue;
      }
      if (out.length >= MAX_PREPARED_FILES) {
        throw new Error(`模组文件数超过上限 ${MAX_PREPARED_FILES}`);
      }
      const childRelative: string = relative.length === 0 ? name : `${relative}/${name}`;
      const fullPath: string = `${rootDir}/${childRelative}`;
      let isDirectory: boolean = false;
      let isFile: boolean = false;
      let isSymbolicLink: boolean = false;
      try {
        const info = fs.lstatSync(fullPath);
        isDirectory = info.isDirectory();
        isFile = info.isFile();
        isSymbolicLink = info.isSymbolicLink();
      } catch (statErr) {
        throw new Error(`读取模组条目失败: ${childRelative}`);
      }
      if (isSymbolicLink) {
        throw new Error(`模组包不允许符号链接: ${childRelative}`);
      }
      if (isDirectory) {
        this.collectDirectory(rootDir, childRelative, out, depth + 1);
      } else if (isFile) {
        out.push({ path: '', physical: childRelative, length: fs.statSync(fullPath).size });
      } else {
        throw new Error(`模组包包含非普通文件: ${childRelative}`);
      }
    }
  }

  private normalizeFiles(rawFiles: PreparedFileInternal[], stripWrapper: boolean): PreparedFileInternal[] {
    let wrapper: string = '';
    let flatten: boolean = false;
    if (stripWrapper && rawFiles.length > 0) {
      flatten = true;
      wrapper = rawFiles[0].physical.split('/')[0];
      for (let index = 0; index < rawFiles.length; index++) {
        const parts: string[] = rawFiles[index].physical.split('/');
        if (parts.length < 2 || parts[0] !== wrapper) {
          flatten = false;
          break;
        }
      }
    }
    const byPath: Map<string, PreparedFileInternal> = new Map<string, PreparedFileInternal>();
    for (let index = 0; index < rawFiles.length; index++) {
      const item: PreparedFileInternal = rawFiles[index];
      const virtualPath: string = flatten ? item.physical.substring(wrapper.length + 1) : item.physical;
      this.validateVirtualPath(virtualPath);
      if (byPath.has(virtualPath)) {
        throw new Error(`模组包路径重复: ${virtualPath}`);
      }
      byPath.set(virtualPath, {
        path: virtualPath,
        physical: item.physical,
        length: item.length
      });
    }
    const files: PreparedFileInternal[] = [];
    byPath.forEach((value: PreparedFileInternal): void => {
      files.push(value);
    });
    files.sort((left: PreparedFileInternal, right: PreparedFileInternal): number => {
      if (left.path < right.path) {
        return -1;
      }
      if (left.path > right.path) {
        return 1;
      }
      return 0;
    });
    // 与 payload 的 f() 一致：文件路径不能同时作为另一个文件的父目录。
    const pathSet: Set<string> = new Set<string>();
    for (let index = 0; index < files.length; index++) {
      pathSet.add(files[index].path);
    }
    for (let index = 0; index < files.length; index++) {
      const path: string = files[index].path;
      let slash: number = path.indexOf('/');
      while (slash > 0) {
        const ancestor: string = path.substring(0, slash);
        if (pathSet.has(ancestor)) {
          throw new Error(`模组包文件/目录冲突: ${path}`);
        }
        slash = path.indexOf('/', slash + 1);
      }
    }
    return files;
  }

  private validateVirtualPath(path: string): void {
    if (path.length === 0 || path.startsWith('/') || path.includes('\\') || path.includes('\0')) {
      throw new Error(`模组包路径非法: ${path}`);
    }
    const segments: string[] = path.split('/');
    for (let index = 0; index < segments.length; index++) {
      const segment: string = segments[index];
      if (segment.length === 0 || segment === '.' || segment === '..') {
        throw new Error(`模组包路径非法: ${path}`);
      }
    }
  }

  private resolveIncomingSource(source: string): string {
    if (source.trim().length === 0) {
      throw new Error('模组导入源为空');
    }
    const resolved: string = this.pathGuard.resolve(source, undefined);
    if (!resolved.startsWith(`${this.incomingDir}/`)) {
      throw new Error('大包预处理只接受 .incoming 下的选择结果');
    }
    if (!fs.accessSync(resolved)) {
      throw new Error(`模组导入源不存在: ${resolved}`);
    }
    return resolved;
  }

  private nextSnapshotId(): string {
    this.sequence++;
    return `${Date.now().toString(36)}-${this.sequence.toString(36)}-${Math.floor(Math.random() * 0xFFFFFF).toString(36)}`;
  }
}

interface PreparedFileInternal {
  path: string;
  physical: string;
  length: number;
}

interface PreparedRecord {
  id: string;
  digest: string;
  rootDir: string;
  files: PreparedFileInternal[];
  fileByPath: Map<string, PreparedFileInternal>;
  kind: string;
  totalBytes: number;
}

export interface GpNextPreparedFileInfo {
  path: string;
  length: number;
}

export interface GpNextPreparedSyncFile {
  path: string;
  base64: string;
}

export interface GpNextPreparedSnapshotInfo {
  useNative: boolean;
  snapshotId?: string;
  digest?: string;
  files?: GpNextPreparedFileInfo[];
  syncFiles?: GpNextPreparedSyncFile[];
}

export interface GpNextPreparedInstallResult {
  digest: string;
  reused: boolean;
}
