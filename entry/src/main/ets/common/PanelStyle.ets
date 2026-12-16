/**
 * 壳层设置面板（纸上庭园 · 横屏版）的版式规格。
 *
 * 设计稿：design/settings-redesign/variants/almanac.html 的横屏修改版
 * （用户 2026-12-17 交付的 1180×636 纸上手册式布局）。
 *
 * 颜色统一放在 resources/{base,dark}/element/color.json 的 panel_* 资源中；
 * 这里只放尺寸、字号与响应断点，避免组件里散落魔法数。
 * 响应式只用三档宽度（常规 / 中等 / 窄）与两档高度（常规 / 紧凑 / 超矮），
 * 对应 HTML 的 max-width 1060、880、690 与 max-height 720，但以面板可用尺寸为准。
 */
export const PANEL_SERIF_FAMILY: string = 'Gardendless Serif';
export const PANEL_MAX_WIDTH: number = 1180;
export const PANEL_MAX_HEIGHT: number = 636;
export const PANEL_RADIUS: number = 2;
export const PANEL_TOP_RULE: number = 4;

/** 面板内边距（vp） */
export const PANEL_HPAD_NORMAL: number = 28;
export const PANEL_HPAD_COMPACT: number = 23;
export const PANEL_HPAD_TINY: number = 18;
export const PANEL_VPAD_TOP_NORMAL: number = 22;
export const PANEL_VPAD_TOP_COMPACT: number = 15;
export const PANEL_VPAD_BOTTOM_NORMAL: number = 24;
export const PANEL_VPAD_BOTTOM_COMPACT: number = 16;

/** 左右栏：封面宽度 / 栏间距 / 账本左留白与标签宽度 / 标签到内容的间距 */
export const PANEL_COVER_WIDTH_NORMAL: number = 230;
export const PANEL_COVER_WIDTH_MEDIUM: number = 200;
export const PANEL_COVER_WIDTH_NARROW: number = 168;
export const PANEL_SPREAD_GAP_NORMAL: number = 30;
export const PANEL_SPREAD_GAP_MEDIUM: number = 23;
export const PANEL_SPREAD_GAP_NARROW: number = 16;
export const PANEL_LEDGER_PAD_NORMAL: number = 27;
export const PANEL_LEDGER_PAD_MEDIUM: number = 22;
export const PANEL_LEDGER_PAD_NARROW: number = 16;
export const PANEL_LABEL_WIDTH_NORMAL: number = 112;
export const PANEL_LABEL_WIDTH_MEDIUM: number = 102;
export const PANEL_LABEL_WIDTH_NARROW: number = 86;
export const PANEL_ENTRY_GAP_NORMAL: number = 14;
export const PANEL_ENTRY_GAP_MEDIUM: number = 12;
export const PANEL_ENTRY_GAP_NARROW: number = 10;

/** 关键字体阶梯（vp）：封面 52/48/40，条目标题 21/19/18，正文 11–13.5 */
export const PANEL_FS_COVER_NORMAL: number = 52;
export const PANEL_FS_COVER_MEDIUM: number = 48;
export const PANEL_FS_COVER_NARROW: number = 40;
export const PANEL_FS_ENTRY_NORMAL: number = 21;
export const PANEL_FS_ENTRY_MEDIUM: number = 19;
export const PANEL_FS_ENTRY_NARROW: number = 18;
export const PANEL_FS_BODY: number = 13;
export const PANEL_FS_HINT_NORMAL: number = 11;
export const PANEL_FS_HINT_COMPACT: number = 10.4;

/** 内容列宽度低于该值时，引擎区的读数与工具改为上下排（HTML max-width:1060 的效果） */
export const PANEL_ENGINE_STACK_BELOW: number = 545;
