import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { GpNextDiagnostics } from './GpNextDiagnostics';
import { GpNextDispatcher } from './GpNextDispatcher';
import { GpNextExportService } from './GpNextExportService';
import { GpNextFsService } from './GpNextFsService';
import { GpNextPackageImporter } from './GpNextPackageImporter';
import { GpNextPackStore } from './GpNextPackStore';
import { GpNextPathGuard } from './GpNextPathGuard';
import {
  GpNextImportPackages, GpNextNotify, GpNextOpenExternal, GpNextPickOpenTargets,
  GpNextPickSaveTarget, GpNextRequest
} from './GpNextTypes';

/**
 * GP-Next 原生桥门面：装配路径守卫、文件系统、包存储、导入、导出与诊断服务，
 * 对外保留 invoke / importPackages / summarizeDataDir / getRootPath 入口。
 *
 * 协议说明见 GpNextTypes 与 GpNextDispatcher；目录为 `<filesDir>/gp-next/{packs,patches,__gpn_edits}`。
 */

function errorText(err: Object): string {
  const businessError = err as BusinessError;
  if (businessError && businessError.message) {
    return businessError.message;
  }
  return String(err);
}

export class GpNextBridge {
  private readonly dispatcher: GpNextDispatcher;
  private readonly diagnostics: GpNextDiagnostics;
  private readonly packageImporter: GpNextPackageImporter;
  private readonly root: string;

  constructor(context: common.UIAbilityContext,
    openExternal: GpNextOpenExternal,
    pickSaveTarget: GpNextPickSaveTarget,
    importPackages: GpNextImportPackages,
    pickOpenTargets: GpNextPickOpenTargets,
    notify: GpNextNotify) {
    const pathGuard = new GpNextPathGuard(context.filesDir);
    const fsService = new GpNextFsService(pathGuard);
    const diagnostics = new GpNextDiagnostics(pathGuard, fsService);
    const packageImporter = new GpNextPackageImporter(pathGuard, fsService);
    const exportService = new GpNextExportService(pathGuard, fsService, packageImporter,
      pickSaveTarget, notify, (line: string): void => {
        diagnostics.appendLog(line);
      });
    const packStore = new GpNextPackStore(pathGuard, fsService, (line: string): void => {
      diagnostics.appendLog(line);
    });
    this.root = pathGuard.getRoot();
    this.diagnostics = diagnostics;
    this.packageImporter = packageImporter;
    this.dispatcher = new GpNextDispatcher(context, pathGuard, fsService, packStore, packageImporter,
      exportService, diagnostics, openExternal, importPackages, pickOpenTargets);
    fsService.ensureBaseDirs();
    console.info(`[gp-next-bridge] 数据根目录: ${this.root}`);
    fsService.migrateLegacyExports();
    fsService.seedDefaultSettings();
  }

  /** GP-Next 数据目录（含 packs/patches/__gpn_edits） */
  getRootPath(): string {
    return this.root;
  }

  /**
   * 注入脚本的调用入口：接收 JSON 请求，返回 JSON 响应。
   * 响应形如 {"ok":true,"value":...} 或 {"ok":false,"error":"...","code":"gp_next_error"}。
   */
  async invoke(requestJson: string): Promise<string> {
    let command: string = '';
    try {
      const request = JSON.parse(requestJson) as GpNextRequest;
      command = request.command;
      const valueJson: string = await this.dispatcher.dispatch(request);
      return `{"ok":true,"value":${valueJson}}`;
    } catch (err) {
      const message = errorText(err as Object);
      // GP-Next 大量使用"探测式读取"（例如逐类型检查 __gpn_edits 里有没有手工编辑覆盖），
      // 文件不存在是它的正常分支。打 ERROR 会在每次启动时刷出上百行 hilog，这里降到 debug。
      if (message.startsWith('File not found:')) {
        console.debug(`[gp-next-bridge] ${command} 未命中: ${message}`);
        this.diagnostics.appendLog(`[miss] ${command} ${message}`);
      } else {
        console.error(`[gp-next-bridge] ${command} 失败: ${message}`);
        this.diagnostics.appendLog(`[fail] ${command} ${message}`);
      }
      return `{"ok":false,"error":${JSON.stringify(message)},"code":"gp_next_error"}`;
    }
  }

  /** 导入用户选中的数据包（.zip）与单文件补丁（.json/.json5）。 */
  async importPackages(uris: string[]): Promise<string> {
    return this.packageImporter.importPackages(uris);
  }

  /** 「打开目录」用：列出 gp-next 下的顶层条目（名字 + 文件数/大小），由诊断服务生成 */
  summarizeDataDir(): string {
    return this.diagnostics.summarizeDataDir();
  }
}
