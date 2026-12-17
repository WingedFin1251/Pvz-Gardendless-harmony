import { fileIo as fs } from '@kit.CoreFileKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { GpNextFsService } from './GpNextFsService';
import { GpNextPackageImporter } from './GpNextPackageImporter';
import { GpNextPathGuard } from './GpNextPathGuard';
import { GpNextArgs, GpNextNotify, GpNextOptions, GpNextPickSaveTarget } from './GpNextTypes';

export type GpNextExportLog = (line: string) => void;

/**
 * GP-Next 导出交付：另存为登记、待交付路径跟踪、写入后的副本交付与失败提示。
 * 不解析 Tauri 命令；应用内副本保留在 gp-next/exports/，用户位置只接收副本。
 */
export class GpNextExportService {
  private readonly fsService: GpNextFsService;
  private readonly packageImporter: GpNextPackageImporter;
  private readonly pickSaveTarget: GpNextPickSaveTarget;
  private readonly notify: GpNextNotify;
  private readonly logLine: GpNextExportLog;
  private readonly exportDir: string;
  /** 另存为登记的"临时路径 → 用户选定 uri"，写完后由壳层复制过去 */
  private readonly pendingExports: Map<string, string> = new Map();

  constructor(pathGuard: GpNextPathGuard, fsService: GpNextFsService, packageImporter: GpNextPackageImporter,
    pickSaveTarget: GpNextPickSaveTarget, notify: GpNextNotify, logLine: GpNextExportLog) {
    this.fsService = fsService;
    this.packageImporter = packageImporter;
    this.pickSaveTarget = pickSaveTarget;
    this.notify = notify;
    this.logLine = logLine;
    this.exportDir = pathGuard.getExportDir();
  }

  /**
   * Tauri 的 save 对话框语义：先问用户存哪儿，再返回一个**可长期读写的沙箱路径**。
   * 返回的路径落在持久目录 `gp-next/exports/`，payload 稍后再读也读得到；
   * 用户选定的位置只是**副本**（见 deliverExport）。
   * @throws { BusinessError } 文件系统调用失败时向上抛出，由 invoke 统一转成失败响应
   */
  async prepareExport(args: GpNextArgs | undefined): Promise<string | null> {
    const options: GpNextOptions | undefined = args ? args.options : undefined;
    const suggested: string = options && options.defaultPath ? this.safeFileName(options.defaultPath) : 'export.json';
    const targetUri: string | null = await this.pickSaveTarget(suggested);
    if (!targetUri) {
      console.info('[gp-next-bridge] 用户取消了另存为');
      return null;
    }
    this.fsService.ensureDir(this.exportDir);
    const tempPath: string = `${this.exportDir}/${Date.now()}-${suggested}`;
    // 记录"应用内持久路径 → 用户位置"的登记，便于排查交付是否命中
    console.info(`[gp-next-bridge] 另存为登记 persistent=${tempPath}, target=${targetUri}`);
    this.pendingExports.set(tempPath, targetUri);
    return tempPath;
  }

  /**
   * 写入前检查：命中另存为登记却写 0 字节，是"内容没到桥"的硬故障，不能交付空文件。
   * @throws { Error } 导出内容为空时终止本次写入
   */
  beforeWrite(target: string, byteLength: number): void {
    if (this.pendingExports.has(target) && byteLength === 0) {
      this.pendingExports.delete(target);
      throw new Error('导出内容为空（0 字节），已中止');
    }
  }

  /** 文件写入完成后：命中登记则交付副本（源文件保留），否则只记录原子写入日志。 */
  afterWrite(target: string, written: number): void {
    // 命中"另存为"登记 → 复制到用户选定的位置；**源文件保留**（路径必须长期可读，见 agent/persistence.md §8）
    const exportUri: string | undefined = this.pendingExports.get(target);
    if (exportUri) {
      this.pendingExports.delete(target);
      this.deliverExport(target, exportUri);
    } else {
      console.info(`[gp-next-bridge] 已原子写入 ${target} (${written} 字节)`);
    }
  }

  private deliverExport(tempPath: string, targetUri: string): void {
    let tempSize: number = -1;
    try {
      tempSize = fs.statSync(tempPath).size;
    } catch (sizeErr) {
      tempSize = -1;
    }
    try {
      this.packageImporter.copyPath(tempPath, targetUri);
      // ⭐ 源文件**保留**（不再 unlink）：返回给 payload 的路径必须长期可读，
      //    否则它稍后再读就是"文件不存在"（GitHub 关卡/导出复查都会踩）。
      console.info(`[gp-next-bridge] 已导出到用户选择的位置: ${targetUri} (${tempSize} 字节)，应用内副本保留: ${tempPath}`);
      this.logLine(`[export-ok] ${targetUri} ${tempSize}B kept=${tempPath}`);
      this.notify(`存档已导出（${Math.max(1, Math.round(tempSize / 1024))} KB）`, 3000);
    } catch (err) {
      const error = err as BusinessError;
      // 失败必须让用户看见：以前只写日志，用户只看到系统选择器建的空文件。
      // 应用内副本同样保留（里面是完整内容），并提示用户路径，便于反馈。
      console.warn(`[gp-next-bridge] 导出落盘失败 code=${error.code}, message=${error.message}, ` +
        `tempSize=${tempSize}, isUri=${targetUri.startsWith('file://')}, kept=${tempPath}`);
      this.notify(`导出失败：${error.message}（数据已暂存在应用目录）`, 6000);
    }
  }

  private safeFileName(raw: string): string {
    const base = raw.replace(/\\/g, '/');
    const segments = base.split('/');
    const name = segments[segments.length - 1];
    const cleaned = name.replace(/[^A-Za-z0-9._-]/g, '_');
    return cleaned.length > 0 ? cleaned : 'export.json';
  }
}
