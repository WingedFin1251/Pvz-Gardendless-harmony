import { BusinessError, deviceInfo } from '@kit.BasicServicesKit';
import { PanelActions } from './PanelActions';
import { RefreshVote, readDisplayInfo } from '../performance/RefreshVote';
import {
  DEFAULT_EXPECTED_REFRESH, DEFAULT_RENDER_RESOLUTION, normalizeRenderResolution, ShellPrefs
} from '../storage/ShellPrefs';
import { CONTROL_MODE_TOUCH, controlModeLabel, normalizeControlMode } from '../../common/ControlMode';
import { DEFAULT_SCREEN_MODE, normalizeScreenMode, screenModeLabel } from '../../common/ScreenMode';

// 期望帧率投票开关与默认范围（原先在 Index.ets）。
// 背景：鸿蒙的控帧系统收集应用的“期望绘制帧率”参与整机刷新率决策；这属于偏好声明，不是锁帧。
// 想关闭：把 ENABLE_HIGH_REFRESH_VOTE 改成 false。
const ENABLE_HIGH_REFRESH_VOTE: boolean = true;
const HIGH_REFRESH_EXPECTED: number = 120;
const HIGH_REFRESH_MIN: number = 60;

/** 壳层设置面板所需的状态快照；由控制器推送给页面里的 @State 镜像。 */
export interface ShellSettingsState {
  shellSettingsOpen: boolean;
  screenMode: string;
  pcStartFullscreen: boolean;
  showPcFullscreenOption: boolean;
  controlMode: string;
  expectedRefresh: string;
  currentRefresh: number;
  supportedRefresh: number[];
  engineFrameRate: string;
  inGameFrameRate: string;
  engineFpsMeasured: string;
  frameSchedulerOn: boolean;
  schedulerFrameRate: string;
  renderResolution: string;
}

export interface ShellSettingsHost {
  applyState: (state: ShellSettingsState) => void;
  runJs: (script: string) => Promise<string>;
  notify: (message: string, duration: number) => void;
  applyControlMode: (mode: string) => void;
  applyPcStartFullscreen: (enabled: boolean) => void;
  refreshWeb: () => void;
  reloadWebWithRenderResolution: (value: string) => void;
}

/**
 * 壳层设置、期望刷新率与引擎帧率的状态/动作编排。
 * 不持有 ArkUI 的 @State：每次变化把完整快照交给页面 host.applyState；
 * 页面只负责把快照映射到 @State，并把用户点击回调转发到这里。
 */
export class ShellSettingsController {
  private readonly shellPrefs: ShellPrefs;
  private readonly host: ShellSettingsHost;
  private readonly refreshVote: RefreshVote = new RefreshVote();

  private shellSettingsOpen: boolean = false;
  private screenMode: string = DEFAULT_SCREEN_MODE;
  private pcStartFullscreen: boolean = false;
  private showPcFullscreenOption: boolean = false;
  private controlMode: string = CONTROL_MODE_TOUCH;
  private expectedRefresh: string = DEFAULT_EXPECTED_REFRESH;
  private currentRefresh: number = 0;
  private supportedRefresh: number[] = [];
  private engineFrameRate: string = '读取中…';
  private inGameFrameRate: string = '—';
  private engineFpsMeasured: string = '—';
  private frameSchedulerOn: boolean = false;
  private schedulerFrameRate: string = '已关闭';
  private renderResolution: string = DEFAULT_RENDER_RESOLUTION;
  private schedulerWarned: boolean = false;
  private refreshPollTimer?: number;

  constructor(shellPrefs: ShellPrefs, host: ShellSettingsHost) {
    this.shellPrefs = shellPrefs;
    this.host = host;
    try {
      this.showPcFullscreenOption = deviceInfo.deviceType === '2in1' || deviceInfo.deviceType === 'tablet';
    } catch (err) {
      this.showPcFullscreenOption = false;
    }
  }

  private snapshot(): ShellSettingsState {
    return {
      shellSettingsOpen: this.shellSettingsOpen,
      screenMode: this.screenMode,
      pcStartFullscreen: this.pcStartFullscreen,
      showPcFullscreenOption: this.showPcFullscreenOption,
      controlMode: this.controlMode,
      expectedRefresh: this.expectedRefresh,
      currentRefresh: this.currentRefresh,
      supportedRefresh: this.supportedRefresh.slice(),
    engineFrameRate: this.engineFrameRate,
    inGameFrameRate: this.inGameFrameRate,
      engineFpsMeasured: this.engineFpsMeasured,
      frameSchedulerOn: this.frameSchedulerOn,
      schedulerFrameRate: this.schedulerFrameRate,
      renderResolution: this.renderResolution
    };
  }

  private emit(): void {
    this.host.applyState(this.snapshot());
  }

  private sameNumbers(a: number[], b: number[]): boolean {
    if (a.length !== b.length) {
      return false;
    }
    for (let i = 0; i < a.length; i++) {
      if (a[i] !== b[i]) {
        return false;
      }
    }
    return true;
  }

  /** 启动恢复：壳层自己的“画面模式 / 期望刷新率”偏好（Preferences 由页面 attach 后调用）。 */
  async restorePreferences(): Promise<void> {
    const screenMode: string = await this.shellPrefs.loadScreenMode();
    const pcFullscreen: boolean = await this.shellPrefs.loadPcStartFullscreen();
    const expected: string = await this.shellPrefs.loadExpectedRefresh();
    const mode: string = await this.shellPrefs.loadControlMode();
    const renderResolution: string = await this.shellPrefs.loadRenderResolution();
    this.screenMode = normalizeScreenMode(screenMode);
    this.pcStartFullscreen = pcFullscreen;
    this.expectedRefresh = expected;
    this.controlMode = normalizeControlMode(mode);
    this.renderResolution = renderResolution;
    this.host.applyControlMode(this.controlMode);
    console.info(`[shell] 操控方式: ${controlModeLabel(this.controlMode)}`);
    this.emit();
  }

  /** 当前生效的操控方式；启动闸门打开前由 StartupCoordinator 同步给负载路由。 */
  getControlMode(): string {
    return this.controlMode;
  }

  /** 当前渲染分辨率百分比；启动时在拼注入脚本之前读取。 */
  getRenderResolution(): string {
    return this.renderResolution;
  }

  /** 读取当前/可用屏幕刷新率（只读，仅用于面板显示）。 */
  private refreshDisplayInfo(): void {
    try {
      const info = readDisplayInfo();
      let changed = false;
      if (this.currentRefresh !== info.refreshRate) {
        this.currentRefresh = info.refreshRate;
        changed = true;
      }
      if (!this.sameNumbers(info.supported, this.supportedRefresh)) {
        this.supportedRefresh = info.supported.slice();
        changed = true;
      }
      if (changed) {
        this.emit();
      }
    } catch (err) {
      const error = err as BusinessError;
      console.error(`读取屏幕刷新率失败: code=${error.code}, message=${error.message}`);
    }
  }

  /**
   * 向系统“投票”期望帧率（可变帧率机制）。
   * 只在页面可见期间持有；回调里不做任何工作 —— 唯一作用是让控帧系统知道页面期望高刷新率。
   */
  startHighRefreshVote(): void {
    this.stopHighRefreshVote();
    if (!ENABLE_HIGH_REFRESH_VOTE || this.expectedRefresh === 'off') {
      return;
    }
    let expected = HIGH_REFRESH_EXPECTED;
    if (this.expectedRefresh === 'max') {
      if (this.supportedRefresh.length === 0) {
        this.refreshDisplayInfo();
      }
      let top = 0;
      for (let i = 0; i < this.supportedRefresh.length; i++) {
        if (this.supportedRefresh[i] > top) {
          top = this.supportedRefresh[i];
        }
      }
      if (top > 0) {
        expected = top;
      }
    } else {
      expected = Number(this.expectedRefresh);
      if (!Number.isFinite(expected) || expected <= 0) {
        expected = HIGH_REFRESH_EXPECTED;
      }
    }
    // 声明范围保持 [60, expected]：单值写法在手机上一样无效，平板有效性是在宽松范围下验证过的。
    this.refreshVote.start(expected, HIGH_REFRESH_MIN);
  }

  /** 停止投票并释放实例（页面不可见 / 退出时调用）。 */
  stopHighRefreshVote(): void {
    this.refreshVote.stop();
  }

  /** 长按 GP 按钮：打开壳层设置面板（画面模式 + 期望刷新率）。 */
  openShellSettings(): void {
    console.info('[shell] 打开壳层设置面板');
    this.refreshDisplayInfo();
    this.readEngineFrameRate();   // 只读展示：引擎实际上限 + GP-Next/游戏内两个来源
    this.measureEngineFps();      // 实测一次（约 1 秒后出结果）
    this.shellSettingsOpen = true;
    this.emit();
    if (this.refreshPollTimer === undefined) {
      this.refreshPollTimer = setInterval(() => {
        this.refreshDisplayInfo();
      }, 1000);
    }
  }

  /** 关闭设置面板并停掉刷新率轮询。 */
  closeShellSettings(): void {
    console.info('[shell] 关闭壳层设置面板');
    this.shellSettingsOpen = false;
    this.emit();
    if (this.refreshPollTimer !== undefined) {
      clearInterval(this.refreshPollTimer);
      this.refreshPollTimer = undefined;
    }
  }

  /** 面板里切换期望刷新率：立即生效 + 持久化。 */
  setExpectedRefresh(value: string): void {
    this.expectedRefresh = value;
    this.startHighRefreshVote();
    this.emit();
    const label = value === 'off' ? '关闭' : (value === 'max' ? '最高' : value + 'Hz');
    this.host.notify(`期望刷新率：${label}`, 2000);
    this.persistExpectedRefresh();
  }

  private async persistExpectedRefresh(): Promise<void> {
    await this.shellPrefs.saveExpectedRefresh(this.expectedRefresh);
  }

  /**
   * 切换操控方式：立即持久化、切换脚本变体、关闭设置面板并重启当前游戏负载。
   * 选择当前已生效的模式不做任何操作，避免无谓重载。
   */
  async setControlMode(value: string): Promise<void> {
    const mode: string = normalizeControlMode(value);
    if (mode === this.controlMode) {
      return;
    }
    this.controlMode = mode;
    console.info(`[shell] 切换操控方式: ${controlModeLabel(mode)}，即将重启负载`);
    this.host.applyControlMode(mode);
    // 先落盘再重载，避免重载过程中立即杀进程丢掉新选择。
    await this.persistControlMode(mode);
    this.closeShellSettings();
    this.host.notify(`操控方式：${controlModeLabel(mode)}，正在重启游戏负载…`, 3500);
    this.host.refreshWeb();
  }

  private async persistControlMode(value: string): Promise<void> {
    await this.shellPrefs.saveControlMode(value);
  }

  /** 读取引擎实际帧率上限、游戏内「最大帧率」与「实验帧率调度」状态（打开面板时、点「↻」时调用）。 */
  async readEngineFrameRate(): Promise<void> {
    try {
    const readout = await PanelActions.readEngineReadout(
      (script: string) => this.host.runJs(script));
    this.engineFrameRate = readout.actualFrameRateLabel;
    this.inGameFrameRate = readout.inGameFrameRateLabel;
      this.frameSchedulerOn = readout.schedulerOn;
      this.schedulerFrameRate = readout.schedulerFrameRateLabel;
      this.emit();
    } catch (err) {
      const error = err as BusinessError;
      console.error(`读取引擎帧率失败: code=${error.code}, message=${error.message}`);
      this.engineFrameRate = '未知';
      this.inGameFrameRate = '未知';
      this.emit();
    }
  }

  /**
   * 关闭 GP-Next 的「实验帧率调度」：写回设置并重新加载页面（会让游戏重新进入）。
   * 该调度器是纯 JS 节拍器（MessageChannel + setTimeout），在平板上会造成明显卡顿。
   */
  async disableExperimentalScheduler(): Promise<void> {
    try {
      const ok = await PanelActions.disableScheduler(
        (script: string) => this.host.runJs(script));
      if (ok) {
        this.frameSchedulerOn = false;
        this.emit();
        this.host.notify('已关闭「实验帧率调度」，正在重新加载页面…', 4000);
        setTimeout(() => { this.host.refreshWeb(); }, 600);
      } else {
        this.host.notify('关闭失败，请到 GP-Next 面板 → 实验性 里手动关闭', 4000);
      }
    } catch (err) {
      const error = err as BusinessError;
      console.error(`关闭实验帧率调度失败: code=${error.code}, message=${error.message}`);
      this.host.notify('关闭失败，请到 GP-Next 面板 → 实验性 里手动关闭', 4000);
    }
  }

  /** 页面加载完成后检查一次：开着实验帧率调度就提示一次。 */
  async warnIfExperimentalSchedulerOn(): Promise<void> {
    try {
      const on = await PanelActions.isSchedulerOn(
        (script: string) => this.host.runJs(script));
      this.frameSchedulerOn = on;
      this.emit();
      if (on && !this.schedulerWarned) {
        this.schedulerWarned = true;
        this.host.notify('提示：GP-Next「实验帧率调度」已开启，平板上可能明显卡顿；长按 GP 按钮可在设置里一键关闭', 6000);
      }
    } catch (err) {
      // 读不到就静默：这只是提示，不影响功能
    }
  }

  /**
   * 把引擎帧率上限设为「不限」：直接调用 GP-Next 暴露的 mod API（window.gpNext.setFrameRate）。
   * 这是安全的老路径（不涉及「实验帧率调度」那个纯 JS 节拍器），用于游戏内「无限制」不生效时兜底。
   */
  async forceUnlimitedFrameRate(): Promise<void> {
    try {
      const ok = await PanelActions.forceUnlimited(
        (script: string) => this.host.runJs(script));
      if (ok) {
      this.host.notify('已把引擎上限、GP-Next 与游戏内「最大帧率」都设为「不限」', 4500);
      } else {
        this.host.notify('此负载未暴露 setFrameRate，请用游戏内扳手页面设置', 4000);
      }
      this.readEngineFrameRate();
      this.measureEngineFps();
    } catch (err) {
      const error = err as BusinessError;
      console.error(`设置不限帧率失败: code=${error.code}, message=${error.message}`);
      this.host.notify('设置失败', 3000);
    }
  }

  /** 实测引擎帧率：间隔约 1 秒采样两次 cc.director.getTotalFrames()（设置 ≠ 实际时能看出来）。 */
  async measureEngineFps(): Promise<void> {
    try {
      this.engineFpsMeasured = await PanelActions.measureFps(
        (script: string) => this.host.runJs(script));
      this.emit();
    } catch (err) {
      this.engineFpsMeasured = '不可用';
      this.emit();
    }
  }

  /** 打开 GP-Next 面板（与 GP 按钮单击走同一条路径：window.gpNext.toggle → F9 兜底）。 */
  async openGpNextPanel(): Promise<void> {
    try {
      await PanelActions.openGpNextPanel(
        (script: string) => this.host.runJs(script));
    } catch (err) {
      const error = err as BusinessError;
      console.error(`打开 GP-Next 面板失败: code=${error.code}, message=${error.message}`);
    }
  }

  /** 切换 不处理 / 留边 / 强制拉伸，并持久化（面板里触发）。 */
  async setScreenMode(value: string): Promise<void> {
    const next: string = normalizeScreenMode(value);
    if (next === this.screenMode) {
      return;
    }
    this.screenMode = next;
    this.emit();
    this.host.notify('画面：' + screenModeLabel(next), 2000);
    await this.shellPrefs.saveScreenMode(next);
  }

  /** 切换 PC/电脑模式启动时全屏，并持久化；PC 形态下立即应用。 */
  async togglePcStartFullscreen(): Promise<void> {
    this.pcStartFullscreen = !this.pcStartFullscreen;
    this.emit();
    this.host.notify(this.pcStartFullscreen ? '启动时全屏：开启' : '启动时全屏：关闭', 2000);
    await this.shellPrefs.savePcStartFullscreen(this.pcStartFullscreen);
    this.host.applyPcStartFullscreen(this.pcStartFullscreen);
  }

  /**
   * 切换渲染分辨率：持久化后重建注入脚本并重载页面，
   * 让 Cocos 在创建 WebGL 上下文之前读取新的像素比。
   */
  async setRenderResolution(value: string): Promise<void> {
    const next: string = normalizeRenderResolution(value);
    if (next === this.renderResolution) {
      return;
    }
    this.renderResolution = next;
    this.emit();
    await this.shellPrefs.saveRenderResolution(next);
    console.info(`[shell] 切换渲染分辨率: ${next}%，即将重启负载`);
    this.closeShellSettings();
    this.host.notify(`渲染分辨率：${next}%，正在重启游戏负载…`, 3500);
    this.host.reloadWebWithRenderResolution(next);
  }

  /** 页面不可见：停止投票并关闭设置面板（清理轮询定时器）。 */
  pause(): void {
    this.stopHighRefreshVote();
    this.closeShellSettings();
  }

  /** 页面销毁：释放本控制器持有的计时器和投票实例。 */
  dispose(): void {
    this.pause();
  }
}
