import { common, Want } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import { FilePickerHost } from '../services/files/FilePickerHost';
import { AppDirectoryEntry, AppDirectoryService, AppFilePreview } from '../services/files/AppDirectoryService';
import { AppDirectoryController, AppDirectoryViewState } from '../services/files/AppDirectoryController';
import { AppStorageItem, AppStorageService } from '../services/files/AppStorageService';
import { AppStorageController, AppStorageViewState } from '../services/files/AppStorageController';
import { AboutInfo, AboutInfoService } from '../services/settings/AboutInfoService';
import { StorageBackupDeps } from '../services/storage/StorageBackup';   // A6：手动导出/导入 localStorage
import { bundleManager } from '@kit.AbilityKit';                // A6：把应用版本写进导出文件
import { BusinessError } from '@kit.BasicServicesKit'; // 确保已导入

import { GpNextBridge } from '../services/gpnext/GpNextBridge';
import { GPNEXT_SHIM } from '../common/GpNextShim';
import { CONTROL_MODE_TOUCH } from '../common/ControlMode';
import { DEFAULT_SCREEN_MODE } from '../common/ScreenMode';
import { SettingsPanel } from '../components/settings/SettingsPanel';
import { StatusToast } from '../components/StatusToast';
import { GpFloatingButton } from '../components/GpFloatingButton';
import { GameWebView } from '../components/GameWebView';
import { PreferenceStore } from '../services/storage/PreferenceStore';
import { ShellPrefs, DEFAULT_EXPECTED_REFRESH } from '../services/storage/ShellPrefs';
import { ShellSettingsController, ShellSettingsState } from '../services/settings/ShellSettingsController';
import { parseVp } from '../common/AspectRatio';
import { GameLoadingView } from '../components/GameLoadingView';
import { JsDialogOverlay } from '../components/JsDialogOverlay';
import { BackupActions, BackupActionCallbacks } from '../services/storage/BackupActions';
import { WebSession } from '../services/web/WebSession';
import { JsDialogController, JsDialogViewState } from '../services/web/JsDialogController';
import {
  describeRefreshVote, formatExpectedRefresh, formatSupportedRefresh, RefreshVoteView
} from '../services/settings/RefreshVotePresentation';
import {
  StartupCoordinator, StartupHooks, StartupResources
} from '../services/web/StartupCoordinator';
import { applyPcWindowMode, isPcWindowMode } from '../services/window/PcWindowMode';


// GP 入口按钮的无操作自动贴边隐藏延迟（ms）。
// 按钮的外观与几何常量（大小 / 留白 / 贴边宽度 / 触摸容差）在 components/GpFloatingButton.ets
const GP_BUTTON_HIDE_DELAY: number = 4000;

// 画面比例约束区间（3:2 ~ 19:10）与换算逻辑都在 common/AspectRatio.ets

// 壳层自己的偏好键名与默认值都在 services/storage/ShellPrefs.ets（与 PreferenceStore 分工不同）


// ==================== 负载目录 ====================
// 负载放在 rawfile/<PAYLOAD_DIR> 下；前缀规则、LRU 缓存与 MIME 都由 services/web/PayloadServer.ets
// 统一负责（单一真相点：想改名只改那里的常量 + .gitignore 一行）。
// 触摸/性能补丁的源文件（留在 rawfile 根，由壳层读入后注入页面，不再依赖 HTML 引用）
// 注入脚本拆成三个职责文件（同一 document-start 脚本内按序拼接）：
//   storageBridge.js（A1 镜像 + A6 导入导出）→ perfHooks.js（渲染档位/降频）→ touchPatch.js（触摸翻译）
// 顺序敏感：A6 的同步导入调用在整条脚本**末尾**，必须晚于 setItem 钩子安装。
// 具体片段名、拼接与负载自检见 services/web/StartupSupport.ets。


@Entry
@Component
struct CocosJSApp {
  // 注入到页面的脚本 = GPNEXT_SHIM（接管 __TAURI_INTERNALS__）+ touchPatch.js（触摸/性能补丁）。
  // 必须合成**一条** ScriptItem：javaScriptOnDocumentStart 按**字典序**而不是数组序执行
  //（SDK 原文：executed in the lexicographic order instead of array sequence），
  // 拆成两条无法保证"先 shim、后 touchPatch"；顺序敏感时应整体改用 runJavaScriptOnDocumentStart。
  // 初值只给 shim，真正内容在 aboutToAppear 里读入 touchPatch.js 后拼接。
  // A6.2：必须是 @State —— 导入后要把"内联了待应用数据"的新脚本换进去，
  // 只有状态变化才会让 Web 组件重新取这个属性（SDK 里没有 runJavaScriptOnDocumentStart 可用）。
  @State private injectedScript: string = GPNEXT_SHIM;
  /**
   * 启动确定性闸门：为 true 之前**不创建 Web 组件**。
   * 理由：注入脚本的拼接发生在 aboutToAppear 的 await 之后（它的初值只有 shim）。
   * 若在此期间 Web 已经开始加载文档，就会出现"脚本还只有 shim"或"原生桥尚未注册"的时序窗口
   * —— 历史上正是这个窗口导致过偶发启动失败（负载 beforeEngineImport 失败 → startup-recovery）。
   * 闸门打开后才创建 Web，于是 bridge 与脚本两件事都变成**确定性**的。
   */
  @State private injectedScriptReady: boolean = false;
  /** A6.2：注入脚本的"不含导入数据"的基底（shim + touchPatch）；重载时以它为底重新拼接 */
  private injectedBaseScript: string = GPNEXT_SHIM;
  private readonly filePickerHost: FilePickerHost = new FilePickerHost();
  // A6：数据备份（手动求全）—— 导出/导入进行中与提示文案
  @State private backupBusy: boolean = false;
  @State private backupHint: string = '';
  // 应用目录（只读查看 gp-next）
  private appDirectoryController?: AppDirectoryController;
  @State private directoryPath: string = '';
  @State private directoryEntries: AppDirectoryEntry[] = [];
  @State private directoryError: string = '';
  @State private directoryCanGoUp: boolean = false;
  @State private directoryTruncated: boolean = false;
  @State private directoryPreview: AppFilePreview | null = null;
  // 存储管理（占用统计与缓存清理）
  private appStorageController?: AppStorageController;
  @State private storageTotalBytes: number = 0;
  @State private storageItems: AppStorageItem[] = [];
  @State private storageError: string = '';
  @State private storagePendingKind: string = '';
  @State private storageMessage: string = '';
  // 关于（应用版本/包名/数据目录）
  @State private aboutVersionName: string = 'unknown';
  @State private aboutVersionCode: number = 0;
  @State private aboutBundleName: string = '';
  @State private aboutDataRoot: string = '';
  private readonly shellPrefs: ShellPrefs = new ShellPrefs();            // 壳层自己的偏好（见 services/storage/ShellPrefs.ets）
  private settingsController?: ShellSettingsController;
  private timeoutId?: number;
  /** 状态提示淡出后清空文案的定时器（M1：原来没跟踪，导致新提示被旧定时器立刻清空） */
  private fadeOutTimer?: number;
  private hideButtonTimer?: number;
  // GP-Next 原生桥：把网页侧的 Tauri 命令（fs / 另存为 / 打开目录）落到 filesDir/gp-next
  private gpNextBridge?: GpNextBridge;
  // Web 对页能力（controller / JS / 代理 / 下载 / Cookie / 资源拦截），第一个 await 前创建
  private webSession?: WebSession;

  @State downloadStatus: string = '';
  @State statusOpacity: number = 1;
  @State isLoading: boolean = true;
  @State progress: number = 0;
  @State webReady: boolean = false;

  // 画面比例约束：容器实测尺寸（vp）与 Web 的目标尺寸 / 居中偏移
  @State containerW: number = 0;
  @State containerH: number = 0;

  // 画面模式：raw 铺满（按高度，窄窗裁边）/ fit 留边（3:2 ~ 19:10）/ stretch 强制拉伸铺满
  @State screenMode: string = DEFAULT_SCREEN_MODE;
  @State private renderResolution: string = '100';
  @State private pcStartFullscreen: boolean = false;
  @State private showPcFullscreenOption: boolean = false;
  // 当前生效的操控方式：touch（触摸为主）/ mouse（鼠标为主），面板切换会立即重启负载
  @State controlMode: string = CONTROL_MODE_TOUCH;

  private readonly preferenceStore: PreferenceStore = new PreferenceStore();   // Preferences 落盘（put 立即 + flush 去抖）
  // 以下设置/刷新率/引擎字段是 ShellSettingsController 状态的 UI 镜像，由控制器统一写入。
  @State expectedRefresh: string = DEFAULT_EXPECTED_REFRESH;
  @State shellSettingsOpen: boolean = false;
  // 设置面板视觉挂载状态：关闭时保持挂载直到退出动画回调 onExited 再卸载。
  @State private settingsOverlayMounted: boolean = false;
  @State currentRefresh: number = 0;
  @State supportedRefresh: number[] = [];
  @State engineFrameRate: string = '读取中…';   // 引擎实际帧率上限（cc.game.frameRate）
  @State inGameFrameRate: string = '—';          // 游戏内「最大帧率」设置
  @State engineFpsMeasured: string = '—';        // 实测帧率（director 帧数采样）
  @State frameSchedulerOn: boolean = false;      // GP-Next「实验帧率调度」是否开启（平板上会明显卡顿）
  @State schedulerFrameRate: string = '已关闭';   // 实验性页的帧率（仅在调度开启时有意义）

  // GP 按钮是否已贴边隐藏（无操作一段时间后自动隐藏，单击唤出）
  @State gpButtonHidden: boolean = false;

  // ===== 网页弹框（alert / confirm / prompt）=====
  // ArkWeb 不提供默认弹框（官方文档："当前，ArkWeb 暂未提供默认的应用弹框"），
  // 且文档明确：不调用 JsResult 的 handleConfirm/handleCancel/handlePromptConfirm 会造成 render 进程阻塞。
  // 所以壳层必须接管这三种弹框——GP-Next 的"导出/另存为"正是靠 prompt 拿文件名的。
  @State jsDialogVisible: boolean = false;
  @State jsDialogKind: string = 'alert';   // alert | confirm | prompt
  @State jsDialogMessage: string = '';
  @State jsDialogInput: string = '';
  private jsDialogController?: JsDialogController;

  async aboutToAppear() {
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
    if (!context) {
      console.error('获取 Context 失败');
      return;
    }
    // ⚠️ StartupCoordinator 的构造是同步初始化段：WebSession / JS 弹框 / 设置控制器 /
    // 文件选择器 / 原生桥必须在第一个 await 之前全部完成。aboutToAppear 是 async 的，
    // 框架只保证第一个 await 之前的同步部分早于 build()/onControllerAttached；
    // 否则 WebSession 注册原生桥时会看到 gpNextBridge 还是 undefined，导致页面启动失败。
    const hooks: StartupHooks = {
      applyDialogState: (state: JsDialogViewState): void => {
        this.jsDialogVisible = state.visible;
        this.jsDialogKind = state.kind;
        this.jsDialogMessage = state.message;
        this.jsDialogInput = state.defaultValue;
      },
      applySettingsState: (state: ShellSettingsState): void => {
        const wasOpen: boolean = this.shellSettingsOpen;
        this.shellSettingsOpen = state.shellSettingsOpen;
        if (state.shellSettingsOpen) {
          this.settingsOverlayMounted = true;
        }
        this.screenMode = state.screenMode;
        this.renderResolution = state.renderResolution;
        this.pcStartFullscreen = state.pcStartFullscreen;
        this.showPcFullscreenOption = state.showPcFullscreenOption;
        this.controlMode = state.controlMode;
        this.expectedRefresh = state.expectedRefresh;
        this.currentRefresh = state.currentRefresh;
        this.supportedRefresh = state.supportedRefresh;
        this.engineFrameRate = state.engineFrameRate;
        this.inGameFrameRate = state.inGameFrameRate;
        this.engineFpsMeasured = state.engineFpsMeasured;
        this.frameSchedulerOn = state.frameSchedulerOn;
        this.schedulerFrameRate = state.schedulerFrameRate;
        // 每次打开设置面板都刷新一次应用目录，避免展示 GP-Next 操作前的旧列表。
        if (state.shellSettingsOpen && !wasOpen) {
          this.appDirectoryController?.refresh();
          this.appStorageController?.refresh();
        }
      },
      applyInjectedScript: (baseScript: string, injectedScript: string): void => {
        this.injectedBaseScript = baseScript;
        this.injectedScript = injectedScript;
      },
      markInjectedScriptReady: (): void => {
        this.injectedScriptReady = true;
      },
      notify: (message: string, duration: number): void => {
        this.showStatusMessage(message, duration);
      },
      applyPcStartFullscreen: (enabled: boolean): void => {
        this.applyPcStartFullscreen(enabled);
      },
      openExternal: (url: string): void => {
        this.openExternal(url);
      },
      showDataDir: (): Promise<void> => this.showDataDir(),
      getContext: (): common.UIAbilityContext | undefined => {
        return this.getUIContext()?.getHostContext() as common.UIAbilityContext;
      },
      updateDownloadProgress: (percent: number): void => {
        // 仅当当前文案是"下载中"才刷新百分比，避免覆盖刚弹出的其它提示
        if (this.downloadStatus.startsWith('下载中')) {
          this.downloadStatus = `下载中: ${percent}%`;
        }
      },
      loadRawFile: (path: string): Resource => $rawfile(path)
    };
    const coordinator = new StartupCoordinator({
      context: context,
      filePickerHost: this.filePickerHost,
      preferenceStore: this.preferenceStore,
      shellPrefs: this.shellPrefs
    }, hooks);
    // 同步初始化结果必须在第一个 await 之前交给页面字段（build / 代理注册稍后会用到）。
    const resources: StartupResources = coordinator.getResources();
    this.webSession = resources.webSession;
    this.jsDialogController = resources.jsDialogController;
    this.settingsController = resources.settingsController;
    this.gpNextBridge = resources.gpNextBridge;
    this.appDirectoryController = new AppDirectoryController(
      new AppDirectoryService(resources.gpNextBridge.getRootPath()),
      (state: AppDirectoryViewState): void => {
        this.directoryPath = state.path;
        this.directoryEntries = state.entries;
        this.directoryError = state.error;
        this.directoryCanGoUp = state.canGoUp;
        this.directoryTruncated = state.truncated;
        this.directoryPreview = state.preview;
      });
    this.appStorageController = new AppStorageController(
      new AppStorageService(resources.gpNextBridge.getRootPath()),
      (state: AppStorageViewState): void => {
        this.storageTotalBytes = state.totalBytes;
        this.storageItems = state.items;
        this.storageError = state.error;
        this.storagePendingKind = state.pendingClearKind;
        this.storageMessage = state.message;
      });
    const about: AboutInfo = AboutInfoService.collect(context, resources.gpNextBridge.getRootPath());
    this.aboutVersionName = about.versionName;
    this.aboutVersionCode = about.versionCode;
    this.aboutBundleName = about.bundleName;
    this.aboutDataRoot = about.dataRoot;

    await coordinator.start();

    // 启动后开始计时：无操作一段时间后把 GP 按钮贴边隐藏
    this.scheduleGpHide();

    // 期望帧率投票（页面可见期间持有；页面不可见时在 onPageHide 里停掉）
    this.settingsController?.startHighRefreshVote();
  }


  /** 面板用：期望刷新率的可读文案 */
  private expectedRefreshLabel(): string {
    return formatExpectedRefresh(this.expectedRefresh);
  }

  /** 面板用：期望刷新率投票的结构化展示（纯计算见 services/settings/RefreshVotePresentation.ets） */
  private refreshVoteInfo(): RefreshVoteView {
    return describeRefreshVote(this.expectedRefresh, this.currentRefresh, this.supportedRefresh);
  }

  private refreshStateTitle(): string {
    return this.refreshVoteInfo().title;
  }

  private refreshStateDetail(): string {
    return this.refreshVoteInfo().detail;
  }

  private refreshStateTone(): string {
    return this.refreshVoteInfo().tone;
  }

  /** 面板用：屏幕刷新率档位（不带“屏幕档位：”前缀，标题由面板绘制） */
  private supportedRefreshText(): string {
    return formatSupportedRefresh(this.supportedRefresh);
  }

  /** 让 GP 按钮在无操作一段时间后自动贴边隐藏；任何与它的交互都会重新计时 */
  private scheduleGpHide(): void {
    if (this.hideButtonTimer !== undefined) {
      clearTimeout(this.hideButtonTimer);
    }
    this.hideButtonTimer = setTimeout(() => {
      this.hideButtonTimer = undefined;
      this.setGpButtonHidden(true);
    }, GP_BUTTON_HIDE_DELAY);
  }

  /** 显示 / 贴边隐藏 GP 按钮（带过渡动画）；唤出后重新计时 */
  private setGpButtonHidden(hidden: boolean): void {
    if (this.gpButtonHidden === hidden) {
      return;
    }
    this.getUIContext()?.animateTo({ duration: 220, curve: Curve.EaseInOut }, () => {
      this.gpButtonHidden = hidden;
    });
    if (!hidden) {
      this.scheduleGpHide();
    }
  }


  /** 弹出网页对话框；状态、超时与 JsResult 生命周期见 services/web/JsDialogController.ets */
  private showJsDialog(kind: string, message: string, defaultValue: string,
    reply: (ok: boolean, text: string) => void): void {
    this.jsDialogController?.show(kind, message, defaultValue, reply);
  }

  /** 结束网页对话框并回传当前输入（alert/confirm 忽略文本，prompt 使用输入文本） */
  private finishJsDialog(ok: boolean): void {
    this.jsDialogController?.finish(ok, this.jsDialogInput);
  }

  /** 外部链接交给系统浏览器；startAbility 失败时退回 App Linking（openLink） */
  private openExternal(url: string): void {
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
    if (!context) {
      console.error(`打开外链失败：Context 无效 ${url}`);
      return;
    }
    const want: Want = {
      action: 'ohos.want.action.viewData',
      entities: ['entity.system.browsable'],
      uri: url,
      parameters: { 'ohos.ability.params.showDefaultPicker': true }
    };
    context.startAbility(want)
      .then(() => {
        console.info(`已交由系统浏览器打开: ${url}`);
      })
      .catch((err: BusinessError) => {
        console.error(`startAbility 打开外链失败: code=${err.code}, message=${err.message}，改用 openLink`);
        context.openLink(url).catch((linkErr: BusinessError) => {
          console.error(`openLink 亦失败: code=${linkErr.code}, message=${linkErr.message}`);
        });
      });
  }

  /**
   * 「打开目录」：桌面版会拉起资源管理器；鸿蒙的应用沙箱是私有的，系统文件管理器进不来，
   * 所以改成**把 gp-next 目录内容列出来**（比之前会弹一个不相关的导入选择器要诚实）。
   */
  private async showDataDir(): Promise<void> {
    if (!this.gpNextBridge) {
      return;
    }
    try {
      const summary = this.gpNextBridge.summarizeDataDir();
      this.showStatusMessage(summary, 8000);
    } catch (err) {
      const error = err as BusinessError;
      console.error(`读取 gp-next 目录失败: ${error.message}`);
      this.showStatusMessage(`读取目录失败：${error.message}`, 4000);
    }
  }

  private async importPackages(): Promise<void> {
    if (!this.gpNextBridge) {
      return;
    }
    const uris: string[] = await this.filePickerHost.selectPackFiles();
    if (uris.length === 0) {
      this.showStatusMessage('已取消导入', 2000);
      return;
    }
    this.showStatusMessage('正在导入数据包…', 60000);
    const summary = await this.gpNextBridge.importPackages(uris);
    this.showStatusMessage(summary, 6000);
    // 导入的是磁盘上的包，需要让面板重新扫描。注意 gpNext 的公开 API 里并没有 reload，
    // 所以直接点补丁页的"重新加载所有补丁"按钮（导入入口就在该页，按钮必定已在 DOM 中）。
    try {
      await this.runJs(`(function(){
        var hits = Array.prototype.slice.call(document.querySelectorAll('button')).filter(function (b) {
          return /重新加载所有补丁|Reload All Patches/i.test(b.innerText || '');
        });
        if (hits.length > 0) { hits[0].click(); return; }
        var g = window.gpNext;
        if (g && typeof g.reload === 'function') { g.reload(); }
      })();`);
    } catch (err) {
      console.error('通知 GP-Next 重载失败', err);
    }
  }

  /** 页面重新可见：恢复期望帧率投票 */
  onPageShow() {
    this.settingsController?.startHighRefreshVote();
  }

  /** 页面不可见（切后台 / 跳转）：停止投票，避免空刷帧与额外功耗 */
  onPageHide() {
    this.settingsController?.pause();   // 停止投票、关闭设置面板并清理轮询定时器
    this.settingsOverlayMounted = false;   // 页面不可见时直接卸载，避免退出动画定时器悬挂
    this.preferenceStore.flushNow();   // 页面不可见：把去抖中的存档立刻落盘
  }

  aboutToDisappear() {
    // 页面销毁：停掉期望帧率投票 + 关掉设置面板（清理轮询定时器）
    this.settingsController?.dispose();
    this.preferenceStore.flushNow();   // 页面销毁前把去抖中的存档落盘
    if (this.timeoutId) clearTimeout(this.timeoutId);
    if (this.hideButtonTimer !== undefined) {
      clearTimeout(this.hideButtonTimer);
      this.hideButtonTimer = undefined;
    }

  }

  // ==================== NativeStorage 代理方法（实现见 services/storage/PreferenceStore.ets）====================
  // ⚠️ 这两个方法**必须留在页面上**、名字与签名不能变：
  //    页面是用 registerJavaScriptProxy(this, 'NativeStorage', [...]) 把自己注册成代理的，
  //    换成别的对象会改变代理调用里的 this 绑定（第 4 步拆分就踩过这个坑，已回退）。
  //    这里只做一行转发，落盘策略（put 立即 + flush 去抖）在 PreferenceStore 里。

  /** Web 侧 localStorage.setItem（白名单键）→ Preferences */
  public async saveToNative(key: string, value: string): Promise<void> {
    return this.preferenceStore.save(key, value);
  }

  /** Web 侧 localStorage.getItem ← Preferences */
  /**
   * A1：原生侧枚举"已持久化的键"（固定键 ∪ gpn_ 前缀）。
   * 页面在启动时先问这个列表，再逐个 loadFromNative 回填 —— 否则清缓存后页面不知道该恢复哪些键。
   */
  public async persistedKeys(): Promise<string> {
    const keys: string[] = await this.preferenceStore.listPersistedKeys();
    return JSON.stringify(keys);
  }

  public async loadFromNative(key: string): Promise<string> {
    return this.preferenceStore.load(key);
  }



  private showStatusMessage(message: string, duration: number = 3000) {
    if (this.timeoutId) clearTimeout(this.timeoutId);
    // 关键：上一条提示的"淡出后清空"定时器也要取消，否则它会在新提示刚出现时把文案清掉
    if (this.fadeOutTimer !== undefined) {
      clearTimeout(this.fadeOutTimer);
      this.fadeOutTimer = undefined;
    }
    this.statusOpacity = 1;
    this.downloadStatus = message;
    this.timeoutId = setTimeout(() => {
      this.getUIContext()?.animateTo({ duration: 300 }, () => { this.statusOpacity = 0; });
      this.fadeOutTimer = setTimeout(() => {
        this.downloadStatus = '';
        this.statusOpacity = 1;
        this.fadeOutTimer = undefined;
      }, 300);
      this.timeoutId = undefined;
    }, duration);
  }

  /** 设置面板切换“启动时全屏”后，PC/电脑模式下立即应用；普通平板模式不改变窗口。 */
  private async applyPcStartFullscreen(enabled: boolean): Promise<void> {
    try {
      const context = this.getUIContext()?.getHostContext() as common.UIAbilityContext;
      if (!context) {
        return;
      }
      const mainWindow = await window.getLastWindow(context);
      if (!isPcWindowMode(mainWindow)) {
        return;
      }
      await applyPcWindowMode(mainWindow, true, enabled);
    } catch (err) {
      const error = err as BusinessError;
      console.error(`切换启动全屏失败: code=${error.code}, message=${error.message}`);
      this.showStatusMessage('切换全屏失败', 2000);
    }
  }

  @Builder
  dialogOverlay() {
    if (this.jsDialogVisible) {
      JsDialogOverlay({
        kind: this.jsDialogKind,
        message: this.jsDialogMessage,
        input: this.jsDialogInput,
        onInputChange: (value: string) => {
          this.jsDialogInput = value;
        },
        onCancel: () => {
          this.finishJsDialog(false);
        },
        onConfirm: () => {
          this.finishJsDialog(true);
        }
      })
    }
  }

  @Builder
  gpEntryOverlay() {
    // GP-Next 面板入口（组件只管外观与手势；唤醒 / 重新计时 / 打开哪个面板由本页决定）
    GpFloatingButton({
      hidden: this.gpButtonHidden,
      onShortPress: () => {
        // 观测日志：隐藏态手势只会"唤醒"，第二次才执行动作 —— 自动化测试据此判断手势是否生效
        console.info(`[shell] GP 单击 hidden=${this.gpButtonHidden}`);
        if (this.gpButtonHidden) {   // 已隐藏时单击先唤出
          this.setGpButtonHidden(false);
          console.info('[shell] GP 单击 → 仅唤醒');
          return;
        }
        this.scheduleGpHide();       // 可见态：执行动作并重新计时
        this.settingsController?.openGpNextPanel();      // 打开 GP-Next 面板
      },
      onLongPress: () => {
        console.info(`[shell] GP 长按 hidden=${this.gpButtonHidden}`);
        if (this.gpButtonHidden) {   // 已隐藏时长按先唤出，避免误触切换
          this.setGpButtonHidden(false);
          console.info('[shell] GP 长按 → 仅唤醒');
          return;
        }
        this.scheduleGpHide();
        this.settingsController?.openShellSettings();    // 长按 = 壳层设置面板
      }
    })
  }

  @Builder
  settingsOverlay() {
    // 壳层设置面板（长按 GP 按钮打开）；放在最后 = 图层最上，可拦截触摸
    if (this.settingsOverlayMounted) {
      SettingsPanel({
        visible: this.shellSettingsOpen,
        onExited: () => { this.settingsOverlayMounted = false; },
        screenMode: this.screenMode,
        renderResolution: this.renderResolution,
        pcStartFullscreen: this.pcStartFullscreen,
        showPcFullscreenOption: this.showPcFullscreenOption,
        controlMode: this.controlMode,
        currentRefresh: this.currentRefresh,
        expectedRefresh: this.expectedRefresh,
        expectedLabel: this.expectedRefreshLabel(),
        refreshStateTitle: this.refreshStateTitle(),
        refreshStateDetail: this.refreshStateDetail(),
        refreshStateTone: this.refreshStateTone(),
        supportedText: this.supportedRefreshText(),
        engineFrameRate: this.engineFrameRate,
        inGameFrameRate: this.inGameFrameRate,
        engineFpsMeasured: this.engineFpsMeasured,
        schedulerFrameRate: this.schedulerFrameRate,
        frameSchedulerOn: this.frameSchedulerOn,
        backupHint: this.backupHint,
        backupBusy: this.backupBusy,
        directoryPath: this.directoryPath,
        directoryEntries: this.directoryEntries,
        directoryError: this.directoryError,
        directoryCanGoUp: this.directoryCanGoUp,
        directoryTruncated: this.directoryTruncated,
        directoryPreview: this.directoryPreview,
        storageTotalBytes: this.storageTotalBytes,
        storageItems: this.storageItems,
        storageError: this.storageError,
        storagePendingKind: this.storagePendingKind,
        storageMessage: this.storageMessage,
        aboutVersionName: this.aboutVersionName,
        aboutVersionCode: this.aboutVersionCode,
        aboutBundleName: this.aboutBundleName,
        aboutDataRoot: this.aboutDataRoot,
        onClose: () => { this.settingsController?.closeShellSettings(); },
        onPickScreenMode: (value: string) => { this.settingsController?.setScreenMode(value); },
        onPickRenderResolution: (value: string) => { this.settingsController?.setRenderResolution(value); },
        onTogglePcStartFullscreen: () => { this.settingsController?.togglePcStartFullscreen(); },
        onPickControlMode: (value: string) => { this.settingsController?.setControlMode(value); },
        onPickRefresh: (value: string) => { this.settingsController?.setExpectedRefresh(value); },
        onRefreshEngine: () => {
          this.settingsController?.readEngineFrameRate();
          this.settingsController?.measureEngineFps();
        },
        onForceUnlimited: () => { this.settingsController?.forceUnlimitedFrameRate(); },
        onOpenGpNext: () => { this.settingsController?.openGpNextPanel(); },
        onDisableScheduler: () => { this.settingsController?.disableExperimentalScheduler(); },
        onExportStorage: () => { this.exportStorageToFile(); },
        onImportStorage: () => { this.importStorageFromFile(); },
        onDirectoryOpen: (relativePath: string) => {
          this.appDirectoryController?.openDirectory(relativePath);
        },
        onDirectoryUp: () => { this.appDirectoryController?.goUp(); },
        onDirectoryRefresh: () => { this.appDirectoryController?.refresh(); },
        onDirectoryOpenFile: (relativePath: string) => {
          this.appDirectoryController?.openFile(relativePath);
        },
        onDirectoryClosePreview: () => { this.appDirectoryController?.closePreview(); },
        onStorageRequestClear: (kind: string) => {
          this.appStorageController?.requestClear(kind);
        },
        onStorageConfirmClear: () => {
          this.appStorageController?.confirmClear();
          this.appDirectoryController?.refresh();
        },
        onStorageCancelClear: () => { this.appStorageController?.cancelClear(); },
        onStorageRefresh: () => { this.appStorageController?.refresh(); }
      })
    }
  }

  build() {
    // 根容器用 Stack：Web 铺满整屏，状态提示与 GP-Next 入口按钮分别叠加到顶部和右下角。
    // 叠加层只占用自身命中区域（状态栏另外放行触摸），不会遮挡游戏其余区域的操作。
    Stack({ alignContent: Alignment.BottomEnd }) {
      // ⚠️ 启动确定性：脚本就绪前不创建 Web（见 injectedScriptReady 的注释）。
      // 未就绪时给一个纯黑加载态，通常只出现一两帧。
      if (this.injectedScriptReady) {
        GameWebView({
          controller: this.webSession?.getController(),
          script: this.injectedScript,
          screenMode: this.screenMode,
          containerW: this.containerW,
          containerH: this.containerH,
          onControllerAttachedEvent: () => {
            // onControllerAttached 在页面加载前触发；NativeStorage 宿主仍传页面实例 this。
            this.webSession?.registerPageProxies(this, this.gpNextBridge);
          },
          onPageBeginEvent: () => {
            this.isLoading = true;
            this.webReady = false;
          },
          onProgressEvent: (percent: number) => {
            this.progress = percent;
          },
          onPageEndEvent: () => {
            this.isLoading = false;
            this.settingsController?.warnIfExperimentalSchedulerOn();
            this.webReady = true;
            this.webSession?.onPageEnd();
          },
          onWindowOpen: (target: string) => {
            this.webSession?.handleWindowNew(target);
          },
          onInterceptRequestEvent: (url: string) => {
            return this.webSession ? this.webSession.servePayload(url) : null;
          },
          onLoadInterceptEvent: (url: string, isMainFrame: boolean): boolean => {
            return this.webSession ? this.webSession.shouldInterceptLoad(url, isMainFrame) : false;
          },
          showJsDialog: (kind: string, message: string, defaultValue: string,
            reply: (ok: boolean, text: string) => void): void => {
            this.showJsDialog(kind, message, defaultValue, reply);
          }
        })
      } else {
        GameLoadingView()
      }

      // 状态提示 + 加载进度条（叠加在画面顶部，放行触摸；组件见 components/StatusToast.ets）
      StatusToast({
        message: this.downloadStatus,
        statusOpacity: this.statusOpacity,
        loading: this.isLoading,
        progress: this.progress
      })

      this.dialogOverlay()

      this.gpEntryOverlay()
      this.settingsOverlay()
    }
    .width('100%')
    .height('100%')
    .backgroundColor(Color.Black)   // 比例留边时四周的黑边
    .onAreaChange((_oldArea: Area, newArea: Area) => {
      // 用实际容器尺寸而非 display 尺寸：小窗 / 分屏 / 2in1 窗口模式下同样正确。
      // width/height 静态类型是 Length，可能是带单位字符串，故统一走 parseVp 兜底。
      const w = parseVp(newArea.width);
      const h = parseVp(newArea.height);
      if (w !== this.containerW || h !== this.containerH) {
        this.containerW = w;
        this.containerH = h;
      }
    })
  }

  private backupCallbacks(): BackupActionCallbacks {
    return {
      setBusy: (busy: boolean): void => { this.backupBusy = busy; },
      setHint: (hint: string): void => { this.backupHint = hint; },
      notify: (message: string, duration: number): void => { this.showStatusMessage(message, duration); }
    };
  }

  /** A6：导出当前全部 localStorage 到用户选择的位置（编排见 services/storage/BackupActions.ets） */
  private async exportStorageToFile(): Promise<void> {
    if (this.backupBusy) { return; }
    await new BackupActions(this.buildBackupDeps(), this.backupCallbacks()).exportAll();
  }

  /** A6：从备份文件导入（只覆盖、从不删除；导入前自动备份当前状态） */
  private async importStorageFromFile(): Promise<void> {
    if (this.backupBusy) { return; }
    await new BackupActions(this.buildBackupDeps(), this.backupCallbacks()).importFromFile();
  }

  /** A6：把页面能力与本机上下文打包给 StorageBackup（服务层不直接依赖页面） */
  /**
   * 在页面上下文执行 JS。
   * `runJavaScript` 会抛（控制器未绑定 / 调用线程不对等），这里统一记日志后**原样抛出** ——
   * 所有调用点都已有 try/catch，行为与改动前一致；包一层只为满足 ArkTS Check 的"特殊处理"要求。
   */
  private runJs(script: string): Promise<string> {
    if (!this.webSession) {
      return Promise.reject(new Error('WebSession 未初始化'));
    }
    return this.webSession.runJs(script);
  }

  private buildBackupDeps(): StorageBackupDeps {
    const context = this.getUIContext()?.getHostContext() as common.UIAbilityContext;
    return {
      runJs: (script: string): Promise<string> => this.runJs(script),
      pickSavePath: (fileName: string): Promise<string | null> => this.filePickerHost.pickSaveTarget(fileName),
      pickStorageFile: (): Promise<string | null> => this.filePickerHost.pickStorageFile(),
      notify: (message: string, duration: number): void => { this.showStatusMessage(message, duration); },
      stageImport: (entriesJson: string): Promise<void> => this.preferenceStore.stagePendingImport(entriesJson),
      reload: (entriesJson: string): void => {
        // A6.2：⚠️ 必须把 @State 改成**不同的值**，否则 Web 组件不会重新取 attribute，
        // 重载后的注入脚本里就没有这份数据（导入会静默不生效）。
        this.injectedScript = this.injectedBaseScript
          + '\n;\nwindow.__pvzApplyImportSync(' + JSON.stringify(entriesJson) + ');';
        console.info(`[A6] 注入脚本已更新（内联 ${entriesJson.length} 字符导入数据），即将重新加载`);
        // 等一帧让组件取到新 attribute，再整页重载
        setTimeout(() => {
          try {
            this.webSession?.refresh();
          } catch (refreshErr) {
            const refreshError = refreshErr as BusinessError;
            console.error(`重新加载页面失败: code=${refreshError.code}, message=${refreshError.message}`);
          }
        }, 150);
      },
      filesDir: context !== undefined && context !== null ? context.filesDir : '',
      appVersion: this.readAppVersion()
    };
  }

  /** A6：读取应用版本（失败不影响功能，写 'unknown'） */
  private readAppVersion(): string {
    try {
      const info = bundleManager.getBundleInfoForSelfSync(bundleManager.BundleFlag.GET_BUNDLE_INFO_DEFAULT);
      return info.versionName;
    } catch (err) {
      return 'unknown';
    }
  }

}
