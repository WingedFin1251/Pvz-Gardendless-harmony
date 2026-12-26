import { preferences } from '@kit.ArkData';
import { BusinessError, deviceInfo } from '@kit.BasicServicesKit';
import {
  CONTROL_MODE_MOUSE, CONTROL_MODE_TOUCH, normalizeControlMode
} from '../../common/ControlMode';

/**
 * 壳层**自己**的偏好读写。
 *
 * ⚠️ 与 `services/storage/PreferenceStore.ets` 分工不同，别混：
 *   · **本文件**：壳层自己的键 —— `webview_fullscreen`（铺满/留边）、`expected_refresh`（期望刷新率）、
 *     `control_mode`（触摸为主 / 鼠标为主）、`settings_hint_seen`（首次提示只弹一次）、
 *     `pc_start_fullscreen`（PC/电脑模式启动时全屏）。键名与默认值都定义在这里，页面只调用方法。
 *   · `services/storage/PreferenceStore.ets`：**网页侧**白名单键（`PvZ2_PlayerProperties` / `PvZ2_Settings`）
 *     的上报落盘与 `flush()` 去抖。
 * 两者共用同一个 Preferences store（`game_save`），但键名各自独立、互不影响。
 *
 * 这些键的写入很稀疏（用户点一下才写），因此**不做去抖**：put + flush 立即完成，语义最简单。
 */

/** "铺满画面"偏好的键名 */
export const PREF_WEB_FULLSCREEN: string = 'webview_fullscreen';
/** 期望刷新率偏好的键名（`off` / `60` / `120` / `max`） */
export const PREF_EXPECTED_REFRESH: string = 'expected_refresh';
/** 操控方式偏好的键名（`touch` / `mouse`） */
export const PREF_CONTROL_MODE: string = 'control_mode';
/** 首次启动提示（长按 GP 按钮打开设置）的键名 */
export const PREF_SETTINGS_HINT_SEEN: string = 'settings_hint_seen';
/** PC/电脑模式启动时是否进入全屏的键名 */
export const PREF_PC_START_FULLSCREEN: string = 'pc_start_fullscreen';
/** 期望刷新率的首次启动默认值（面板可改，改完即持久化） */
export const DEFAULT_EXPECTED_REFRESH: string = '120';
/** PC/电脑模式启动时默认不进入全屏（普通最大化） */
export const DEFAULT_PC_START_FULLSCREEN: boolean = false;

/**
 * 首次启动且没有存储值时：手机/平板默认触摸为主，2in1 默认鼠标为主。
 * 设备类型读不到时退回触摸为主，保持现有手机/平板行为。
 */
export function defaultControlMode(): string {
  try {
    return deviceInfo.deviceType === '2in1' ? CONTROL_MODE_MOUSE : CONTROL_MODE_TOUCH;
  } catch (err) {
    return CONTROL_MODE_TOUCH;
  }
}

export class ShellPrefs {
  private prefs: preferences.Preferences | undefined = undefined;

  /** 绑定 Preferences 实例（页面初始化完 prefs 之后调用一次） */
  attach(prefs: preferences.Preferences): void {
    this.prefs = prefs;
  }

  /** 是否已就绪（未就绪时读返回默认值、写安全空转） */
  isReady(): boolean {
    return this.prefs !== undefined;
  }

  /** 读"铺满 / 留边" */
  async loadFillScreen(): Promise<boolean> {
    const store = this.prefs;
    if (!store) {
      return false;
    }
    try {
      return await store.get(PREF_WEB_FULLSCREEN, false) as boolean;
    } catch (err) {
      const error = err as BusinessError;
      console.error(`读取铺满偏好失败: code=${error.code}, message=${error.message}`);
      return false;
    }
  }

  /** 写"铺满 / 留边" */
  async saveFillScreen(value: boolean): Promise<void> {
    await this.put(PREF_WEB_FULLSCREEN, value, '铺满偏好');
  }

  /** 读期望刷新率 */
  async loadExpectedRefresh(): Promise<string> {
    const store = this.prefs;
    if (!store) {
      return DEFAULT_EXPECTED_REFRESH;
    }
    try {
      return await store.get(PREF_EXPECTED_REFRESH, DEFAULT_EXPECTED_REFRESH) as string;
    } catch (err) {
      const error = err as BusinessError;
      console.error(`读取期望刷新率失败: code=${error.code}, message=${error.message}`);
      return DEFAULT_EXPECTED_REFRESH;
    }
  }

  /** 写期望刷新率 */
  async saveExpectedRefresh(value: string): Promise<void> {
    await this.put(PREF_EXPECTED_REFRESH, value, '期望刷新率');
  }

  /** 读操控方式；没存过时按设备类型给默认值，非法值归一化为触摸为主。 */
  async loadControlMode(): Promise<string> {
    const fallback: string = defaultControlMode();
    const store = this.prefs;
    if (!store) {
      return fallback;
    }
    try {
      const value = await store.get(PREF_CONTROL_MODE, fallback) as string;
      return normalizeControlMode(value);
    } catch (err) {
      const error = err as BusinessError;
      console.error(`读取操控方式失败: code=${error.code}, message=${error.message}`);
      return fallback;
    }
  }

  /** 写操控方式：切换时立即落盘，供下次启动与再次重载负载时固定选择。 */
  async saveControlMode(value: string): Promise<void> {
    await this.put(PREF_CONTROL_MODE, normalizeControlMode(value), '操控方式');
  }

  /** 读 PC/电脑模式启动时全屏偏好；未设置时默认关闭。 */
  async loadPcStartFullscreen(): Promise<boolean> {
    const store = this.prefs;
    if (!store) {
      return DEFAULT_PC_START_FULLSCREEN;
    }
    try {
      return await store.get(PREF_PC_START_FULLSCREEN, DEFAULT_PC_START_FULLSCREEN) as boolean;
    } catch (err) {
      const error = err as BusinessError;
      console.error(`读取 PC 启动全屏偏好失败: code=${error.code}, message=${error.message}`);
      return DEFAULT_PC_START_FULLSCREEN;
    }
  }

  /** 写 PC/电脑模式启动时全屏偏好。 */
  async savePcStartFullscreen(value: boolean): Promise<void> {
    await this.put(PREF_PC_START_FULLSCREEN, value, 'PC 启动全屏');
  }

  /** 读"首次提示是否已弹过" */
  async loadHintSeen(): Promise<boolean> {
    const store = this.prefs;
    if (!store) {
      return true;   // 未就绪时当作"已弹过"，避免重复打扰
    }
    try {
      return await store.get(PREF_SETTINGS_HINT_SEEN, false) as boolean;
    } catch (err) {
      const error = err as BusinessError;
      console.error(`读取提示标记失败: code=${error.code}, message=${error.message}`);
      return true;   // 读不到也当作"已弹过"，避免每次启动都弹
    }
  }

  /** 记下"首次提示已弹过" */
  async markHintSeen(): Promise<void> {
    await this.put(PREF_SETTINGS_HINT_SEEN, true, '提示已读标记');
  }

  /** put + flush（这三个键写入稀疏，不做去抖） */
  private async put(key: string, value: preferences.ValueType, label: string): Promise<void> {
    const store = this.prefs;
    if (!store) {
      return;
    }
    try {
      await store.put(key, value);
      await store.flush();
    } catch (err) {
      const error = err as BusinessError;
      console.error(`保存${label}失败: code=${error.code}, message=${error.message}`);
    }
  }
}
