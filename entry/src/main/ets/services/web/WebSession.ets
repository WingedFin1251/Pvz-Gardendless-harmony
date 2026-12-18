import { webview } from '@kit.ArkWeb';
import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { DownloadSaver } from '../files/DownloadSaver';
import { GpNextBridge } from '../gpnext/GpNextBridge';
import { PayloadServer } from './PayloadServer';
import { CONTROL_MODE_TOUCH, normalizeControlMode } from '../../common/ControlMode';

/**
 * 页面提供给 WebSession 的宿主能力：系统外链、下载保存、状态提示与 rawfile 读取。
 * WebSession 自身不持有 @State，也不依赖页面组件类型，只通过回调更新页面。
 */
export interface WebSessionHooks {
  openExternal: (url: string) => void;
  pickSavePathStrict: (fileName: string) => Promise<string | null>;
  getContext: () => common.UIAbilityContext | undefined;
  updateDownloadProgress: (percent: number) => void;
  notify: (message: string, duration: number) => void;
  loadRawFile: (path: string) => Resource;
}

/** window.open / target=_blank：外部 http(s) 链接交给系统浏览器，游戏内部地址与其它协议不打开。 */
export function isExternalWindowUrl(target: string): boolean {
  return (target.startsWith('http://') || target.startsWith('https://'))
    && !target.startsWith('https://cocos.local/');
}

/**
 * 导航拦截策略：特殊协议/子资源/游戏内部资源放行；
 * 仅外部 http(s) 主框架导航应拦截并转交系统浏览器。
 */
export function shouldOpenExternalForLoad(url: string, isMainFrame: boolean): boolean {
  if (!url.startsWith('http://') && !url.startsWith('https://')) {
    return false;
  }
  if (!isMainFrame) {
    return false;
  }
  if (url.startsWith('https://cocos.local/')) {
    return false;
  }
  return true;
}

/**
 * Web 侧对页能力持有者：controller、JS 执行/刷新、代理注册、下载委托、Cookie、资源拦截与导航策略。
 * GameWebView 只负责 ArkUI 挂载与事件转发；Index 仍持有脚本状态并传入页面实例作为 NativeStorage 代理宿主，
 * 保持既有 this 绑定不变。
 */
export class WebSession {
  private readonly controller: webview.WebviewController = new webview.WebviewController();
  private readonly downloadSaver: DownloadSaver = new DownloadSaver();
  private readonly hooks: WebSessionHooks;
  /** 当前负载脚本模式；必须在首次页面加载 / PayloadServer 路由前设好。 */
  private controlMode: string = CONTROL_MODE_TOUCH;

  constructor(hooks: WebSessionHooks) {
    this.hooks = hooks;
  }

  /** 交给 GameWebView 挂载；controller 的生命周期与访问统一留在本类。 */
  getController(): webview.WebviewController {
    return this.controller;
  }

  /** 更新操控模式；设置面板切换时先改这里，再 refresh() 让新负载请求走对应脚本。 */
  setControlMode(mode: string): void {
    this.controlMode = normalizeControlMode(mode);
  }

  /** 当前生效的操控模式（启动恢复 / 切换时同步给负载路由）。 */
  getControlMode(): string {
    return this.controlMode;
  }

  /** Web 调试开关（DevTools）；官方建议在 aboutToAppear 阶段调用。 */
  setDebuggingAccess(enabled: boolean): void {
    try {
      webview.WebviewController.setWebDebuggingAccess(enabled);
      console.info(`Web 调试: ${enabled ? '已开启' : '已关闭'}`);
    } catch (err) {
      const error = err as BusinessError;
      console.error(`设置 Web 调试失败: code=${error.code}, message=${error.message}`);
    }
  }

  /**
   * onControllerAttached 中调用：页面加载前注册 NativeStorage 与 GP-Next 原生桥。
   * NativeStorage 代理的宿主必须仍是页面实例（原页面实现 saveToNative/loadFromNative/persistedKeys），
   * 不可替换为 WebSession 或别的对象，否则代理调用的 this 绑定会变。
   */
  registerPageProxies(nativeStorageHost: object, gpNextBridge: GpNextBridge | undefined): void {
    this.registerNativeStorageProxy(nativeStorageHost);
    this.registerGpNextBridge(gpNextBridge);
  }

  private registerNativeStorageProxy(nativeStorageHost: object): void {
    try {
      this.controller.registerJavaScriptProxy(
        nativeStorageHost,
        'NativeStorage',
        ['saveToNative', 'loadFromNative', 'persistedKeys']
      );
      // ⚠️ 这里不要调 refresh()：onControllerAttached 在页面加载前触发，注册后随本次加载生效。
    } catch (err) {
      console.error('注册 NativeStorage 失败', err);
    }
  }

  private registerGpNextBridge(gpNextBridge: GpNextBridge | undefined): void {
    if (!gpNextBridge) {
      console.error('GP-Next 原生桥未初始化，跳过注册');
      return;
    }
    try {
      this.controller.registerJavaScriptProxy(gpNextBridge, '__gpNextNative', ['invoke']);
      console.info('GP-Next 原生桥已注册: __gpNextNative.invoke');
    } catch (err) {
      console.error('注册 GP-Next 原生桥失败', err);
    }
  }

  /**
   * 在页面上下文执行 JS。
   * runJavaScript 会抛（控制器未绑定 / 调用线程不对等），这里统一记日志后原样抛出。
   */
  async runJs(script: string): Promise<string> {
    try {
      return await this.controller.runJavaScript(script);
    } catch (err) {
      const error = err as BusinessError;
      console.warn(`runJavaScript 失败: code=${error.code}, message=${error.message}`);
      throw new Error(`runJavaScript 失败: code=${error.code}, message=${error.message}`);
    }
  }

  /** 整页重载；调用方需要自行捕获异常时可直接 try/catch 包裹本方法。 */
  refresh(): void {
    try {
      this.controller.refresh();
    } catch (err) {
      const error = err as BusinessError;
      console.error(`刷新页面失败: code=${error.code}, message=${error.message}`);
      throw new Error(`刷新页面失败: code=${error.code}, message=${error.message}`);
    }
  }

  /** onPageEnd 后的页面能力：注册下载委托并保存 Cookie。 */
  onPageEnd(): void {
    try {
      this.controller.setDownloadDelegate(this.setupDownloadDelegate());
      console.log('下载委托已注册');
    } catch (err) {
      console.error('注册下载委托失败:', err);
    }
    try {
      webview.WebCookieManager.saveCookieAsync(() => console.log('Cookie 已保存'));
    } catch (err) {
      console.error('保存 Cookie 失败', err);
    }
  }

  private setupDownloadDelegate(): webview.WebDownloadDelegate {
    return this.downloadSaver.install({
      updateProgress: (percent: number) => {
        this.hooks.updateDownloadProgress(percent);
      },
      notify: (message: string, duration: number) => {
        this.hooks.notify(message, duration);
      },
      pickSavePath: (fileName: string) => {
        // 用严格版：失败会抛错，DownloadSaver 不会把"权限被拒"误报成"已取消下载"
        return this.hooks.pickSavePathStrict(fileName);
      },
      getContext: () => {
        return this.hooks.getContext();
      }
    });
  }

  /** 负载请求交给 PayloadServer：前缀规则、路径校验、MIME 都在那里。 */
  servePayload(url: string): WebResourceResponse | null {
    try {
      return PayloadServer.serve(url, this.hooks.loadRawFile, this.controlMode);
    } catch (err) {
      const serveError = err as BusinessError;
      console.error(`负载请求处理失败，按原方式加载: code=${serveError.code}, message=${serveError.message}`);
      return null;
    }
  }

  /** window.open / target=_blank：外部 http(s) 链接交给系统浏览器，不创建新窗口。 */
  handleWindowNew(target: string): void {
    if (isExternalWindowUrl(target)) {
      this.hooks.openExternal(target);
    }
  }

  /**
   * onLoadIntercept 策略：特殊协议/子资源/游戏内部资源放行；
   * 仅外部 http(s) 主框架导航转交系统浏览器并拦截。
   */
  shouldInterceptLoad(url: string, isMainFrame: boolean): boolean {
    const shouldIntercept: boolean = shouldOpenExternalForLoad(url, isMainFrame);
    if (shouldIntercept) {
      this.hooks.openExternal(url);
    }
    return shouldIntercept;
  }
}
