/** ArkWeb 无默认网页弹框，这里统一管理 alert / confirm / prompt 的状态、超时与 JsResult 回调。 */
export interface JsDialogViewState {
  visible: boolean;
  kind: string;
  message: string;
  defaultValue: string;
}

/** 网页弹框无人应答时的兜底超时（ms）：到点自动按“取消”回调 JsResult，避免 render 进程一直卡住。 */
const JS_DIALOG_TIMEOUT: number = 120000;

export class JsDialogController {
  private visible: boolean = false;
  private kind: string = 'alert';
  private message: string = '';
  private defaultValue: string = '';
  private reply: ((ok: boolean, text: string) => void) | null = null;
  private timer?: number;
  private readonly applyState: (state: JsDialogViewState) => void;

  constructor(applyState: (state: JsDialogViewState) => void) {
    this.applyState = applyState;
  }

  private snapshot(): JsDialogViewState {
    return {
      visible: this.visible,
      kind: this.kind,
      message: this.message,
      defaultValue: this.defaultValue
    };
  }

  /** 弹出网页对话框；同一时刻只允许一个，旧请求会先按取消结束。 */
  show(kind: string, message: string, defaultValue: string,
    reply: (ok: boolean, text: string) => void): void {
    if (this.reply !== null) {
      this.finish(false, '');
    }
    this.kind = kind;
    this.message = message;
    this.defaultValue = defaultValue;
    this.reply = reply;
    this.visible = true;
    this.applyState(this.snapshot());
    if (this.timer !== undefined) {
      clearTimeout(this.timer);
    }
    this.timer = setTimeout(() => {
      this.timer = undefined;
      if (this.visible) {
        console.error(`网页弹框超时未响应，自动取消: ${this.message}`);
        this.finish(false, '');
      }
    }, JS_DIALOG_TIMEOUT);
  }

  /** 结束对话框并把结果交给 Web 内核：必须回调，否则网页侧 prompt()/confirm() 不返回。 */
  finish(ok: boolean, text: string): void {
    if (this.timer !== undefined) {
      clearTimeout(this.timer);
      this.timer = undefined;
    }
    const reply = this.reply;
    this.reply = null;
    this.visible = false;
    this.applyState(this.snapshot());
    if (reply !== null) {
      try {
        reply(ok, text);
      } catch (err) {
        // JsResult 回调本身失败不应再抛出去，否则界面会卡在这个状态。
        console.error('回调网页弹框结果失败:', err);
      }
    }
  }
}
