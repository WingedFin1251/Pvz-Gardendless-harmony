import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { BusinessError } from '@kit.BasicServicesKit';
import { FilePickerHost } from '../files/FilePickerHost';
import { PreferenceStore } from '../storage/PreferenceStore';
import { ShellPrefs } from '../storage/ShellPrefs';
import { ShellSettingsController, ShellSettingsState } from '../settings/ShellSettingsController';
import { GpNextBridge } from '../gpnext/GpNextBridge';
import { JsDialogController, JsDialogViewState } from './JsDialogController';
import {
  buildStartupInjectedScript, findMissingPayloadFiles, StartupScriptBundle
} from './StartupSupport';
import { WebSession } from './WebSession';

// Web 调试开关（DevTools）：置 true 后可用 hdc fport + chrome://inspect 排查 GP-Next 的失败点。
// ArkWeb 默认关闭；正式发布保持 false（DevTools 常驻会带来额外开销与调试面暴露）。
const ENABLE_WEB_DEBUG: boolean = false;

/** 启动编排所需的服务依赖与页面能力说明（全部由页面组合根持有）。 */
export interface StartupCoordinatorDeps {
  context: common.UIAbilityContext;
  filePickerHost: FilePickerHost;
  preferenceStore: PreferenceStore;
  shellPrefs: ShellPrefs;
}

/** 启动过程只通过这些回调更新页面 @State / 提示，不直接持有页面组件类型。 */
export interface StartupHooks {
  applyDialogState: (state: JsDialogViewState) => void;
  applySettingsState: (state: ShellSettingsState) => void;
  applyInjectedScript: (baseScript: string, injectedScript: string) => void;
  markInjectedScriptReady: () => void;
  notify: (message: string, duration: number) => void;
  applyPcStartFullscreen: (enabled: boolean) => void;
  openExternal: (url: string) => void;
  showDataDir: () => Promise<void>;
  getContext: () => common.UIAbilityContext | undefined;
  updateDownloadProgress: (percent: number) => void;
  loadRawFile: (path: string) => Resource;
}

/** 同步初始化完成后交给页面的对象集合。 */
export interface StartupResources {
  webSession: WebSession;
  jsDialogController: JsDialogController;
  settingsController: ShellSettingsController;
  gpNextBridge: GpNextBridge;
}

/**
 * Web 启动编排器。
 *
 * ⚠️ 时序约束：构造函数是同步初始化段，必须创建完 WebSession、JS 弹框控制器、设置控制器、
 * 文件选择器与 GpNextBridge；页面在调用 start()（其中第一个 await 读 Preferences）之前完成
 * 这些工作，保证 onControllerAttached 触发时原生桥和两个代理都已具备。
 * `start()` 负责异步读取暂存导入、拼注入脚本、打开 injectedScriptReady 闸门、负载自检与偏好恢复。
 */
export class StartupCoordinator {
  private readonly deps: StartupCoordinatorDeps;
  private readonly hooks: StartupHooks;
  private readonly webSession: WebSession;
  private readonly jsDialogController: JsDialogController;
  private readonly settingsController: ShellSettingsController;
  private readonly gpNextBridge: GpNextBridge;
  /** 启动前暂存的待应用导入数据（非空时内联进 document-start 脚本） */
  private pendingImportJson: string = '';
  /** 注入脚本是否已首次组装并交给页面（运行中切换操控模式时需据此重建脚本）。 */
  private webStarted: boolean = false;

  constructor(deps: StartupCoordinatorDeps, hooks: StartupHooks) {
    this.deps = deps;
    this.hooks = hooks;

    // 1. WebSession 最先就绪：SettingsController、桥与后续 GameWebView 都依赖它。
    this.webSession = new WebSession({
      openExternal: (url: string): void => {
        hooks.openExternal(url);
      },
      pickSavePathStrict: (fileName: string): Promise<string | null> => {
        return deps.filePickerHost.pickSaveTargetStrict(fileName);
      },
      getContext: (): common.UIAbilityContext | undefined => {
        return hooks.getContext();
      },
      updateDownloadProgress: (percent: number): void => {
        hooks.updateDownloadProgress(percent);
      },
      notify: (message: string, duration: number): void => {
        hooks.notify(message, duration);
      },
      loadRawFile: (path: string): Resource => {
        return hooks.loadRawFile(path);
      }
    });
    this.webSession.setDebuggingAccess(ENABLE_WEB_DEBUG);

    // 2. 网页弹框控制器必须在 Web 创建前就绪。
    this.jsDialogController = new JsDialogController((state: JsDialogViewState) => {
      hooks.applyDialogState(state);
    });

    // 3. 设置/刷新率/引擎控制器也在 Web 创建前就绪。
    this.settingsController = new ShellSettingsController(deps.shellPrefs, {
      applyState: (state: ShellSettingsState): void => {
        hooks.applySettingsState(state);
      },
      runJs: (script: string): Promise<string> => this.webSession.runJs(script),
      notify: (message: string, duration: number): void => {
        hooks.notify(message, duration);
      },
      applyControlMode: (mode: string): void => {
        this.webSession.setControlMode(mode);
        // 运行中切换模式：按新模式重建注入脚本（按钮闸门标志随之更新），随后 refreshWeb 才会生效。
        if (this.webStarted) {
          this.rebuildInjectedScript(this.settingsController.getRenderResolution(), mode);
        }
      },
      applyPcStartFullscreen: (enabled: boolean): void => {
        hooks.applyPcStartFullscreen(enabled);
      },
      refreshWeb: (): void => {
        this.webSession.refresh();
      },
      reloadWebWithRenderResolution: (value: string): void => {
        this.reloadWebWithRenderResolution(value);
      }
    });

    // 4. 文件选择器与原生桥都必须在本函数返回前完成，且整体早于 start() 的第一个 await。
    deps.filePickerHost.attach(deps.context, (message: string, duration: number): void => {
      hooks.notify(message, duration);
    });
    this.gpNextBridge = new GpNextBridge(deps.context,
      (url: string): void => {
        hooks.openExternal(url);
      },
      (fileName: string): Promise<string | null> => deps.filePickerHost.pickSaveTarget(fileName),
      (): Promise<void> => hooks.showDataDir(),
      (extensions: string[], multiple: boolean, directory: boolean): Promise<string[]> =>
        deps.filePickerHost.pickOpenTargets(extensions, multiple, directory),
      // 导出失败必须让用户看见（以前只写日志，用户只看到空文件）
      (message: string, duration: number): void => {
        hooks.notify(message, duration);
      });
  }

  /** 同步初始化结果：页面在第一个 await 之前取出并保存引用。 */
  getResources(): StartupResources {
    return {
      webSession: this.webSession,
      jsDialogController: this.jsDialogController,
      settingsController: this.settingsController,
      gpNextBridge: this.gpNextBridge
    };
  }

  /** 设置面板切换渲染分辨率后重建注入脚本并重载页面，让 Cocos 重新创建画布。 */
  private reloadWebWithRenderResolution(value: string): void {
    try {
      const bundle: StartupScriptBundle = buildStartupInjectedScript(
        this.deps.context, '', value, this.settingsController.getControlMode());
      this.hooks.applyInjectedScript(bundle.baseScript, bundle.injectedScript);
      setTimeout((): void => {
        this.webSession.refresh();
      }, 50);
    } catch (err) {
      const error = err as BusinessError;
      console.error(`重建渲染分辨率注入脚本失败: code=${error.code}, message=${error.message}`);
      this.hooks.notify('切换渲染分辨率失败，请重启应用后重试', 4000);
    }
  }

  /** 用给定渲染分辨率与操控模式重建注入脚本；失败只记日志（调用方决定随后的刷新/提示）。 */
  private rebuildInjectedScript(renderResolution: string, controlMode: string): void {
    try {
      const bundle: StartupScriptBundle = buildStartupInjectedScript(
        this.deps.context, '', renderResolution, controlMode);
      this.hooks.applyInjectedScript(bundle.baseScript, bundle.injectedScript);
    } catch (err) {
      const error = err as BusinessError;
      console.error(`重建注入脚本失败: code=${error.code}, message=${error.message}`);
    }
  }

  /**
   * 异步启动段：
   * 1) 先读取待应用导入暂存（它会被内联进 document-start 脚本）；
   * 2) 恢复 Preferences（含操控方式）并同步给 WebSession，早于负载路由；
   * 3) 拼接注入脚本并打开 injectedScriptReady 闸门（失败用初值放行），自检负载；
   * 4) 首次启动提示。
   */
  async start(): Promise<void> {
    const context: common.UIAbilityContext = this.deps.context;

    // A6.2：必须先于注入脚本拼接读一次暂存位 —— 那份 JSON 会被内联进 document-start 脚本，
    // 从而在负载任何代码之前同步写入 localStorage。
    try {
      const prefs = await preferences.getPreferences(context, { name: 'game_save' });
      this.deps.preferenceStore.attach(prefs);
      this.deps.shellPrefs.attach(prefs);
      const staged: string = await this.deps.preferenceStore.getPendingImport();
      if (staged.length > 0) {
        this.pendingImportJson = staged;
        await this.deps.preferenceStore.clearPendingImport();
        console.info(`[A6] 检测到待应用导入数据: ${staged.length} 字符，将内联进注入脚本`);
      }
    } catch (err) {
      const error = err as BusinessError;
      console.error(`读取待应用导入数据失败: code=${error.code}, message=${error.message}`);
    }

    // 操控方式（以及铺满/刷新率）必须先于 injectedScriptReady 恢复：
    // Web 创建后立刻会请求 /assets/main/index.js，路由需要正确的模式。
    try {
      await this.settingsController.restorePreferences();
    } catch (err) {
      const error = err as BusinessError;
      console.error(`恢复壳层偏好失败: code=${error.code}, message=${error.message}`);
    }
    this.webSession.setControlMode(this.settingsController.getControlMode());

    // 注入脚本组装（shim → storage → perf → touch → 待应用导入数据）与负载自检都在服务里。
    // 读文件失败也要放行（用初值=仅 shim），否则页面永远停在加载态。
    try {
      const bundle: StartupScriptBundle = buildStartupInjectedScript(
        context, this.pendingImportJson, this.settingsController.getRenderResolution(),
        this.settingsController.getControlMode());
      this.hooks.applyInjectedScript(bundle.baseScript, bundle.injectedScript);
      this.webStarted = true;
    } catch (err) {
      const error = err as BusinessError;
      console.error(`组装注入脚本失败: code=${error.code}, message=${error.message}`);
    }
    this.hooks.markInjectedScriptReady();   // 闸门打开：此后才允许创建 Web

    const missing: string[] = findMissingPayloadFiles(context);
    if (missing.length > 0) {
      this.hooks.notify(`负载缺失: ${missing.join('、')}`, 8000);
    }

    // 首次启动提示一次：设置面板在长按 GP 按钮里（发现性）
    try {
      const hintSeen: boolean = await this.deps.shellPrefs.loadHintSeen();
      if (!hintSeen) {
        this.hooks.notify('提示：长按右下角 GP 按钮可打开设置', 5000);
        await this.deps.shellPrefs.markHintSeen();
      }
    } catch (err) {
      const error = err as BusinessError;
      console.error(`初始化 Preferences 失败: code=${error.code}, message=${error.message}`);
    }
  }
}
