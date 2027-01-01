/**
 * 壳层「画面」显示模式的共享常量与归一化。
 *
 * raw：铺满——WebView 直接使用整个区域，游戏保持设计高度铺满；宽窗展示更多横向画面，
 *      窄于 16:10 时裁切左右两侧，永远不出现黑边、不变形；
 * fit：留边——按 3:2 ~ 19:10 比例居中显示，多余区域留黑边；
 * stretch：强制拉伸——先按 16:10 ~ 19:10 的完整画面渲染并铺满，再非等比拉伸到窗口
 *          （可能变形；手机 20:9 使用 19:10 源画面，平板 3:2 使用 16:10）。
 */
export const SCREEN_MODE_RAW: string = 'raw';
export const SCREEN_MODE_FIT: string = 'fit';
export const SCREEN_MODE_STRETCH: string = 'stretch';

/** 默认保持原有“留边”行为（旧偏好缺失时同样回落到这里）。 */
export const DEFAULT_SCREEN_MODE: string = SCREEN_MODE_FIT;

/** 非法/未知值一律回落到留边，避免持久化损坏导致画面异常。 */
export function normalizeScreenMode(value: string): string {
  if (value === SCREEN_MODE_RAW || value === SCREEN_MODE_FIT || value === SCREEN_MODE_STRETCH) {
    return value;
  }
  return DEFAULT_SCREEN_MODE;
}

/** 面板与提示统一使用的中文名称。 */
export function screenModeLabel(value: string): string {
  const mode: string = normalizeScreenMode(value);
  if (mode === SCREEN_MODE_RAW) {
    return '铺满';
  }
  if (mode === SCREEN_MODE_STRETCH) {
    return '强制拉伸';
  }
  return '留边';
}
