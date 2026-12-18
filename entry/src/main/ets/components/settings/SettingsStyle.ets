/**
 * 壳层设置面板（GP-Next 弹窗风格 · 横屏原生版）的版式规格。
 *
 * 视觉依据：agent/ui-panel-design.md 与 ..\.clean-staging\settings-refs\ref-01..05.jpeg
 * 五张实机参考：深色半透明面板、1px 叶绿描边、暖黄绿标题、语义色分区、
 * 亮绿主操作、红色圆形关闭；纸张/宋体手册方向已废弃。
 *
 * 颜色统一放在 resources/{base,dark}/element/color.json 的 panel_* 资源中；
 * 这里只放尺寸、字号与响应断点，避免组件里散落魔法数。
 */
export const PANEL_MAX_WIDTH: number = 860;
/** 正常横屏下取可用宽度的约 66%，两侧露出游戏画面；极窄时保底 560，屏幕更小时再让位 */
export const PANEL_WIDTH_RATIO: number = 0.66;
export const PANEL_MIN_WIDTH: number = 560;
export const PANEL_MAX_HEIGHT: number = 680;
export const PANEL_RADIUS: number = 14;
export const PANEL_PAD_NORMAL: number = 24;
export const PANEL_PAD_COMPACT: number = 14;

/** 左侧分类列表 */
export const PANEL_NAV_WIDTH_NORMAL: number = 222;
export const PANEL_NAV_WIDTH_COMPACT: number = 154;
export const PANEL_NAV_GAP_NORMAL: number = 16;
export const PANEL_NAV_GAP_COMPACT: number = 10;
export const PANEL_ROW_HEIGHT_NORMAL: number = 52;
export const PANEL_ROW_HEIGHT_COMPACT: number = 40;
export const PANEL_ROW_GAP_NORMAL: number = 8;
export const PANEL_ROW_GAP_COMPACT: number = 6;

/** 关键字体阶梯（fp）：标题 25/20、分区 21/18、正文 13/12、小字 11.5、导航 15/13.5 */
export const PANEL_TITLE_FS_NORMAL: number = 25;
export const PANEL_TITLE_FS_COMPACT: number = 20;
export const PANEL_SECTION_FS_NORMAL: number = 21;
export const PANEL_SECTION_FS_COMPACT: number = 18;
export const PANEL_BODY_FS_NORMAL: number = 13;
export const PANEL_BODY_FS_COMPACT: number = 12;
export const PANEL_SMALL_FS: number = 11.5;
export const PANEL_NAV_FS_NORMAL: number = 15;
export const PANEL_NAV_FS_COMPACT: number = 13.5;

/** 底部唯一的亮绿主操作 */
export const PANEL_FOOTER_BUTTON_H: number = 42;
export const PANEL_FOOTER_BUTTON_H_COMPACT: number = 36;

/** 设置面板进出场动效：只做透明度 / 缩放 / 位移，避免触发布局重排。 */
export const SETTINGS_ANIM_ENTER_PANEL_MS: number = 190;
export const SETTINGS_ANIM_ENTER_MASK_MS: number = 150;
export const SETTINGS_ANIM_EXIT_MS: number = 160;
export const SETTINGS_ANIM_ENTER_SCALE: number = 0.94;
export const SETTINGS_ANIM_EXIT_SCALE: number = 0.97;
export const SETTINGS_ANIM_ENTER_TRANSLATE_Y: number = 10;
export const SETTINGS_ANIM_EXIT_TRANSLATE_Y: number = 6;
