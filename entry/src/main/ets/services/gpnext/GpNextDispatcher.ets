import { fileIo as fs } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';
import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { GpNextDiagnostics } from './GpNextDiagnostics';
import { GpNextExportService } from './GpNextExportService';
import { GpNextFsService } from './GpNextFsService';
import { GpNextPackageImporter } from './GpNextPackageImporter';
import { GpNextPackStore } from './GpNextPackStore';
import { GpNextPathGuard } from './GpNextPathGuard';
import { GpNextPreparedInstallResult, GpNextPreparedSnapshotInfo, GpNextPreparedSnapshots } from './GpNextPreparedSnapshots';
import {
  GpNextArgs, GpNextBytesValue, GpNextDialogFilter, GpNextHeaders, GpNextImportPackages,
  GpNextOpenExternal, GpNextOptions, GpNextPackFile, GpNextPackIndexEnvelope,
  GpNextPickOpenTargets, GpNextRequest
} from './GpNextTypes';

/**
 * GP-Next Tauri 命令分发器：把路径/文件系统/对话框/包存储/云/性能等命令路由到领域服务与宿主回调。
 * 保持 GpNextBridge.invoke 的返回契约；未兼容命令由 fallback 显式报错。
 */

function errorText(err: Object): string {
  const businessError = err as BusinessError;
  if (businessError && businessError.message) {
    return businessError.message;
  }
  return String(err);
}

export class GpNextDispatcher {
  private openExternalHandler: GpNextOpenExternal;
  private importPackagesHandler: GpNextImportPackages;
  private pickOpenTargetsHandler: GpNextPickOpenTargets;
  private readonly pathGuard: GpNextPathGuard;
  private readonly fsService: GpNextFsService;
  private readonly diagnostics: GpNextDiagnostics;
  private readonly packStore: GpNextPackStore;
  private readonly packageImporter: GpNextPackageImporter;
  private readonly exportService: GpNextExportService;
  private readonly preparedSnapshots: GpNextPreparedSnapshots;
  private baseDir: string;
  private incomingDir: string;
  private base64: util.Base64Helper = new util.Base64Helper();
  /** 0.16.31：electronAPI.quit() 需要退出应用 */
  private abilityContext: common.UIAbilityContext;

  constructor(context: common.UIAbilityContext,
    pathGuard: GpNextPathGuard,
    fsService: GpNextFsService,
    packStore: GpNextPackStore,
    packageImporter: GpNextPackageImporter,
    exportService: GpNextExportService,
    diagnostics: GpNextDiagnostics,
    openExternal: GpNextOpenExternal,
    importPackages: GpNextImportPackages,
    pickOpenTargets: GpNextPickOpenTargets) {
    this.openExternalHandler = openExternal;
    this.importPackagesHandler = importPackages;
    this.pickOpenTargetsHandler = pickOpenTargets;
    this.abilityContext = context;
    this.pathGuard = pathGuard;
    this.fsService = fsService;
    this.diagnostics = diagnostics;
    this.packStore = packStore;
    this.packageImporter = packageImporter;
    this.exportService = exportService;
    this.baseDir = pathGuard.getBaseDir();
    this.incomingDir = pathGuard.getIncomingDir();
    this.preparedSnapshots = new GpNextPreparedSnapshots(pathGuard, fsService, packStore,
      (line: string): void => {
        diagnostics.appendLog(line);
      });
  }

  /**
   * @throws { BusinessError } 文件系统调用失败时向上抛出，由 invoke 统一转成失败响应
   */
  async dispatch(request: GpNextRequest): Promise<string> {
    const command: string = request.command;
    const args: GpNextArgs | undefined = request.args;
    switch (command) {
      // ---- 路径 ----
      case 'plugin:path|resolve_directory': {
        if (args && args.directory !== undefined && args.directory !== 14) {
          throw new Error(`不允许解析 Tauri directory ${args.directory}`);
        }
        // Tauri AppData（directory=14）：应用私有数据目录；GP-Next 之后会自行拼 gp-next/...
        return JSON.stringify(this.baseDir);
      }
      case 'plugin:path|basename': {
        const path = this.requirePath(args);
        const segments = path.split('/');
        return JSON.stringify(segments[segments.length - 1]);
      }
      case 'plugin:path|dirname': {
        const path = this.requirePath(args);
        return JSON.stringify(this.pathGuard.dirname(path));
      }
      // 0.16.27 新增：Tauri 的 path.join(...segments)。见 joinPath 的语义说明。
      case 'plugin:path|join': {
        const segments: string[] = args && args.paths ? args.paths : [];
        return JSON.stringify(this.pathGuard.joinPath(segments));
      }
      // 0.16.27 新增：多屏全屏（移动端没有显示器概念）⇒ 静默接受
      case 'plugin:window|set_fullscreen_on_monitor':
        return 'null';

      // ---- 文件系统 ----
      case 'plugin:fs|read_text_file':
      case 'plugin:fs|read_file': {
        const target = this.pathGuard.resolve(this.requirePath(args), this.effectiveOptions(request));
        const bytes = this.fsService.readBytes(target);
        const value: GpNextBytesValue = { __gpNextBytes: this.base64.encodeToStringSync(bytes) };
        return JSON.stringify(value);
      }
      case 'plugin:fs|write_text_file':
      case 'plugin:fs|write_file': {
        return JSON.stringify(this.writeFile(request));
      }
      case 'plugin:fs|lstat':
      case 'plugin:fs|stat': {
        const target = this.pathGuard.resolve(this.requirePath(args), this.effectiveOptions(request));
        return JSON.stringify(this.fsService.statInfo(target, command === 'plugin:fs|lstat'));
      }
      case 'plugin:fs|rename': {
        if (!args || !args.oldPath || !args.newPath) {
          throw new Error('GP-Next rename 需要 oldPath / newPath');
        }
        const options: GpNextOptions | undefined = this.effectiveOptions(request);
        const oldOptions: GpNextOptions = { baseDir: options ? options.oldPathBaseDir : undefined };
        const newOptions: GpNextOptions = { baseDir: options ? options.newPathBaseDir : undefined };
        const oldTarget = this.pathGuard.resolve(args.oldPath, oldOptions);
        const newTarget = this.pathGuard.resolve(args.newPath, newOptions);
        this.fsService.ensureDir(this.pathGuard.dirname(newTarget));
        fs.renameSync(oldTarget, newTarget);
        return 'null';
      }
      case 'plugin:fs|read_dir': {
        const target = this.pathGuard.resolve(this.requirePath(args), this.effectiveOptions(request));
        return JSON.stringify(this.fsService.readDir(target));
      }
      case 'plugin:fs|exists': {
        const target = this.pathGuard.resolve(this.requirePath(args), this.effectiveOptions(request));
        return fs.accessSync(target) ? 'true' : 'false';
      }
      case 'plugin:fs|mkdir': {
        const options = this.effectiveOptions(request);
        const target = this.pathGuard.resolve(this.requirePath(args), options);
        const recursive = !options || options.recursive === undefined ? true : options.recursive;
        this.fsService.ensureDir(target, recursive);
        return 'null';
      }
      case 'plugin:fs|remove': {
        const options = this.effectiveOptions(request);
        const target = this.pathGuard.resolve(this.requirePath(args), options);
        // Tauri 的 remove 只有显式传 recursive:true 才删非空目录；这里保持一致（默认 false）
        this.fsService.removePath(target, options !== undefined && options.recursive === true);
        return 'null';
      }

      // ---- 文件选择（payload 1.5.5 起，新版模组导入走这里）----
      // 桌面版把选中文件的路径直接交出去即可；移动端原生 fs 只能读沙箱（resolve() 会拒绝沙箱外路径），
      // 所以先把用户选中的文件拷进 .incoming/，再返回沙箱内的真实路径。
      // 负载随后用 lstat / read_dir / read_file 读它；zip 由负载自己的 inflate 解析，壳层不需要解压。
      case 'plugin:dialog|open': {
        const pickOptions: GpNextOptions | undefined = args ? args.options : undefined;
        const multiple: boolean = pickOptions !== undefined && pickOptions.multiple === true;
        const directory: boolean = pickOptions !== undefined && pickOptions.directory === true;

        const picked: string[] = await this.pickOpenTargetsHandler(this.openExtensionsOf(args), multiple, directory);
        if (picked.length === 0) {
          console.info('[gp-next-bridge] 用户取消了选择');
          return 'null';
        }
        this.fsService.ensureDir(this.incomingDir);
        const accepted: string[] = [];
        for (const uri of picked) {
          if (directory) {
            const landed: string = await this.packageImporter.copyDirectoryFromUri(uri, this.incomingDir);
            accepted.push(landed);
            console.info(`[gp-next-bridge] 已接收用户选择（目录）: ${landed}`);
            continue;
          }
          const destination: string = this.packageImporter.uniquePath(this.incomingDir, this.packageImporter.fileNameOf(uri));
          this.packageImporter.copyPath(uri, destination);
          accepted.push(destination);
          console.info(`[gp-next-bridge] 已接收用户选择: ${destination}`);
        }
        return multiple ? JSON.stringify(accepted) : JSON.stringify(accepted[0]);
      }

      // ---- 对话框 ----
      case 'plugin:dialog|save': {
        const path = await this.exportService.prepareExport(args);
        return JSON.stringify(path);
      }

      // ---- 外部打开 ----
      case 'plugin:opener|open_url': {
        const url: string = args && args.url ? args.url : '';
        if (url.length > 0) {
          this.openExternalHandler(url);
        }
        return 'null';
      }
      case 'plugin:opener|open_path': {
        // 桌面版语义是"打开数据包目录"，移动端没有文件管理器能进应用沙箱 → 改成导入数据包
        await this.importPackagesHandler();
        return 'null';
      }

      // ---- 本地数据包清单（0.16.27 新增，启动时 beforeEngineImport 会调）----
      // payload 用法：const m = new Map((await readInventory()).map(e => [e.path, e.fingerprint]))
      // 用来判断 gp-next/packs 下哪些包"自上次记录后没变"，从而跳过重复同步。
      // 之前未兼容 ⇒ 启动日志里一条 WARN「Local source synchronization failed」。
      case 'gp_next_local_package_inventory': {
        return JSON.stringify(this.packStore.localPackageInventory());
      }

      // 0.16.31：electronAPI.quit()（面板/更新窗口的"退出"按钮）→ 结束当前 Ability
      case 'gp_next_quit': {
        try {
          await this.abilityContext.terminateSelf();
          this.diagnostics.appendLog('[quit] terminateSelf 已调用');
        } catch (quitErr) {
          this.diagnostics.appendLog(`[quit-fail] ${errorText(quitErr as Object)}`);
        }
        return 'null';
      }
      // 0.16.31 新增：模组卸载时删除本地包源目录（`gp-next/packs/<name>`）。
      // 调用方只用副作用（返回值不看），所以失败只留痕、绝不抛错打断卸载流程。
      case 'gp_next_remove_local_sources': {
        const rawSources: Object[] = args && args.sources ? args.sources : [];
        return JSON.stringify({ removed: this.packStore.removeLocalSources(rawSources) });
      }

      // 0.16.31 新增：GP Extension 发布者签名校验（调用方 await，抛错即拒绝该扩展）。
      // ⚠️ 上游的 `.sig` 格式与公钥我们都没有，**不能**"校验通过"糊过去（那是假安全）。
      // 这里显式拒绝并留痕；普通模组不受影响（只有 uuid 以 `gp-extension.` 开头的包会走到这里）。
      case 'gp_next_verify_extension': {
        const digest: string = args && args.digest ? args.digest : '';
        const count: number = args && args.files ? args.files.length : 0;
        this.diagnostics.appendLog(`[verify-extension] unsupported digest=${digest} files=${count}`);
        throw new Error('GP Extension 签名校验未在鸿蒙壳层实现，无法安装带 gp-extension. 前缀的扩展包');
      }

      // 垫片日志（A10）：页面里访问到 electronAPI 上“没人实现”的方法时，让它在 bridge.log 留痕。
      // 以前这类访问被 Proxy 直接返回 undefined 冒充“没有数据”，功能静默失效、极难排查。
      case 'gp_next_shell_log': {
        const message: string = args && args.message ? args.message : '';
        this.diagnostics.appendLog(`[shim] ${message.substring(0, 300)}`);
        return 'null';
      }

      // ---- 本地包存储后端（0.16.27 新增 gp_next_*，内容寻址）----
      // ⚠️ 语义要点：**抛错会被 payload 包成 `INSTALL_CORRUPT`**（启动日志里
      //    「Installed package is corrupt」就是这么来的）；返回 `null` 则被当成"没有这个包"，无害。
      // 读类命令：返回真实内容或 null；写类命令（安装/抓取）：明确报未实现，不假装成功。
      case 'gp_next_read_package_index': {
        const digest: string = args && args.digest ? args.digest : '';
        const wrapped: GpNextPackIndexEnvelope | null = this.packStore.readPackageIndex(digest);
        return wrapped === null ? 'null' : JSON.stringify(wrapped);
      }
      case 'gp_next_read_installed_pack': {
        const digest: string = args && args.digest ? args.digest : '';
        const files: GpNextPackFile[] | null = this.packStore.readInstalledPack(digest);
        return files === null ? 'null' : JSON.stringify(files);
      }
      case 'gp_next_read_package_file': {
        const digest: string = args && args.digest ? args.digest : '';
        const relative: string = args && args.path ? args.path : '';
        // ⚠️ 返回的必须是"字节"，不是 {path, base64}：负载用 new Uint8Array(结果) 重建快照。
        // 垫片会把 __gpNextBytes 自动解码成 Uint8Array 再交给负载。
        const value: GpNextBytesValue = {
          __gpNextBytes: this.base64.encodeToStringSync(this.packStore.readPackageFile(digest, relative))
        };
        return JSON.stringify(value);
      }
      // 写类：安装本地包到内容寻址目录（0.16.27 的包存储）
      case 'gp_next_install_pack': {
        const digest: string = args && args.digest ? args.digest : '';
        const files: GpNextPackFile[] = args && args.files ? args.files : [];
        this.packStore.installPack(digest, files);
        return 'null';
      }
      // 抓取本地包源（目录 → 文件列表；zip 文件 → zip 的 base64）
      case 'gp_next_capture_local_pack': {
        const source: string = args && args.source ? args.source : '';
        return JSON.stringify(this.packStore.captureLocalPack(source));
      }
      // 大模组低内存导入协议（0.16.31 壳层扩展）：原生暂存/按块读取/原生复制安装。
      // payload 覆盖模块只在 ZIP 或超过阈值的文件夹导入时走这里，小模组仍走原链路。
      case 'gp_next_prepare_large_snapshot': {
        const source: string = args && args.source ? args.source : '';
        const prepared: GpNextPreparedSnapshotInfo = await this.preparedSnapshots.prepare(source);
        return JSON.stringify(prepared);
      }
      case 'gp_next_read_prepared_snapshot_chunk': {
        const snapshotId: string = args && args.snapshotId ? args.snapshotId : '';
        const path: string = args && args.path ? args.path : '';
        const offset: number = args && args.offset !== undefined ? args.offset : 0;
        if (!args || args.length === undefined) {
          throw new Error('暂存快照分块读取缺少 length');
        }
        const bytes: Uint8Array = this.preparedSnapshots.readChunk(snapshotId, path, offset, args.length);
        const value: GpNextBytesValue = {
          __gpNextBytes: this.base64.encodeToStringSync(bytes)
        };
        return JSON.stringify(value);
      }
      case 'gp_next_install_prepared_snapshot': {
        const snapshotId: string = args && args.snapshotId ? args.snapshotId : '';
        const digest: string = args && args.digest ? args.digest : '';
        const installed: GpNextPreparedInstallResult =
          this.preparedSnapshots.install(snapshotId, digest);
        return JSON.stringify(installed);
      }

      // ---- 云存档（payload 0.16.1 新增；本壳层没有云后端，按真实语义回值）----
      // 启动最前面那道检查：null = "没有未完成的云操作" ⇒ 放行。
      // ⚠️ 这条**不能抛错**，否则 payload 会判成 CLOUD_RECOVERY_INVALID 并停止启动。
      case 'cloud_journal_read':
        return 'null';
      // 云面板会读 .available；false ⇒ 面板显示"云端已阻止"，而不是抛错或假装可用
      case 'cloud_trusted_status':
        return '{"available":false}';
      // 纯上报型（启动结果 / 保存失败原因）：本壳层没有接收方，静默接受
      case 'cloud_startup_result':
      case 'cloud_save_failed':
        return 'null';

      // GP-NL 新增的 Nest 账号 / Nest 导入能力依赖桌面多窗口、账号登录和事件通道，
      // 当前 HAP 壳层没有这些原生能力。明确报不支持，避免调用方拿到伪成功结果。
      case 'nest_account_status':
      case 'nest_account_action':
      case 'nest_account_open':
      case 'nest_account_token':
      case 'nest_account_token_context':
        throw new Error('当前平台暂不支持 Nest 账号绑定');
      case 'download_nest_import':
        throw new Error('当前平台暂不支持 Nest 导入');
      case 'take_next_nest_import':
        return 'null';

      // ---- 以下为移动端无意义或未接的能力，按"静默成功"处理 ----
      case 'plugin:deep-link|get_current':
        return '[]';
      case 'plugin:deep-link|is_registered':
        return 'false';
      case 'plugin:deep-link|register':
      case 'plugin:deep-link|unregister':
      case 'plugin:event|unlisten':
      case 'plugin:event|emit':
      case 'plugin:event|emit_to':
      case 'plugin:resources|close':
      case 'plugin:drpc|spawn_thread':
      case 'plugin:drpc|destroy_thread':
      case 'plugin:drpc|set_activity':
      case 'set_discord_activity':
      case 'update_macos_menu':
      case 'open_devtools':
        return 'null';
      case 'plugin:drpc|is_running':
        return 'false';
      case 'plugin:event|listen':
        // 事件机制未接（GP-Next 只用它监听 macOS 菜单动作），返回一个不会被触发的 id
        return String(Date.now() % 1000000);
      case 'get_native_performance_snapshot':
        // 性能页的"原生指标"块：只填确实拿得到的（OS/架构/应用版本/PID/进程 RSS），
        // CPU 与系统内存 HarmonyOS 不给普通应用接口，显式标 unavailable。
        return this.diagnostics.nativePerformanceSnapshotJson();

      default:
        return this.fallback(command);
    }
  }

  /** plugin:window|* / plugin:image|* 在桌面端由自动生成的绑定注册，移动端给一组安全默认值 */
  private fallback(command: string): string {
    if (command.startsWith('plugin:window|is_')) {
      return 'false';
    }
    if (command.startsWith('plugin:window|inner_size') || command.startsWith('plugin:window|outer_size')) {
      return '{"width":0,"height":0}';
    }
    if (command.startsWith('plugin:window|scale_factor')) {
      return '1';
    }
    if (command.startsWith('plugin:window|theme')) {
      return JSON.stringify('dark');
    }
    if (command.startsWith('plugin:window|title') || command.startsWith('plugin:window|activity_name')
      || command.startsWith('plugin:window|scene_identifier')) {
      return JSON.stringify('');
    }
    if (command.startsWith('plugin:window|')) {
      return 'null';
    }
    if (command.startsWith('plugin:image|')) {
      return 'null';
    }
    throw new Error(`未兼容的 GP-Next 命令：${command}`);
  }

  // ==================== 路径与沙箱 ====================

  private requirePath(args: GpNextArgs | undefined): string {
    const path: string | undefined = args ? args.path : undefined;
    if (!path || path.trim().length === 0) {
      throw new Error('GP-Next 文件路径为空');
    }
    return path;
  }

  /**
   * write_text_file 的 options 在第三参里，普通 fs 命令在 args.options 里，统一取出来。
   */
  private effectiveOptions(request: GpNextRequest): GpNextOptions | undefined {
    const args: GpNextArgs | undefined = request.args;
    if (args && args.options) {
      return args.options;
    }
    const headers: GpNextHeaders | undefined = request.options ? request.options.headers : undefined;
    if (headers && headers.options) {
      try {
        return JSON.parse(headers.options) as GpNextOptions;
      } catch (err) {
        console.warn(`[gp-next-bridge] 解析 options 失败: ${headers.options}`);
      }
    }
    return request.options;
  }

  /**
   * @throws { BusinessError } 文件系统调用失败时向上抛出，由 invoke 统一转成失败响应
   */
  private writeFile(request: GpNextRequest): null {
    const args: GpNextArgs | undefined = request.args;
    const headers: GpNextHeaders | undefined = request.options ? request.options.headers : undefined;
    let path: string | undefined = headers ? decodeURIComponent(headers.path) : undefined;
    if (!path && args) {
      path = args.path;
    }
    // 兼容：还有调用者把路径**直接当第二参**传成字符串（而不是 { path }）。
    // 这类调用此前会落到下面的"路径缺失"分支；字符串参数含义无歧义，直接当路径用。
    if (!path && args) {
      const argsAsObject: Object = args as Object;
      if (typeof argsAsObject === 'string') {
        path = argsAsObject as string;
      }
    }
    if (!path) {
      // 诊断：把这次调用的"形状"打出来（只打键名与类型，不打内容，避免日志里出现大块数据）
      const argsKeys: string = args ? Object.keys(args as Object).join(',') : 'none';
      const optionsKeys: string = request.options ? Object.keys(request.options as Object).join(',') : 'none';
      const headersKeys: string = headers ? Object.keys(headers as Object).join(',') : 'none';
      const argsType: string = args === undefined ? 'undefined' : typeof (args as Object);
      console.error(`[gp-next-bridge] write_text_file shape: argsType=${argsType} argsKeys=[${argsKeys}] ` +
        `optionsKeys=[${optionsKeys}] headersKeys=[${headersKeys}]`);
      throw new Error('GP-Next 写入路径缺失（headers.path）');
    }
    const target = this.pathGuard.resolve(path, this.effectiveOptions(request));
    const bytes: Uint8Array = args && args.__gpNextBytes
      ? this.base64.decodeSync(args.__gpNextBytes)
      : new Uint8Array(0);
    // 导出链路：0 字节且命中另存为登记时由导出服务中止，不能把空文件交给用户。
    this.exportService.beforeWrite(target, bytes.byteLength);
    this.fsService.ensureDir(this.pathGuard.dirname(target));
    // P1：沙箱内写入改**原子发布**（同目录 tmp → rename），避免写一半被杀留下半截 JSON。
    // ⚠️ 只对沙箱路径做；picker 返回的外部 URI 不支持 rename（见 copyPath 的分支）。
    const written: number = this.fsService.writeBytesAtomic(target, bytes);
    this.exportService.afterWrite(target, written);
    return null;
  }

  /** plugin:dialog|open 的 filters → 不带点的后缀数组 */
  private openExtensionsOf(args: GpNextArgs | undefined): string[] {
    const result: string[] = [];
    const options: GpNextOptions | undefined = args ? args.options : undefined;
    if (options === undefined || options.filters === undefined) {
      return result;
    }
    for (let index = 0; index < options.filters.length; index++) {
      const filter: GpNextDialogFilter = options.filters[index] as GpNextDialogFilter;
      const extensions: string[] | undefined = filter.extensions;
      if (extensions === undefined) {
        continue;
      }
      for (let item = 0; item < extensions.length; item++) {
        const text: string = extensions[item].trim();
        if (text.length > 0) {
          result.push(text.startsWith('.') ? text.substring(1) : text);
        }
      }
    }
    return result;
  }
}
