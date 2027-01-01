import { webview } from '@kit.ArkWeb';
import { computeAspectLayout, computeStretchLayout } from '../common/AspectRatio';
import {
  DEFAULT_SCREEN_MODE, normalizeScreenMode, SCREEN_MODE_RAW, SCREEN_MODE_STRETCH
} from '../common/ScreenMode';

/**
 * ArkUI 的 Web 适配层：只挂载 Web 组件、计算画面比例，并把 ArkWeb 事件转发给页面/WebSession。
 * 不创建、不持有 controller，也不直接读写业务服务或 @State；controller 由 WebSession 注入。
 */
@Component
export struct GameWebView {
  controller?: webview.WebviewController;
  @Prop script: string = '';
  @Prop screenMode: string = DEFAULT_SCREEN_MODE;
  @Prop containerW: number = 0;
  @Prop containerH: number = 0;

  onControllerAttachedEvent: () => void = () => { };
  onPageBeginEvent: () => void = () => { };
  onProgressEvent: (percent: number) => void = (percent: number) => { };
  onPageEndEvent: () => void = () => { };
  onWindowOpen: (url: string) => void = (url: string) => { };
  onInterceptRequestEvent: (url: string) => WebResourceResponse | null =
    (url: string): WebResourceResponse | null => { return null; };
  onLoadInterceptEvent: (url: string, isMainFrame: boolean) => boolean =
    (url: string, isMainFrame: boolean): boolean => { return false; };
  showJsDialog: (kind: string, message: string, defaultValue: string,
    reply: (ok: boolean, text: string) => void) => void =
    (kind: string, message: string, defaultValue: string, reply: (ok: boolean, text: string) => void) => { };

  private webLayout(): WebLayout {
    const mode: string = normalizeScreenMode(this.screenMode);
    if (this.containerW <= 0 || this.containerH <= 0 || mode === SCREEN_MODE_RAW) {
      return { width: '100%', height: '100%', x: 0, y: 0, scaleX: 1, scaleY: 1 };
    }
    if (mode === SCREEN_MODE_STRETCH) {
      // 源视口限制在 16:10 ~ 19:10；游戏侧适配器保证内容先把源视口铺满，再由 ArkUI 整体拉伸。
      // 手机 20:9 用 19:10（不再从 16:10 拉 38%），平板 3:2 仍用 16:10（保持原观感）。
      const stretch = computeStretchLayout(this.containerW, this.containerH);
      return {
        width: stretch.width, height: stretch.height, x: 0, y: 0,
        scaleX: stretch.scaleX, scaleY: stretch.scaleY
      };
    }
    const layout = computeAspectLayout(this.containerW, this.containerH);
    return {
      width: layout.width, height: layout.height, x: layout.x, y: layout.y, scaleX: 1, scaleY: 1
    };
  }

  build() {
    Web({
      src: 'https://cocos.local/game/index.html',
      controller: this.controller as webview.WebviewController,
      renderMode: RenderMode.ASYNC_RENDER // 不阻塞 ArkUI 主线程
    })
      .width(this.webLayout().width)
      .height(this.webLayout().height)
      // 留边时居中（四周黑边由根 Stack 提供）；强制拉伸时从左上角非等比放大铺满
      .position({ x: this.webLayout().x, y: this.webLayout().y })
      .scale({
        x: this.webLayout().scaleX,
        y: this.webLayout().scaleY,
        centerX: 0,
        centerY: 0
      })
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
      .multiWindowAccess(true)
      .onWindowNew((event) => {
        this.onWindowOpen(event.targetUrl);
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
      // 控制台只转发 warn/error，并 return true 抑制 ArkWeb 的默认日志，减少逐帧 JSB 回传。
      .onConsole((event) => {
        const message = event.message;
        const level = message.getMessageLevel();
        if (level === MessageLevel.Warn || level === MessageLevel.Error) {
          console.info(`[web-console][${level}] ${message.getMessage()}` +
            ` (${message.getSourceId()}:${message.getLineNumber()})`);
        }
        return true;
      })
      // 在页面自身脚本之前注入：GPNEXT_SHIM + storageBridge + perfHooks + touchPatch（单条脚本，顺序敏感）。
      .javaScriptOnDocumentStart([{ script: this.script, scriptRules: ['*'] }])
      .onControllerAttached(() => {
        this.onControllerAttachedEvent();
      })
      .onPageBegin(() => {
        this.onPageBeginEvent();
      })
      .onProgressChange((event) => {
        this.onProgressEvent(event.newProgress);
      })
      .onPageEnd(() => {
        this.onPageEndEvent();
      })
      .onInterceptRequest((event) => {
        if (!event) {
          return null;
        }
        return this.onInterceptRequestEvent(event.request.getRequestUrl());
      })
      .onLoadIntercept((event) => {
        if (!event) {
          return false;
        }
        return this.onLoadInterceptEvent(event.data.getRequestUrl(), event.data.isMainFrame());
      })
  }
}

interface WebLayout {
  width: Length;
  height: Length;
  x: number;
  y: number;
  scaleX: number;
  scaleY: number;
}
