/**
 * 壳层「操控」模式的共享常量与归一化。
 *
 * touch：在原版桌面脚本上做最小移动端改造（草坪种植改到 mouseup 等）；
 * mouse：纯原版桌面脚本，保留桌面鼠标交互语义。
 */
export const CONTROL_MODE_TOUCH: string = 'touch';
export const CONTROL_MODE_MOUSE: string = 'mouse';

/** 只接受 mouse；其余值（含损坏的持久化值）一律按 touch 处理。 */
export function normalizeControlMode(value: string): string {
  return value === CONTROL_MODE_MOUSE ? CONTROL_MODE_MOUSE : CONTROL_MODE_TOUCH;
}

/** 面板与提示统一使用的中文名称。 */
export function controlModeLabel(value: string): string {
  return normalizeControlMode(value) === CONTROL_MODE_MOUSE ? '鼠标为主' : '触摸为主';
}
