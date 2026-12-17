import { webview } from '@kit.ArkWeb';
import { common, Want } from '@kit.AbilityKit';
import { FilePickerHost } from '../services/FilePickerHost';
import { StorageBackupDeps } from '../services/StorageBackup';   // A6：手动导出/导入 localStorage
import { bundleManager } from '@kit.AbilityKit';                // A6：把应用版本写进导出文件
import { preferences } from '@kit.ArkData';
import { BusinessError } from '@kit.BasicServicesKit'; // 确保已导入

import { GpNextBridge } from '../services/gpnext/GpNextBridge';
import { GPNEXT_SHIM } from '../common/GpNextShim';
import { SettingsPanel } from '../components/settings/SettingsPanel';
import { StatusToast } from '../components/StatusToast';
import { GpFloatingButton } from '../components/GpFloatingButton';
import { PayloadServer } from '../services/PayloadServer';
import { PreferenceStore } from '../services/PreferenceStore';
import { DownloadSaver } from '../services/DownloadSaver';
import { ShellPrefs, DEFAULT_EXPECTED_REFRESH } from '../services/ShellPrefs';
import { ShellSettingsController, ShellSettingsState } from '../services/ShellSettingsController';
import { parseVp, computeAspectLayout } from '../common/AspectRatio';
import { GameLoadingView } from '../components/GameLoadingView';
import { JsDialogOverlay } from '../components/JsDialogOverlay';
import { BackupActions, BackupActionCallbacks } from '../services/BackupActions';
import { JsDialogController, JsDialogViewState } from '../services/JsDialogController';
import {
  describeRefreshVote, formatExpectedRefresh, formatSupportedRefresh, RefreshVoteView
} from '../services/RefreshVotePresentation';
import {
  buildStartupInjectedScript, findMissingPayloadFiles, StartupScriptBundle
} from '../services/StartupSupport';


// GP 入口按钮的无操作自动贴边隐藏延迟（ms）。
// 按钮的外观与几何常量（大小 / 留白 / 贴边宽度 / 触摸容差）在 components/GpFloatingButton.ets
const GP_BUTTON_HIDE_DELAY: number = 4000;

// Web 调试开关（DevTools）：置 true 后可用 hdc fport + chrome://inspect 排查 GP-Next 的失败点。
// ArkWeb 默认关闭；正式发布保持 false（DevTools 常驻会带来额外开销与调试面暴露）。
// 需要排查时改回 true 重新构建即可。
const ENABLE_WEB_DEBUG: boolean = false;

// 画面比例约束区间（3:2 ~ 17:9）与换算逻辑都在 common/AspectRatio.ets

// 壳层自己的偏好键名与默认值都在 services/ShellPrefs.ets（与 PreferenceStore 分工不同）


// ==================== 负载目录 ====================
// 负载放在 rawfile/<PAYLOAD_DIR> 下；前缀规则、LRU 缓存与 MIME 都由 services/PayloadServer.ets
// 统一负责（单一真相点：想改名只改那里的常量 + .gitignore 一行）。
// 触摸/性能补丁的源文件（留在 rawfile 根，由壳层读入后注入页面，不再依赖 HTML 引用）
// 注入脚本拆成三个职责文件（同一 document-start 脚本内按序拼接）：
//   storageBridge.js（A1 镜像 + A6 导入导出）→ perfHooks.js（渲染档位/降频）→ touchPatch.js（触摸翻译）
// 顺序敏感：A6 的同步导入调用在整条脚本**末尾**，必须晚于 setItem 钩子安装。
// 具体片段名、拼接与负载自检见 services/StartupSupport.ets。


@Entry
@Component
struct CocosJSApp {
  private webController: webview.WebviewController = new webview.WebviewController();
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
  private readonly downloadSaver: DownloadSaver = new DownloadSaver();   // 下载回调 + 落盘（见 services/DownloadSaver.ets）
  // A6：数据备份（手动求全）—— 导出/导入进行中与提示文案
  @State private backupBusy: boolean = false;
  @State private backupHint: string = '';
  /** A6.2：本次启动前暂存的待应用导入数据（非空时会被内联进注入脚本）*/
  private pendingImportJson: string = '';
  private readonly shellPrefs: ShellPrefs = new ShellPrefs();            // 壳层自己的偏好（见 services/ShellPrefs.ets）
  private settingsController?: ShellSettingsController;
  private timeoutId?: number;
  /** 状态提示淡出后清空文案的定时器（M1：原来没跟踪，导致新提示被旧定时器立刻清空） */
  private fadeOutTimer?: number;
  private hideButtonTimer?: number;
  private prefs?: preferences.Preferences;
  // GP-Next 原生桥：把网页侧的 Tauri 命令（fs / 另存为 / 打开目录）落到 filesDir/gp-next
  private gpNextBridge?: GpNextBridge;

  @State downloadStatus: string = '';
  @State statusOpacity: number = 1;
  @State isLoading: boolean = true;
  @State progress: number = 0;
  @State webReady: boolean = false;

  // 画面比例约束：容器实测尺寸（vp）与 Web 的目标尺寸 / 居中偏移
  @State containerW: number = 0;
  @State containerH: number = 0;

  // true：Web 铺满整屏；false：约束在 3:2 ~ 17:9，超出部分留黑边
  @State isFillScreen: boolean = false;

  private readonly preferenceStore: PreferenceStore = new PreferenceStore();   // Preferences 落盘（put 立即 + flush 去抖）
  // 以下设置/刷新率/引擎字段是 ShellSettingsController 状态的 UI 镜像，由控制器统一写入。
  @State expectedRefresh: string = DEFAULT_EXPECTED_REFRESH;
  @State shellSettingsOpen: boolean = false;
  @State currentRefresh: number = 0;
  @State supportedRefresh: number[] = [];
  @State engineFrameRate: string = '读取中…';   // GP-Next 的帧率设置值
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
    // 网页弹框控制器必须在 Web 创建前就绪；这里只把控制器状态映射到本页 @State。
    this.jsDialogController = new JsDialogController((state: JsDialogViewState) => {
      this.jsDialogVisible = state.visible;
      this.jsDialogKind = state.kind;
      this.jsDialogMessage = state.message;
      this.jsDialogInput = state.defaultValue;
    });
    // 设置/刷新率/引擎控制器也在 Web 创建前就绪；页面里的 @State 只作为 UI 镜像。
    this.settingsController = new ShellSettingsController(this.shellPrefs, {
      applyState: (state: ShellSettingsState): void => {
        this.shellSettingsOpen = state.shellSettingsOpen;
        this.isFillScreen = state.isFillScreen;
        this.expectedRefresh = state.expectedRefresh;
        this.currentRefresh = state.currentRefresh;
        this.supportedRefresh = state.supportedRefresh;
        this.engineFrameRate = state.engineFrameRate;
        this.engineFpsMeasured = state.engineFpsMeasured;
        this.frameSchedulerOn = state.frameSchedulerOn;
        this.schedulerFrameRate = state.schedulerFrameRate;
      },
      runJs: (script: string): Promise<string> => this.runJsSafely(script),
      notify: (message: string, duration: number): void => {
        this.showStatusMessage(message, duration);
      },
      refreshWeb: (): void => {
        this.webController.refresh();
      }
    });
    // 打开 Web 调试（官方建议在 aboutToAppear 中设置）
    try {
      webview.WebviewController.setWebDebuggingAccess(ENABLE_WEB_DEBUG);
      console.info(`Web 调试: ${ENABLE_WEB_DEBUG ? '已开启' : '已关闭'}`);
    } catch (err) {
      const error = err as BusinessError;
      console.error(`设置 Web 调试失败: code=${error.code}, message=${error.message}`);
    }
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
    if (!context) {
      console.error('获取 Context 失败');
      return;
    }
    this.filePickerHost.attach(context, (message: string, duration: number): void => {
      this.showStatusMessage(message, duration);
    });

    // ⚠️ 建桥必须放在**本函数第一个 await 之前**！
    // aboutToAppear 是 async 的，框架**不等它** —— 只保证"第一个 await 之前的同步部分"
    // 早于 build()/onControllerAttached 完成。曾把读暂存位的 await 插在建桥之前，
    // 结果 onControllerAttached 先跑、registerGpNextBridge() 看到 gpNextBridge 还是 undefined
    // ⇒ 跳过注册 ⇒ 页面 document-start 调 __gpNextNative.invoke 报"原生桥尚未就绪"
    // ⇒ 负载 beforeEngineImport 的 fs|exists 失败 ⇒ Cocos 启动失败 ⇒ 触发负载的 startup-recovery。
    // 原生桥需要宿主提供三件事：打开外链、另存为、导入数据包
    // （ArkTS 不允许用对象字面量实现带方法的接口，故直接传函数）
    this.gpNextBridge = new GpNextBridge(context,
      (url: string) => {
        this.openExternal(url);
      },
      (fileName: string) => this.filePickerHost.pickSaveTarget(fileName),
      () => this.showDataDir(),
      (extensions: string[], multiple: boolean, directory: boolean) =>
        this.filePickerHost.pickOpenTargets(extensions, multiple, directory),
      // 导出失败必须让用户看见（以前只写日志，用户只看到空文件）
      (message: string, duration: number): void => {
        this.showStatusMessage(message, duration);
      });

    // A6.2：必须先于注入脚本拼接读一次暂存位 —— 那份 JSON 会被内联进 document-start 脚本，
    // 从而在负载任何代码之前同步写入 localStorage。
    try {
      this.prefs = await preferences.getPreferences(context, { name: 'game_save' });
      this.preferenceStore.attach(this.prefs);
      const staged = await this.preferenceStore.getPendingImport();
      if (staged.length > 0) {
        this.pendingImportJson = staged;
        await this.preferenceStore.clearPendingImport();
        console.info(`[A6] 检测到待应用导入数据: ${staged.length} 字符，将内联进注入脚本`);
      }
    } catch (err) {
      const error = err as BusinessError;
      console.error(`读取待应用导入数据失败: code=${error.code}, message=${error.message}`);
    }

    // 注入脚本组装（shim → storage → perf → touch → 待应用导入数据）与负载自检都在服务里。
    // 读文件失败也要放行（用初值=仅 shim），否则页面永远停在加载态。
    try {
      const bundle: StartupScriptBundle = buildStartupInjectedScript(context, this.pendingImportJson);
      this.injectedBaseScript = bundle.baseScript;
      this.injectedScript = bundle.injectedScript;
    } catch (err) {
      const error = err as BusinessError;
      console.error(`组装注入脚本失败: code=${error.code}, message=${error.message}`);
    }
    this.injectedScriptReady = true;   // 闸门打开：此后才允许创建 Web

    const missing: string[] = findMissingPayloadFiles(context);
    if (missing.length > 0) {
      this.showStatusMessage(`负载缺失: ${missing.join('、')}`, 8000);
    }



    // 初始化 Preferences
    try {
      // M3：两种重载都有效 —— 官方文档把 Options 形式标为「10+」（API 10 新增能力），
      // 并没有废弃 getPreferences(context, name: string)。这里用 Options 形式只是因为键名显式、不易写错。
      this.prefs = await preferences.getPreferences(context, { name: 'game_save' });
      this.preferenceStore.attach(this.prefs);   // 交给落盘层（Web 侧白名单键的持久化）
      this.shellPrefs.attach(this.prefs);        // 交给壳层偏好（铺满 / 期望刷新率 / 提示标记）
      // 恢复“铺满画面”与“期望刷新率”偏好（由设置控制器统一写入 UI 镜像）
      if (this.settingsController) {
        await this.settingsController.restorePreferences();
      }
      // 首次启动提示一次：设置面板在长按 GP 按钮里（发现性）
      const hintSeen = await this.shellPrefs.loadHintSeen();
      if (!hintSeen) {
        this.showStatusMessage('提示：长按右下角 GP 按钮可打开设置', 5000);
        await this.shellPrefs.markHintSeen();
      }
    } catch (err) {
      const error = err as BusinessError;
      console.error(`初始化 Preferences 失败: code=${error.code}, message=${error.message}`);
    }

    // 启动后开始计时：无操作一段时间后把 GP 按钮贴边隐藏
    this.scheduleGpHide();

    // 期望帧率投票（页面可见期间持有；页面不可见时在 onPageHide 里停掉）
    this.settingsController?.startHighRefreshVote();
  }

  /**
   * 当前比例布局（M2）。
   * 由 containerW / containerH / isFillScreen 三个状态**直接推导**，不再用 4 个 @State 手工同步：
   * 任一状态变化都会让 build() 重跑，这里自然重算 —— 少了"忘了在某个入口补算一次"的隐患。
   * 纯计算仍在 common/AspectRatio.ets 的 computeAspectLayout。
   */
  private webLayout(): WebLayout {
    // 尚未测量到容器尺寸，或处于铺满模式：交给 100% 尺寸
    if (this.containerW <= 0 || this.containerH <= 0 || this.isFillScreen) {
      return { width: '100%', height: '100%', x: 0, y: 0 };
    }
    const layout = computeAspectLayout(this.containerW, this.containerH);
    return { width: layout.width, height: layout.height, x: layout.x, y: layout.y };
  }

  /** 面板用：期望刷新率的可读文案 */
  private expectedRefreshLabel(): string {
    return formatExpectedRefresh(this.expectedRefresh);
  }

  /** 面板用：期望刷新率投票的结构化展示（纯计算见 services/RefreshVotePresentation.ets） */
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


  /** 弹出网页对话框；状态、超时与 JsResult 生命周期见 services/JsDialogController.ets */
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

  /** 注册 GP-Next 原生桥：注入脚本通过 window.__gpNextNative.invoke 调用它 */
  private registerGpNextBridge(): void {
    if (!this.gpNextBridge) {
      console.error('GP-Next 原生桥未初始化，跳过注册');
      return;
    }
    try {
      this.webController.registerJavaScriptProxy(this.gpNextBridge, '__gpNextNative', ['invoke']);
      console.info('GP-Next 原生桥已注册: __gpNextNative.invoke');
    } catch (err) {
      console.error('注册 GP-Next 原生桥失败', err);
    }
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
      await this.webController.runJavaScript(`(function(){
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

  // 在 onControllerAttached 中注册代理
  private registerNativeStorage() {
    try {
      this.webController.registerJavaScriptProxy(
        this,
        'NativeStorage',
        ['saveToNative', 'loadFromNative', 'persistedKeys']
      );
      // ⚠️ 这里**不要**再调 refresh()。
      // 官方开发指南《前端页面调用应用侧函数》写得很明确：
      //   · 在 onControllerAttached（页面加载**前**）注册 ⇒ 官方原话「在页面加载前注册，页面加载完成后生效」，无需 refresh；
      //   · 只有在 onPageEnd（页面加载**后**）注册，才需要 refresh 重新加载才生效。
      // 而本页面的两个代理都在 onControllerAttached 里注册，原来那句 refresh() 只会白白多加载一遍整页。
    } catch (err) {
      console.error('注册 NativeStorage 失败', err);
    }
  }

  /** 页面重新可见：恢复期望帧率投票 */
  onPageShow() {
    this.settingsController?.startHighRefreshVote();
  }

  /** 页面不可见（切后台 / 跳转）：停止投票，避免空刷帧与额外功耗 */
  onPageHide() {
    this.settingsController?.pause();   // 停止投票、关闭设置面板并清理轮询定时器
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

  // ==================== NativeStorage 代理方法（实现见 services/PreferenceStore.ets）====================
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
    if (this.shellSettingsOpen) {
      SettingsPanel({
        isFillScreen: this.isFillScreen,
        currentRefresh: this.currentRefresh,
        expectedRefresh: this.expectedRefresh,
        expectedLabel: this.expectedRefreshLabel(),
        refreshStateTitle: this.refreshStateTitle(),
        refreshStateDetail: this.refreshStateDetail(),
        refreshStateTone: this.refreshStateTone(),
        supportedText: this.supportedRefreshText(),
        engineFrameRate: this.engineFrameRate,
        engineFpsMeasured: this.engineFpsMeasured,
        schedulerFrameRate: this.schedulerFrameRate,
        frameSchedulerOn: this.frameSchedulerOn,
        backupHint: this.backupHint,
        backupBusy: this.backupBusy,
        onClose: () => { this.settingsController?.closeShellSettings(); },
        onToggleFill: () => { this.settingsController?.toggleFillScreen(); },
        onPickRefresh: (value: string) => { this.settingsController?.setExpectedRefresh(value); },
        onRefreshEngine: () => {
          this.settingsController?.readEngineFrameRate();
          this.settingsController?.measureEngineFps();
        },
        onForceUnlimited: () => { this.settingsController?.forceUnlimitedFrameRate(); },
        onOpenGpNext: () => { this.settingsController?.openGpNextPanel(); },
        onDisableScheduler: () => { this.settingsController?.disableExperimentalScheduler(); },
        onExportStorage: () => { this.exportStorageToFile(); },
        onImportStorage: () => { this.importStorageFromFile(); }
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
        Web({ src: "https://cocos.local/game/index.html",
        controller: this.webController,
        renderMode: RenderMode.ASYNC_RENDER // 不阻塞ArkUI主线程
      })
        .width(this.webLayout().width)
        .height(this.webLayout().height)
        .position({ x: this.webLayout().x, y: this.webLayout().y })   // 比例留边时居中，四周黑边由根 Stack 提供
        .backgroundColor(Color.Black)
        .javaScriptAccess(true)
        .domStorageAccess(true)
        .mediaPlayGestureAccess(false)
        .enableWebAVSession(false)
        // @SuppressWarnings syscap
        .overviewModeAccess(false)       // 禁用概览模式（减少手势处理开销）
        .zoomAccess(false)               // 禁用缩放（游戏不需要）
        .verticalScrollBarAccess(false)
        // 网页里 window.open / target=_blank 需要开启多窗口，且必须实现 onWindowNew（否则 render 进程阻塞）。
        // 我们不创建新窗口：外部 http(s) 链接交给系统浏览器，其余一律置 null 通知内核。
        .multiWindowAccess(true)
        .onWindowNew((event) => {
          const target: string = event.targetUrl;
          const isExternal: boolean = (target.startsWith('http://') || target.startsWith('https://'))
            && !target.startsWith('https://cocos.local/');
          if (isExternal) {
            this.openExternal(target);
          }
          event.handler.setWebController(null);
        })
        // ArkWeb 无默认弹框：alert / confirm / prompt 全部由壳层自绘并回调 JsResult。
        // 否则网页侧 confirm() 恒为 false、prompt() 恒为 null，且不回调会阻塞 render 进程。
        .onAlert((event) => {
          this.showJsDialog('alert', event.message, '', (ok: boolean) => {
            if (ok) {
              event.result.handleConfirm();
            } else {
              event.result.handleCancel();
            }
          });
          return true;
        })
        .onConfirm((event) => {
          this.showJsDialog('confirm', event.message, '', (ok: boolean) => {
            if (ok) {
              event.result.handleConfirm();
            } else {
              event.result.handleCancel();
            }
          });
          return true;
        })
        .onPrompt((event) => {
          this.showJsDialog('prompt', event.message, event.value, (ok: boolean, text: string) => {
            if (ok) {
              event.result.handlePromptConfirm(text);
            } else {
              event.result.handleCancel();
            }
          });
          return true;
        })
        // 控制台只转发 warn/error，并 return true 抑制 ArkWeb 的默认日志：官方《Web帧率问题分析》
        // 把「大量 JSB 任务阻塞应用主线程」列为丢帧典型根因，而逐条 console 回传正是这种逐帧 JSB；
        // 游戏的 info 级日志在运行期没有价值，丢弃可显著减少跨进程调用。
        .onConsole((event) => {
          const message = event.message;
          const level = message.getMessageLevel();
          if (level === MessageLevel.Warn || level === MessageLevel.Error) {
            console.info(`[web-console][${level}] ${message.getMessage()}` +
              ` (${message.getSourceId()}:${message.getLineNumber()})`);
          }
          return true;
        })
        // 在页面自身脚本之前注入：GPNEXT_SHIM（Tauri 兼容层）+ touchPatch.js（触摸/性能补丁 + localStorage 白名单桥）。
        // 注：0.14.0 负载的 index.html 自带一个残缺 polyfill（只在 __TAURI_INTERNALS__ 缺失时才装），
        // 0.15.0 负载已无该 polyfill；存档落盘这条链路完全由 touchPatch.js 的白名单负责（见 docs/MODULES.md）。
        .javaScriptOnDocumentStart([{ script: this.injectedScript, scriptRules: ['*'] }])
        .onControllerAttached(() => {
          // 这里注册即可：onControllerAttached 在页面加载前触发，注册后随本次加载生效（官方指南），
          // 因此两个注册方法内部都不需要再调 refresh()。
          this.registerNativeStorage();  // 注册 localStorage 持久化代理
          this.registerGpNextBridge();   // 注册 GP-Next 原生桥（__gpNextNative.invoke）
        })
        .onPageBegin(() => {
          this.isLoading = true;
          this.webReady = false;
        })
        .onProgressChange((event) => { this.progress = event.newProgress; })
        .onPageEnd(() => {
          this.isLoading = false;
          this.settingsController?.warnIfExperimentalSchedulerOn();   // 实验帧率调度开着时提示一次（平板会卡）
          this.webReady = true;
          // 注册下载委托
          // 下载委托：服务负责回调与落盘，这里只把委托交给控制器
          try {
            this.webController.setDownloadDelegate(this.setupDownloadDelegate());
            console.log('下载委托已注册');
          } catch (err) {
            console.error('注册下载委托失败:', err);
          }
          // Cookie 持久化（可选）
          try {
            webview.WebCookieManager.saveCookieAsync(() => console.log('Cookie 已保存'));
          } catch (err) { console.error('保存 Cookie 失败', err); }
        })
        .onInterceptRequest((event) => {
          if (!event) return null;
          // 负载请求一律交给 PayloadServer：前缀规则、路径校验、MIME 都在那里。
          // 只传 `$rawfile`（Resource）—— 内核自己读文件，内容不进 ArkTS 堆（见 docs/perf/RESOURCE_CACHE_AB.md）。
          // 必须同步：onInterceptRequest 要当场返回响应。
          // ⚠️ 必须自己接住异常：这里是 ArkWeb 的回调，抛出去会变成框架侧的异常路径。
          try {
            return PayloadServer.serve(
              event.request.getRequestUrl(),
              (path: string) => $rawfile(path));
          } catch (err) {
            const serveError = err as BusinessError;
            console.error(`负载请求处理失败，按原方式加载: code=${serveError.code}, message=${serveError.message}`);
            return null;
          }
        })
        .onLoadIntercept((event) => {
          if (!event) return false;
          const url = event.data.getRequestUrl();

          // 1. 特殊协议一律放行（data:/blob:/javascript:/about:/chrome:/arkweb:）
          if (!url.startsWith("http://") && !url.startsWith("https://")) {
            return false;
          }

          // 2. 仅拦截主框架导航，子资源请求（图片/脚本/XHR）放行
          if (!event.data.isMainFrame()) {
            return false;
          }

          // 3. 游戏内部资源放行
          if (url.startsWith("https://cocos.local/")) {
            return false;
          }

          // 4. 外部链接 → 跳转系统浏览器（viewData + browsable；openLink 依赖域名校验，仅作兜底）
          this.openExternal(url);
          return true;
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

  /** A6：导出当前全部 localStorage 到用户选择的位置（编排见 services/BackupActions.ets） */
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
  private async runJsSafely(script: string): Promise<string> {
    try {
      return await this.webController.runJavaScript(script);
    } catch (err) {
      const error = err as BusinessError;
      console.warn(`runJavaScript 失败: code=${error.code}, message=${error.message}`);
      throw new Error(`runJavaScript 失败: code=${error.code}, message=${error.message}`);
    }
  }

  private buildBackupDeps(): StorageBackupDeps {
    const context = this.getUIContext()?.getHostContext() as common.UIAbilityContext;
    return {
      runJs: (script: string): Promise<string> => this.runJsSafely(script),
      pickSavePath: (fileName: string): Promise<string | null> => this.filePickerHost.pickSaveTarget(fileName),
      pickStorageFile: (): Promise<string | null> => this.filePickerHost.pickStorageFile(),
      notify: (message: string, duration: number): void => { this.showStatusMessage(message, duration); },
      stageImport: (entriesJson: string): Promise<void> => this.preferenceStore.stagePendingImport(entriesJson),
      reload: (entriesJson: string): void => {
        // A6.2：⚠️ 必须把 @State 改成**不同的值**，否则 Web 组件不会重新取 attribute，
        // 重载后的注入脚本里就没有这份数据（导入会静默不生效）。
        this.pendingImportJson = entriesJson;
        this.injectedScript = this.injectedBaseScript
          + '\n;\nwindow.__pvzApplyImportSync(' + JSON.stringify(entriesJson) + ');';
        console.info(`[A6] 注入脚本已更新（内联 ${entriesJson.length} 字符导入数据），即将重新加载`);
        // 等一帧让组件取到新 attribute，再整页重载
        setTimeout(() => {
          try {
            this.webController.refresh();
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

  private setupDownloadDelegate(): webview.WebDownloadDelegate {
    return this.downloadSaver.install({
      updateProgress: (percent: number) => {
        // 仅当当前文案是"下载中"才刷新百分比，避免覆盖刚弹出的其它提示
        if (this.downloadStatus.startsWith('下载中')) {
          this.downloadStatus = `下载中: ${percent}%`;
        }
      },
      notify: (message: string, duration: number) => {
        this.showStatusMessage(message, duration);
      },
      pickSavePath: (fileName: string) => {
        // 用严格版：失败会抛错，DownloadSaver 就不会把"权限被拒"误报成"已取消下载"
        return this.filePickerHost.pickSaveTargetStrict(fileName);
      },
      getContext: () => {
        return this.getUIContext()?.getHostContext() as common.UIAbilityContext;
      }
    });
  }
}

/** M2：比例布局的推导结果（单位 vp / 百分比） */
interface WebLayout {
  width: Length;
  height: Length;
  x: number;
  y: number;
}
