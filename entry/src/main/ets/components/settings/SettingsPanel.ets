import {
  PANEL_MAX_WIDTH, PANEL_WIDTH_RATIO, PANEL_MIN_WIDTH, PANEL_MAX_HEIGHT, PANEL_RADIUS,
  PANEL_PAD_NORMAL, PANEL_PAD_COMPACT,
  PANEL_NAV_WIDTH_NORMAL, PANEL_NAV_WIDTH_COMPACT,
  PANEL_NAV_GAP_NORMAL, PANEL_NAV_GAP_COMPACT,
  PANEL_ROW_HEIGHT_NORMAL, PANEL_ROW_HEIGHT_COMPACT,
  PANEL_ROW_GAP_NORMAL, PANEL_ROW_GAP_COMPACT,
  PANEL_TITLE_FS_NORMAL, PANEL_TITLE_FS_COMPACT,
  PANEL_SECTION_FS_NORMAL, PANEL_SECTION_FS_COMPACT,
  PANEL_NAV_FS_NORMAL, PANEL_NAV_FS_COMPACT,
  PANEL_FOOTER_BUTTON_H, PANEL_FOOTER_BUTTON_H_COMPACT, PANEL_SMALL_FS,
  SETTINGS_ANIM_ENTER_PANEL_MS, SETTINGS_ANIM_ENTER_MASK_MS, SETTINGS_ANIM_EXIT_MS,
  SETTINGS_ANIM_ENTER_SCALE, SETTINGS_ANIM_EXIT_SCALE,
  SETTINGS_ANIM_ENTER_TRANSLATE_Y, SETTINGS_ANIM_EXIT_TRANSLATE_Y
} from './SettingsStyle';
import { parseVp } from '../../common/AspectRatio';
import { controlModeLabel } from '../../common/ControlMode';
import { DEFAULT_SCREEN_MODE, screenModeLabel } from '../../common/ScreenMode';
import { SettingsControlSection } from './SettingsControlSection';
import { SettingsScreenSection } from './SettingsScreenSection';
import { SettingsRefreshSection } from './SettingsRefreshSection';
import { SettingsEngineSection } from './SettingsEngineSection';
import { SettingsBackupSection } from './SettingsBackupSection';
import { SettingsDirectorySection } from './SettingsDirectorySection';
import { SettingsStorageSection } from './SettingsStorageSection';
import { SettingsAboutSection } from './SettingsAboutSection';
import { AppDirectoryEntry, AppFilePreview } from '../../services/files/AppDirectoryService';
import { AppStorageItem, formatStorageBytes } from '../../services/files/AppStorageService';

/**
 * 壳层设置面板（长按 GP 按钮打开）—— GP-Next 弹窗风格 · 横屏原生版。
 *
 * 视觉依据：GP-Next 弹窗风格参考截图与本地界面设计原则（本地资料不随仓库分发）。
 *   - 居中深色半透明面板 + 1px 叶绿描边，圆角 14vp；外面只留很轻的遮罩，让游戏画面可见。
 *   - 左上蓝色图标徽章 + 暖黄绿无衬线粗体标题；右上红色圆形关闭。
 *   - 左侧分类列表（暗绿底 + 亮绿描边表示选中），右侧详情卡单独滚动。
 *   - 颜色全部有语义：绿=就绪/主操作/选中，蓝=信息/链接，橙=提醒，红=关闭/危险，白灰=正文/次要。
 *   - 底部只有一个亮绿主 CTA「完成并返回」；其余按钮为描边次按钮或蓝色轻量操作。
 * 设计约定：**本组件只负责画和转发点击**，不持有任何业务状态、不做读写。
 * 所有显示值由父组件通过 @Prop 传入；所有动作通过回调交回父组件执行。
 * 八个分区已分别拆到 SettingsScreen/Control/Refresh/Engine/Backup/Directory/Storage/AboutSection，本组件只保留框架、导航与分区切换。
 */
@Component
export struct SettingsPanel {
  // —— 显示值（父组件传入） ——
  @Prop screenMode: string = DEFAULT_SCREEN_MODE;
  @Prop pcStartFullscreen: boolean = false;
  @Prop showPcFullscreenOption: boolean = false;
  @Prop renderResolution: string = '100';
  @Prop controlMode: string = 'touch';
  @Prop currentRefresh: number = 0;
  @Prop expectedRefresh: string = '120';
  @Prop expectedLabel: string = '120 Hz';
  @Prop refreshStateTitle: string = '系统未接受';
  @Prop refreshStateDetail: string = '';
  @Prop refreshStateTone: string = 'bad'; // good | partial | bad | neutral
  @Prop supportedText: string = '';       // 例：30 / 60 / 90 / 120 / 144 Hz（父组件拼好）
  @Prop engineFrameRate: string = '—';    // 引擎实际帧率上限（cc.game.frameRate）
  @Prop inGameFrameRate: string = '—';    // 游戏内「最大帧率」设置
  @Prop engineFpsMeasured: string = '—';  // 实测（引擎循环帧数）
  @Prop schedulerFrameRate: string = '已关闭';
  @Prop frameSchedulerOn: boolean = false;
  @Prop backupHint: string = '';
  @Prop backupBusy: boolean = false;
  @Prop directoryPath: string = '';
  @Prop directoryEntries: AppDirectoryEntry[] = [];
  @Prop directoryError: string = '';
  @Prop directoryCanGoUp: boolean = false;
  @Prop directoryTruncated: boolean = false;
  @Prop directoryPreview: AppFilePreview | null = null;
  @Prop storageTotalBytes: number = 0;
  @Prop storageItems: AppStorageItem[] = [];
  @Prop storageError: string = '';
  @Prop storagePendingKind: string = '';
  @Prop storageMessage: string = '';
  @Prop aboutVersionName: string = 'unknown';
  @Prop aboutVersionCode: number = 0;
  @Prop aboutBundleName: string = '';
  @Prop aboutDataRoot: string = '';

  // —— 动作（父组件实现） ——
  onClose: () => void = () => { };
  onPickScreenMode: (value: string) => void = (value: string) => { };
  onTogglePcStartFullscreen: () => void = () => { };
  onPickRenderResolution: (value: string) => void = (value: string) => { };
  onPickControlMode: (value: string) => void = (value: string) => { };
  onPickRefresh: (value: string) => void = () => { };
  onRefreshEngine: () => void = () => { };
  onForceUnlimited: () => void = () => { };
  onOpenGpNext: () => void = () => { };
  onDisableScheduler: () => void = () => { };
  onExportStorage: () => void = () => { };
  onImportStorage: () => void = () => { };
  onDirectoryOpen: (relativePath: string) => void = (relativePath: string) => { };
  onDirectoryUp: () => void = () => { };
  onDirectoryRefresh: () => void = () => { };
  onDirectoryOpenFile: (relativePath: string) => void = (relativePath: string) => { };
  onDirectoryClosePreview: () => void = () => { };
  onStorageRequestClear: (kind: string) => void = (kind: string) => { };
  onStorageConfirmClear: () => void = () => { };
  onStorageCancelClear: () => void = () => { };
  onStorageRefresh: () => void = () => { };
  /** 显示状态由挂载宿主传入；false 时播放退出动画，动画结束后回调 onExited。 */
  @Prop @Watch('onVisibleChanged') visible: boolean = true;
  onExited: () => void = () => { };

  // —— 仅本组件使用的视图状态 ——
  @State private availW: number = 1280;
  @State private availH: number = 800;
  @State private section: number = 0;
  @State private maskOpacity: number = 0;
  @State private panelOpacity: number = 0;
  @State private panelScale: number = SETTINGS_ANIM_ENTER_SCALE;
  @State private panelTranslateY: number = SETTINGS_ANIM_ENTER_TRANSLATE_Y;
  /** 退出期间用透明拦截层挡住面板按钮/遮罩点击，避免穿透到 WebView。 */
  @State private closing: boolean = true;
  private exitTimer?: number;
  private detailScroller: Scroller = new Scroller();
  private navScroller: Scroller = new Scroller();

  aboutToDisappear(): void {
    this.clearAnimationTimers();
  }

  private clearAnimationTimers(): void {
    if (this.exitTimer !== undefined) {
      clearTimeout(this.exitTimer);
      this.exitTimer = undefined;
    }
  }

  private onVisibleChanged(propName: string, newValue: boolean): void {
    if (newValue) {
      this.playEnter();
    } else {
      this.playExit();
    }
  }

  private playEnter(): void {
    if (!this.visible) {
      return;
    }
    this.clearAnimationTimers();
    this.closing = false;
    this.getUIContext().animateTo({
      duration: SETTINGS_ANIM_ENTER_PANEL_MS,
      curve: Curve.EaseOut
    }, () => {
      this.panelOpacity = 1;
      this.panelScale = 1;
      this.panelTranslateY = 0;
    });
    this.getUIContext().animateTo({
      duration: SETTINGS_ANIM_ENTER_MASK_MS,
      curve: Curve.EaseOut
    }, () => {
      this.maskOpacity = 1;
    });
  }

  private playExit(): void {
    this.clearAnimationTimers();
    this.closing = true;
    this.getUIContext().animateTo({
      duration: SETTINGS_ANIM_EXIT_MS,
      curve: Curve.EaseIn
    }, () => {
      this.maskOpacity = 0;
      this.panelOpacity = 0;
      this.panelScale = SETTINGS_ANIM_EXIT_SCALE;
      this.panelTranslateY = SETTINGS_ANIM_EXIT_TRANSLATE_Y;
    });
    // 动画结束后才让宿主卸载；若中途重新打开会在 playEnter 里清掉该定时器。
    this.exitTimer = setTimeout(() => {
      this.exitTimer = undefined;
      if (!this.visible) {
        this.onExited();
      }
    }, SETTINGS_ANIM_EXIT_MS + 20);
  }

  // ==================== 尺寸与响应 ====================

  private isCompact(): boolean {
    return this.availW > 0 && this.availH > 0 && (this.availW < 760 || this.availH < 620);
  }

  private panelWidth(): number {
    if (this.availW <= 0) {
      return PANEL_MAX_WIDTH;
    }
    const ratioWidth: number = this.availW * PANEL_WIDTH_RATIO;
    const maxByScreen: number = this.availW - (this.availW < 760 ? 24 : 32);
    return Math.min(PANEL_MAX_WIDTH, maxByScreen, Math.max(PANEL_MIN_WIDTH, ratioWidth));
  }

  private panelHeight(): number {
    if (this.availH <= 0) {
      return PANEL_MAX_HEIGHT;
    }
    const margin: number = this.availH < 520 ? 18 : 44;
    return Math.min(PANEL_MAX_HEIGHT, Math.max(280, this.availH - margin));
  }

  private pad(): number {
    return this.isCompact() ? PANEL_PAD_COMPACT : PANEL_PAD_NORMAL;
  }

  private navWidth(): number {
    return this.isCompact() ? PANEL_NAV_WIDTH_COMPACT : PANEL_NAV_WIDTH_NORMAL;
  }

  private navGap(): number {
    return this.isCompact() ? PANEL_NAV_GAP_COMPACT : PANEL_NAV_GAP_NORMAL;
  }

  private navRowHeight(): number {
    return this.isCompact() ? PANEL_ROW_HEIGHT_COMPACT : PANEL_ROW_HEIGHT_NORMAL;
  }

  private navRowGap(): number {
    return this.isCompact() ? PANEL_ROW_GAP_COMPACT : PANEL_ROW_GAP_NORMAL;
  }

  private titleFontSize(): number {
    return this.isCompact() ? PANEL_TITLE_FS_COMPACT : PANEL_TITLE_FS_NORMAL;
  }

  private sectionFontSize(): number {
    return this.isCompact() ? PANEL_SECTION_FS_COMPACT : PANEL_SECTION_FS_NORMAL;
  }

  private navFontSize(): number {
    return this.isCompact() ? PANEL_NAV_FS_COMPACT : PANEL_NAV_FS_NORMAL;
  }

  private footerButtonHeight(): number {
    return this.isCompact() ? PANEL_FOOTER_BUTTON_H_COMPACT : PANEL_FOOTER_BUTTON_H;
  }

  private detailPad(): number {
    return this.isCompact() ? 12 : 18;
  }

  private detailContentWidth(): number {
    const width: number = this.panelWidth() - this.pad() * 2 - this.navWidth()
      - this.navGap() - this.detailPad() * 2;
    return Math.max(120, width);
  }

  private useWideOptions(): boolean {
    return this.detailContentWidth() >= 360;
  }

  /** 画面是三档选项，并排需要更宽；不足 520vp 时改纵向排列，避免说明文字被截断。 */
  private useWideScreenOptions(): boolean {
    return this.detailContentWidth() >= 520;
  }

  private canShowNavSummary(): boolean {
    return !this.isCompact() && this.navWidth() >= 200;
  }

  // ==================== 显示值派生（只读） ====================

  private navSummary(index: number): string {
    if (index === 0) {
      return screenModeLabel(this.screenMode);
    }
    if (index === 1) {
      return controlModeLabel(this.controlMode);
    }
    if (index === 2) {
      return this.expectedLabel;
    }
    if (index === 3) {
      return this.frameSchedulerOn ? '调度开启' : this.engineFrameRate;
    }
    if (index === 4) {
      return this.backupBusy ? '处理中' : '';
    }
    if (index === 5) {
      if (this.directoryError.length > 0) {
        return '读取失败';
      }
      return `${this.directoryEntries.length} 项`;
    }
    if (index === 6) {
      return formatStorageBytes(this.storageTotalBytes);
    }
    return this.aboutVersionName.length > 0 ? `v${this.aboutVersionName}` : '';
  }

  private sectionTitle(): string {
    if (this.section === 0) {
      return '画面';
    }
    if (this.section === 1) {
      return '操控';
    }
    if (this.section === 2) {
      return '期望刷新率';
    }
    if (this.section === 3) {
      return '引擎帧率';
    }
    if (this.section === 4) {
      return '数据备份';
    }
    if (this.section === 5) {
      return '应用目录';
    }
    if (this.section === 6) {
      return '存储管理';
    }
    return '关于';
  }

  private sectionSubtitle(): string {
    if (this.section === 0) {
      return '选择游戏画面的显示方式与渲染分辨率。';
    }
    if (this.section === 1) {
      return '选择触摸或鼠标为主的游戏交互方式；切换后立即重启当前游戏负载。';
    }
    if (this.section === 2) {
      return '向系统声明期望刷新率；是否生效以当前屏幕与系统策略为准。';
    }
    if (this.section === 3) {
      return '引擎实际帧率上限、游戏内「最大帧率」、实验调度与实测帧数。';
    }
    if (this.section === 4) {
      return '导出或导入全部存档与模组数据。';
    }
    if (this.section === 5) {
      return '浏览 gp-next 数据目录；文件可在应用内只读预览，不支持编辑。';
    }
    if (this.section === 6) {
      return '查看各部分占用的存储容量，并可清理导入缓存、导出缓存与运行日志。';
    }
    return '查看游戏项目、应用版本与包名等信息。';
  }

  // ==================== 动作转发 ====================

  private selectSection(index: number): void {
    if (this.section !== index) {
      this.section = index;
      this.detailScroller.scrollTo({ xOffset: 0, yOffset: 0 });
    }
  }

  // ==================== 页头 ====================

  @Builder
  headerBar() {
    Row() {
      Row({ space: 11 }) {
        Stack({ alignContent: Alignment.Center }) {
          Image($r('app.media.ic_tune'))
            .width(this.isCompact() ? 19 : 22)
            .height(this.isCompact() ? 19 : 22)
            .objectFit(ImageFit.Contain)
        }
        .width(this.isCompact() ? 30 : 38)
        .height(this.isCompact() ? 30 : 38)
        .backgroundColor($r('app.color.panel_info_blue_deep'))
        .borderRadius(this.isCompact() ? 6 : 8)

        Text('设置')
          .fontSize(this.titleFontSize())
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.panel_title'))
          .lineHeight(this.isCompact() ? 26 : 32)
      }
      .alignItems(VerticalAlign.Center)
      .layoutWeight(1)

      Button({ type: ButtonType.Circle, stateEffect: true }) {
        Image($r('app.media.ic_close'))
          .width(this.isCompact() ? 15 : 17)
          .height(this.isCompact() ? 15 : 17)
          .objectFit(ImageFit.Contain)
      }
      .width(this.isCompact() ? 32 : 38)
      .height(this.isCompact() ? 32 : 38)
      .padding(0)
      .backgroundColor($r('app.color.panel_danger_red'))
      .border({ width: 1, color: $r('app.color.panel_danger_border') })
      .accessibilityText('关闭设置')
      .onClick(() => { this.onClose(); })
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
    .padding({
      left: this.pad(),
      right: this.pad(),
      top: this.isCompact() ? 10 : 18,
      bottom: this.isCompact() ? 8 : 14
    })
  }

  // ==================== 左侧分类列表 ====================

  @Builder
  navRow(index: number, title: string, icon: Resource) {
    Button({ type: ButtonType.Normal, stateEffect: true }) {
      Row({ space: 9 }) {
        Image(icon)
          .width(this.isCompact() ? 16 : 18)
          .height(this.isCompact() ? 16 : 18)
          .objectFit(ImageFit.Contain)
          .opacity(this.section === index ? 1 : 0.82)

        Text(title)
          .fontSize(this.navFontSize())
          .fontWeight(this.section === index ? FontWeight.Bold : FontWeight.Medium)
          .fontColor($r('app.color.panel_text_primary'))
          .lineHeight(this.navFontSize() + 5)

        if (this.canShowNavSummary()) {
          Blank()
          Text(this.navSummary(index))
            .fontSize(11)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.section === index
              ? $r('app.color.panel_green_text')
              : $r('app.color.panel_text_muted'))
            .lineHeight(16)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .height(this.navRowHeight())
    .padding({ left: this.isCompact() ? 10 : 12, right: this.isCompact() ? 8 : 10 })
    .backgroundColor(this.section === index
      ? $r('app.color.panel_selected_bg')
      : $r('app.color.panel_row_bg'))
    .border({
      width: 1,
      color: this.section === index
        ? $r('app.color.panel_selected_border')
        : $r('app.color.panel_row_bg')
    })
    .borderRadius(8)
    .accessibilityText(title + (this.section === index ? '，当前选中' : ''))
    .onClick(() => { this.selectSection(index); })
  }

  @Builder
  navList() {
    Scroll(this.navScroller) {
      Column({ space: this.navRowGap() }) {
        this.navRow(0, '画面', $r('app.media.ic_display'))
        this.navRow(1, '操控', $r('app.media.ic_tune'))
        this.navRow(2, '期望刷新率', $r('app.media.ic_refresh'))
        this.navRow(3, '引擎帧率', $r('app.media.ic_engine'))
        this.navRow(4, '数据备份', $r('app.media.ic_backup'))
        this.navRow(5, '应用目录', $r('app.media.ic_folder'))
        this.navRow(6, '存储管理', $r('app.media.ic_storage'))
        this.navRow(7, '关于', $r('app.media.ic_about'))
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .height('100%')
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.None)
    .align(Alignment.TopStart)
  }

  // ==================== 详情卡：通用标题与按钮 ====================

  @Builder
  sectionHeader() {
    Column() {
      Text(this.sectionTitle())
        .fontSize(this.sectionFontSize())
        .fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.panel_green_text'))
        .lineHeight(this.isCompact() ? 24 : 28)

      Text(this.sectionSubtitle())
        .fontSize(PANEL_SMALL_FS)
        .fontColor($r('app.color.panel_text_secondary'))
        .lineHeight(17)
        .margin({ top: 4 })

      Divider()
        .strokeWidth(1)
        .color($r('app.color.panel_divider'))
        .margin({
          top: this.isCompact() ? 8 : 11,
          bottom: this.isCompact() ? 10 : 14
        })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }
  // ==================== 详情滚动区与底部主操作 ====================

  @Builder
  detailContent() {
    Column() {
      if (this.section === 0) {
        SettingsScreenSection({
          screenMode: this.screenMode,
          pcStartFullscreen: this.pcStartFullscreen,
          showPcFullscreenOption: this.showPcFullscreenOption,
          renderResolution: this.renderResolution,
          isCompact: this.isCompact(),
          wideLayout: this.useWideScreenOptions(),
          onPickScreenMode: (value: string) => { this.onPickScreenMode(value); },
          onTogglePcStartFullscreen: () => { this.onTogglePcStartFullscreen(); },
          onPickRenderResolution: (value: string) => { this.onPickRenderResolution(value); }
        })
      } else if (this.section === 1) {
        SettingsControlSection({
          controlMode: this.controlMode,
          isCompact: this.isCompact(),
          wideLayout: this.useWideOptions(),
          onPickControlMode: (value: string) => { this.onPickControlMode(value); }
        })
      } else if (this.section === 2) {
        SettingsRefreshSection({
          currentRefresh: this.currentRefresh,
          expectedRefresh: this.expectedRefresh,
          expectedLabel: this.expectedLabel,
          refreshStateTitle: this.refreshStateTitle,
          refreshStateDetail: this.refreshStateDetail,
          refreshStateTone: this.refreshStateTone,
          supportedText: this.supportedText,
          isCompact: this.isCompact(),
          onPickRefresh: (value: string) => { this.onPickRefresh(value); }
        })
      } else if (this.section === 3) {
        SettingsEngineSection({
          engineFrameRate: this.engineFrameRate,
          inGameFrameRate: this.inGameFrameRate,
          engineFpsMeasured: this.engineFpsMeasured,
          schedulerFrameRate: this.schedulerFrameRate,
          frameSchedulerOn: this.frameSchedulerOn,
          isCompact: this.isCompact(),
          onRefreshEngine: () => { this.onRefreshEngine(); },
          onForceUnlimited: () => { this.onForceUnlimited(); },
          onOpenGpNext: () => { this.onOpenGpNext(); },
          onDisableScheduler: () => { this.onDisableScheduler(); }
        })
      } else if (this.section === 4) {
        SettingsBackupSection({
          backupHint: this.backupHint,
          backupBusy: this.backupBusy,
          isCompact: this.isCompact(),
          onExportStorage: () => { this.onExportStorage(); },
          onImportStorage: () => { this.onImportStorage(); }
        })
      } else if (this.section === 5) {
        SettingsDirectorySection({
          relativePath: this.directoryPath,
          entries: this.directoryEntries,
          errorText: this.directoryError,
          canGoUp: this.directoryCanGoUp,
          truncated: this.directoryTruncated,
          preview: this.directoryPreview,
          isCompact: this.isCompact(),
          onOpenDirectory: (relativePath: string) => { this.onDirectoryOpen(relativePath); },
          onOpenFile: (relativePath: string) => { this.onDirectoryOpenFile(relativePath); },
          onClosePreview: () => { this.onDirectoryClosePreview(); },
          onGoUp: () => { this.onDirectoryUp(); },
          onRefresh: () => { this.onDirectoryRefresh(); }
        })
      } else if (this.section === 6) {
        SettingsStorageSection({
          totalBytes: this.storageTotalBytes,
          items: this.storageItems,
          errorText: this.storageError,
          pendingClearKind: this.storagePendingKind,
          message: this.storageMessage,
          isCompact: this.isCompact(),
          onRequestClear: (kind: string) => { this.onStorageRequestClear(kind); },
          onConfirmClear: () => { this.onStorageConfirmClear(); },
          onCancelClear: () => { this.onStorageCancelClear(); },
          onRefresh: () => { this.onStorageRefresh(); }
        })
      } else {
        SettingsAboutSection({
          versionName: this.aboutVersionName,
          versionCode: this.aboutVersionCode,
          bundleName: this.aboutBundleName,
          dataRoot: this.aboutDataRoot,
          isCompact: this.isCompact()
        })
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  detailScroll() {
    Scroll(this.detailScroller) {
      Column() {
        this.sectionHeader()
        this.detailContent()
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .padding({
        left: this.detailPad(),
        right: this.detailPad(),
        top: this.isCompact() ? 12 : 16,
        bottom: this.isCompact() ? 12 : 16
      })
    }
    .width('100%')
    .height('100%')
    .scrollBar(BarState.Auto)
    .edgeEffect(EdgeEffect.None)
    .align(Alignment.TopStart)
  }

  @Builder
  footerBar() {
    Row({ space: 12 }) {
      Row({ space: 6 }) {
        Text('✓')
          .fontSize(13)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.panel_green_text'))
          .lineHeight(18)
        Text('更改即时保存')
          .fontSize(PANEL_SMALL_FS)
          .fontColor($r('app.color.panel_text_secondary'))
          .lineHeight(17)
      }
      .layoutWeight(1)
      .alignItems(VerticalAlign.Center)

      Button({ type: ButtonType.Normal, stateEffect: true }) {
        Row({ space: 8 }) {
          Text('完成并返回')
            .fontSize(this.isCompact() ? 13.5 : 15)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.panel_on_primary'))
            .lineHeight(20)
          Text('→')
            .fontSize(this.isCompact() ? 15 : 17)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.panel_on_primary'))
            .lineHeight(20)
        }
        .alignItems(VerticalAlign.Center)
      }
      .height(this.footerButtonHeight())
      .padding({ left: this.isCompact() ? 14 : 18, right: this.isCompact() ? 14 : 18 })
      .backgroundColor($r('app.color.panel_primary'))
      .borderRadius(7)
      .accessibilityText('完成并返回游戏')
      .onClick(() => { this.onClose(); })
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
    .padding({
      left: this.pad(),
      right: this.pad(),
      top: this.isCompact() ? 8 : 12,
      bottom: this.isCompact() ? 10 : 14
    })
    .border({ width: { top: 1 }, color: $r('app.color.panel_divider') })
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      // 遮罩层单独渐隐，避免整屏缩放导致四周露出游戏画面。
      Stack()
        .width('100%')
        .height('100%')
        .backgroundColor($r('app.color.panel_mask'))
        .opacity(this.maskOpacity)
        .onClick(() => {
          if (!this.closing) {
            this.onClose();
          }
        })

      Stack() {
        Column() {
          this.headerBar()

          Divider()
            .strokeWidth(1)
            .color($r('app.color.panel_divider'))
            .width('100%')

          Row() {
            Column() {
              this.navList()
            }
            .width(this.navWidth())
            .height('100%')

            Column() {
              this.detailScroll()
            }
            .layoutWeight(1)
            .height('100%')
            .margin({ left: this.navGap() })
            .backgroundColor($r('app.color.panel_detail_bg'))
            .border({ width: 1, color: $r('app.color.panel_detail_border') })
            .borderRadius(10)
            .clip(true)
          }
          .width('100%')
          .layoutWeight(1)
          .alignItems(VerticalAlign.Top)
          .padding({
            left: this.pad(),
            right: this.pad(),
            top: this.isCompact() ? 8 : 12,
            bottom: this.isCompact() ? 6 : 10
          })

          this.footerBar()
        }
        .width('100%')
        .height('100%')
        .alignItems(HorizontalAlign.Start)
      }
      .width(this.panelWidth())
      .height(this.panelHeight())
      .backgroundColor($r('app.color.panel_surface'))
      .border({ width: 1, color: $r('app.color.panel_border_green') })
      .borderRadius(PANEL_RADIUS)
      .clip(true)
      .shadow({ radius: 46, color: $r('app.color.panel_shadow'), offsetX: 0, offsetY: 18 })
      .onClick(() => { })
      .opacity(this.panelOpacity)
      .scale({ x: this.panelScale, y: this.panelScale, centerX: '50%', centerY: '50%' })
      .translate({ x: 0, y: this.panelTranslateY })

      if (this.closing) {
        // 退出期间保持全屏拦截，既不让点击穿透到 WebView，也不响应关闭按钮。
        Stack()
          .width('100%')
          .height('100%')
          .backgroundColor(Color.Transparent)
          .onClick(() => { })
      }
    }
    .width('100%')
    .height('100%')
    .onAppear(() => {
      // 首帧已挂载后再进入；若退出途中重新打开，则由 visible 的 @Watch 触发。
      if (this.visible) {
        this.playEnter();
      }
    })
    .onAreaChange((_oldArea: Area, newArea: Area) => {
      const w: number = parseVp(newArea.width);
      const h: number = parseVp(newArea.height);
      if (w > 0 && Math.abs(w - this.availW) > 0.5) {
        this.availW = w;
      }
      if (h > 0 && Math.abs(h - this.availH) > 0.5) {
        this.availH = h;
      }
    })
  }
}
