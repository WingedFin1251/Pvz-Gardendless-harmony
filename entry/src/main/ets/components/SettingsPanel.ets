import {
  PANEL_MAX_WIDTH, PANEL_WIDTH_RATIO, PANEL_MIN_WIDTH, PANEL_MAX_HEIGHT, PANEL_RADIUS,
  PANEL_PAD_NORMAL, PANEL_PAD_COMPACT,
  PANEL_NAV_WIDTH_NORMAL, PANEL_NAV_WIDTH_COMPACT,
  PANEL_NAV_GAP_NORMAL, PANEL_NAV_GAP_COMPACT,
  PANEL_ROW_HEIGHT_NORMAL, PANEL_ROW_HEIGHT_COMPACT,
  PANEL_ROW_GAP_NORMAL, PANEL_ROW_GAP_COMPACT,
  PANEL_TITLE_FS_NORMAL, PANEL_TITLE_FS_COMPACT,
  PANEL_SECTION_FS_NORMAL, PANEL_SECTION_FS_COMPACT,
  PANEL_BODY_FS_NORMAL, PANEL_BODY_FS_COMPACT, PANEL_SMALL_FS,
  PANEL_NAV_FS_NORMAL, PANEL_NAV_FS_COMPACT,
  PANEL_FOOTER_BUTTON_H, PANEL_FOOTER_BUTTON_H_COMPACT
} from '../common/PanelStyle';
import { parseVp } from '../common/AspectRatio';

/**
 * 壳层设置面板（长按 GP 按钮打开）—— GP-Next 弹窗风格 · 横屏原生版。
 *
 * 视觉依据：agent/ui-panel-design.md 与 ..\.clean-staging\settings-refs\ref-01..05.jpeg。
 *   - 居中深色半透明面板 + 1px 叶绿描边，圆角 14vp；外面只留很轻的遮罩，让游戏画面可见。
 *   - 左上蓝色图标徽章 + 暖黄绿无衬线粗体标题；右上红色圆形关闭。
 *   - 左侧分类列表（暗绿底 + 亮绿描边表示选中），右侧详情卡单独滚动。
 *   - 颜色全部有语义：绿=就绪/主操作/选中，蓝=信息/链接，橙=提醒，红=关闭/危险，白灰=正文/次要。
 *   - 底部只有一个亮绿主 CTA「完成并返回」；其余按钮为描边次按钮或蓝色轻量操作。
 * 设计约定：**本组件只负责画和转发点击**，不持有任何业务状态、不做读写。
 * 所有显示值由父组件通过 @Prop 传入；所有动作通过回调交回父组件执行。
 */
@Component
export struct SettingsPanel {
  // —— 显示值（父组件传入） ——
  @Prop isFillScreen: boolean = true;
  @Prop currentRefresh: number = 0;
  @Prop expectedRefresh: string = '120';
  @Prop expectedLabel: string = '120 Hz';
  @Prop refreshStateTitle: string = '系统未接受';
  @Prop refreshStateDetail: string = '';
  @Prop refreshStateTone: string = 'bad'; // good | partial | bad | neutral
  @Prop supportedText: string = '';       // 例：30 / 60 / 90 / 120 / 144 Hz（父组件拼好）
  @Prop engineFrameRate: string = '—';    // 帧率上限
  @Prop engineFpsMeasured: string = '—';  // 实测（引擎循环帧数）
  @Prop schedulerFrameRate: string = '已关闭';
  @Prop frameSchedulerOn: boolean = false;
  @Prop backupHint: string = '';
  @Prop backupBusy: boolean = false;

  // —— 动作（父组件实现） ——
  onClose: () => void = () => { };
  onToggleFill: () => void = () => { };
  onPickRefresh: (value: string) => void = () => { };
  onRefreshEngine: () => void = () => { };
  onForceUnlimited: () => void = () => { };
  onOpenGpNext: () => void = () => { };
  onDisableScheduler: () => void = () => { };
  onExportStorage: () => void = () => { };
  onImportStorage: () => void = () => { };

  // —— 仅本组件使用的视图状态 ——
  @State private availW: number = 1280;
  @State private availH: number = 800;
  @State private section: number = 0;
  private detailScroller: Scroller = new Scroller();
  private navScroller: Scroller = new Scroller();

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

  private bodyFontSize(): number {
    return this.isCompact() ? PANEL_BODY_FS_COMPACT : PANEL_BODY_FS_NORMAL;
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

  private canShowNavSummary(): boolean {
    return !this.isCompact() && this.navWidth() >= 200;
  }

  // ==================== 显示值派生（只读） ====================

  private isScreenOptionOn(value: string): boolean {
    if (value === 'fill') {
      return this.isFillScreen;
    }
    return !this.isFillScreen;
  }

  private isRateOptionOn(value: string): boolean {
    return this.expectedRefresh === value;
  }

  private refreshStateColor(): ResourceColor {
    if (this.refreshStateTone === 'good') {
      return $r('app.color.panel_green_text');
    }
    if (this.refreshStateTone === 'partial' || this.refreshStateTone === 'bad') {
      return $r('app.color.panel_warn_orange');
    }
    return $r('app.color.panel_info_blue');
  }

  private refreshDetailText(): string {
    return this.refreshStateDetail.length > 0 ? this.refreshStateDetail : '当前没有可显示的刷新率状态。';
  }

  private supportedHzText(): string {
    return this.supportedText.length > 0 ? this.supportedText : '读取中…';
  }

  private navSummary(index: number): string {
    if (index === 0) {
      return this.isFillScreen ? '铺满' : '留边';
    }
    if (index === 1) {
      return this.expectedLabel;
    }
    if (index === 2) {
      return this.frameSchedulerOn ? '调度开启' : this.engineFrameRate;
    }
    return this.backupBusy ? '处理中' : '';
  }

  private sectionTitle(): string {
    if (this.section === 0) {
      return '画面';
    }
    if (this.section === 1) {
      return '期望刷新率';
    }
    if (this.section === 2) {
      return '引擎帧率';
    }
    return '数据备份';
  }

  private sectionSubtitle(): string {
    if (this.section === 0) {
      return '选择游戏画面的铺满或留边方式。';
    }
    if (this.section === 1) {
      return '向系统声明期望刷新率；是否生效以当前屏幕与系统策略为准。';
    }
    if (this.section === 2) {
      return 'GP-Next 的帧率上限、实验调度与实测帧数。';
    }
    return '导出或导入全部存档与模组数据。';
  }

  private backupDescription(): string {
    return '导出全部存档与模组数据；导入时只替换备份里已有的项目，不影响其他数据。';
  }

  private engineStatColor(index: number): ResourceColor {
    if (index === 1) {
      return this.frameSchedulerOn ? $r('app.color.panel_warn_orange') : $r('app.color.panel_green_text');
    }
    if (index === 2) {
      return $r('app.color.panel_green_text');
    }
    return $r('app.color.panel_text_primary');
  }

  /** 在 @Builder 内按 index 读取当前 @Prop，避免把动态文本当成按值参数导致不刷新。 */
  private engineStatValue(index: number): string {
    if (index === 0) {
      return this.engineFrameRate;
    }
    if (index === 1) {
      return this.schedulerFrameRate;
    }
    return this.engineFpsMeasured;
  }

  private backupButtonBg(kind: string): ResourceColor {
    return kind === 'export' ? $r('app.color.panel_export_bg') : $r('app.color.panel_import_bg');
  }

  private backupButtonBorder(kind: string): ResourceColor {
    return kind === 'export' ? $r('app.color.panel_export_border') : $r('app.color.panel_import_border');
  }

  private backupButtonText(kind: string): ResourceColor {
    return kind === 'export' ? $r('app.color.panel_export_text') : $r('app.color.panel_import_text');
  }

  // ==================== 动作转发 ====================

  private selectSection(index: number): void {
    if (this.section !== index) {
      this.section = index;
      this.detailScroller.scrollTo({ xOffset: 0, yOffset: 0 });
    }
  }

  private selectScreen(value: string): void {
    if (value === 'fill') {
      if (!this.isFillScreen) {
        this.onToggleFill();
      }
      return;
    }
    if (this.isFillScreen) {
      this.onToggleFill();
    }
  }

  private selectRefresh(value: string): void {
    if (this.expectedRefresh !== value) {
      this.onPickRefresh(value);
    }
  }

  private handleLineAction(action: string): void {
    if (action === 'refresh-engine') {
      this.onRefreshEngine();
    } else if (action === 'force-unlimited') {
      this.onForceUnlimited();
    } else if (action === 'export-storage') {
      if (!this.backupBusy) {
        this.onExportStorage();
      }
    } else if (action === 'import-storage') {
      if (!this.backupBusy) {
        this.onImportStorage();
      }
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
        this.navRow(1, '期望刷新率', $r('app.media.ic_refresh'))
        this.navRow(2, '引擎帧率', $r('app.media.ic_engine'))
        this.navRow(3, '数据备份', $r('app.media.ic_backup'))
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

  @Builder
  secondaryAction(label: string, action: string) {
    Button({ type: ButtonType.Normal, stateEffect: true }) {
      Text(label)
        .fontSize(this.isCompact() ? 12 : 12.5)
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.panel_text_primary'))
        .lineHeight(18)
    }
    .height(this.isCompact() ? 32 : 34)
    .padding({ left: 10, right: 10 })
    .backgroundColor($r('app.color.panel_control_bg'))
    .border({ width: 1, color: $r('app.color.panel_control_border') })
    .borderRadius(6)
    .onClick(() => { this.handleLineAction(action); })
  }

  // ==================== 详情一：画面 ====================

  @Builder
  screenOption(value: string, title: string, desc: string) {
    Button({ type: ButtonType.Normal, stateEffect: true }) {
      Row({ space: 8 }) {
        Stack({ alignContent: Alignment.Center }) {
          Row()
            .width('100%')
            .height(value === 'fill' ? 22 : 13)
            .backgroundColor(this.isScreenOptionOn(value)
              ? $r('app.color.panel_primary')
              : $r('app.color.panel_text_muted'))
            .borderRadius(1)
        }
        .width(32)
        .height(22)
        .backgroundColor($r('app.color.panel_control_bg'))
        .border({
          width: 1,
          color: this.isScreenOptionOn(value)
            ? $r('app.color.panel_primary')
            : $r('app.color.panel_control_border')
        })
        .borderRadius(2)

        Column({ space: 2 }) {
          Text(title)
            .fontSize(this.isCompact() ? 14 : 15)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.panel_text_primary'))
            .lineHeight(20)
          Text(desc)
            .fontSize(11)
            .fontColor($r('app.color.panel_text_secondary'))
            .lineHeight(15)
            .maxLines(1)
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        if (this.isScreenOptionOn(value)) {
          Stack({ alignContent: Alignment.Center }) {
            Text('✓')
              .fontSize(11)
              .fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.panel_on_bright_green'))
              .lineHeight(14)
          }
          .width(18)
          .height(18)
          .borderRadius(9)
          .backgroundColor($r('app.color.panel_primary'))
        }
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .height(this.isCompact() ? 50 : 58)
    .padding({ left: 10, right: 9 })
    .backgroundColor(this.isScreenOptionOn(value)
      ? $r('app.color.panel_selected_bg')
      : $r('app.color.panel_control_bg'))
    .border({
      width: 1,
      color: this.isScreenOptionOn(value)
        ? $r('app.color.panel_selected_border')
        : $r('app.color.panel_control_border')
    })
    .borderRadius(8)
    .accessibilityText(title + '，' + desc)
    .onClick(() => { this.selectScreen(value); })
  }

  @Builder
  screenSection() {
    Column() {
      if (this.useWideOptions()) {
        Row({ space: 10 }) {
          Row() {
            this.screenOption('fill', '铺满', '填满整个屏幕')
          }
          .layoutWeight(1)

          Row() {
            this.screenOption('fit', '留边', '按比例保留黑边')
          }
          .layoutWeight(1)
        }
        .width('100%')
        .alignItems(VerticalAlign.Top)
      } else {
        Column({ space: 8 }) {
          this.screenOption('fill', '铺满', '填满整个屏幕')
          this.screenOption('fit', '留边', '按比例保留黑边')
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
      }

      Text('留边按 3:2–19:10 的比例完整显示，四周留黑边，不拉伸画面。')
        .fontSize(this.bodyFontSize())
        .fontColor($r('app.color.panel_text_secondary'))
        .lineHeight(this.isCompact() ? 18 : 20)
        .margin({ top: 10 })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  // ==================== 详情二：期望刷新率 ====================

  @Builder
  refreshMetricsBlock() {
    Row({ space: 12 }) {
      Column({ space: 1 }) {
        Text('当前屏幕')
          .fontSize(PANEL_SMALL_FS)
          .fontColor($r('app.color.panel_text_muted'))
          .lineHeight(16)
        Row({ space: 4 }) {
          Text(this.currentRefresh.toString())
            .fontSize(this.isCompact() ? 32 : 38)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.panel_text_primary'))
            .lineHeight(this.isCompact() ? 36 : 42)
          Text('Hz')
            .fontSize(12)
            .fontColor($r('app.color.panel_text_muted'))
            .lineHeight(18)
            .margin({ bottom: this.isCompact() ? 3 : 5 })
        }
        .alignItems(VerticalAlign.Bottom)
      }
      .alignItems(HorizontalAlign.Start)

      Text('→')
        .fontSize(18)
        .fontColor($r('app.color.panel_text_muted'))
        .lineHeight(22)
        .margin({ top: 18 })

      Column({ space: 1 }) {
        Text('期望值')
          .fontSize(PANEL_SMALL_FS)
          .fontColor($r('app.color.panel_text_muted'))
          .lineHeight(16)
        Text(this.expectedLabel)
          .fontSize(this.isCompact() ? 20 : 24)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.panel_green_text'))
          .lineHeight(this.isCompact() ? 24 : 30)
      }
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  refreshStatusBlock() {
    Column({ space: 3 }) {
      Row({ space: 6 }) {
        Row()
          .width(6)
          .height(6)
          .borderRadius(3)
          .backgroundColor(this.refreshStateColor())
        Text(this.refreshStateTitle)
          .fontSize(this.isCompact() ? 14 : 15)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.refreshStateColor())
          .lineHeight(this.isCompact() ? 19 : 21)
      }
      .alignItems(VerticalAlign.Center)

      Text(this.refreshDetailText())
        .fontSize(this.bodyFontSize())
        .fontColor($r('app.color.panel_text_primary'))
        .lineHeight(this.isCompact() ? 18 : 20)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .margin({ top: 10 })
  }

  @Builder
  rateOption(value: string, label: string) {
    Button({ type: ButtonType.Normal, stateEffect: true }) {
      Text(label)
        .fontSize(this.isCompact() ? 13 : 14)
        .fontWeight(this.isRateOptionOn(value) ? FontWeight.Bold : FontWeight.Medium)
        .fontColor(this.isRateOptionOn(value)
          ? $r('app.color.panel_text_primary')
          : $r('app.color.panel_text_secondary'))
        .lineHeight(20)
    }
    .layoutWeight(1)
    .height(this.isCompact() ? 36 : 40)
    .padding(0)
    .backgroundColor(this.isRateOptionOn(value)
      ? $r('app.color.panel_selected_bg')
      : $r('app.color.panel_control_bg'))
    .border({
      width: 1,
      color: this.isRateOptionOn(value)
        ? $r('app.color.panel_selected_border')
        : $r('app.color.panel_control_border')
    })
    .borderRadius(6)
    .accessibilityText('期望刷新率：' + label)
    .onClick(() => { this.selectRefresh(value); })
  }

  @Builder
  refreshSection() {
    Column() {
      Column() {
        this.refreshMetricsBlock()
        this.refreshStatusBlock()
      }
      .width('100%')
      .padding({ left: 14, right: 14, top: 11, bottom: 11 })
      .backgroundColor($r('app.color.panel_row_bg'))
      .border({ width: 1, color: $r('app.color.panel_control_border') })
      .borderRadius(8)
      .alignItems(HorizontalAlign.Start)

      Row({ space: 6 }) {
        this.rateOption('off', '关闭')
        this.rateOption('60', '60')
        this.rateOption('120', '120')
        this.rateOption('max', '最高')
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      .margin({ top: this.isCompact() ? 10 : 12 })

      Column({ space: 3 }) {
        Text() {
          Span('屏幕档位：')
          Span(this.supportedHzText())
            .fontColor($r('app.color.panel_text_primary'))
            .fontWeight(FontWeight.Medium)
        }
        .fontSize(PANEL_SMALL_FS)
        .fontColor($r('app.color.panel_text_muted'))
        .lineHeight(17)

        Text('仅声明期望，不锁帧')
          .fontSize(PANEL_SMALL_FS)
          .fontColor($r('app.color.panel_info_blue'))
          .lineHeight(17)
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .margin({ top: 9 })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  // ==================== 详情三：引擎帧率 ====================

  @Builder
  engineStat(index: number, label: string) {
    Column({ space: 3 }) {
      Text(label)
        .fontSize(PANEL_SMALL_FS)
        .fontColor($r('app.color.panel_text_muted'))
        .lineHeight(16)
      Text(this.engineStatValue(index))
        .fontSize(this.isCompact() ? 15 : 17)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.engineStatColor(index))
        .lineHeight(this.isCompact() ? 21 : 24)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .layoutWeight(1)
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  disableSchedulerButton() {
    Button({ type: ButtonType.Normal, stateEffect: true }) {
      Row({ space: 5 }) {
        Text('↻')
          .fontSize(12)
          .fontColor($r('app.color.panel_danger_text'))
          .lineHeight(18)
        Text('关闭并重新加载')
          .fontSize(this.isCompact() ? 11.5 : 12)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.panel_danger_text'))
          .lineHeight(18)
      }
      .alignItems(VerticalAlign.Center)
    }
    .height(this.isCompact() ? 30 : 32)
    .padding({ left: 10, right: 10 })
    .backgroundColor($r('app.color.panel_danger_bg'))
    .border({ width: 1, color: $r('app.color.panel_danger_border') })
    .borderRadius(6)
    .accessibilityText('关闭实验帧率调度并重新加载')
    .onClick(() => { this.onDisableScheduler(); })
  }

  @Builder
  engineSection() {
    Column() {
      Row() {
        this.engineStat(0, '帧率上限')
        Divider()
          .vertical(true)
          .strokeWidth(1)
          .height(this.isCompact() ? 28 : 32)
          .color($r('app.color.panel_divider'))
        this.engineStat(1, '实验调度')
        Divider()
          .vertical(true)
          .strokeWidth(1)
          .height(this.isCompact() ? 28 : 32)
          .color($r('app.color.panel_divider'))
        this.engineStat(2, '实测帧数')
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      .padding({ left: 12, right: 12, top: 10, bottom: 10 })
      .backgroundColor($r('app.color.panel_row_bg'))
      .border({ width: 1, color: $r('app.color.panel_control_border') })
      .borderRadius(8)

      Row({ space: 8 }) {
        this.secondaryAction('↻ 重新读取', 'refresh-engine')
        this.secondaryAction('设为不限', 'force-unlimited')
        Blank()
        Button({ type: ButtonType.Normal, stateEffect: true }) {
          Text('打开 GP-Next 设置 ↗')
            .fontSize(this.isCompact() ? 11.5 : 12)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.panel_info_blue'))
            .lineHeight(18)
        }
        .height(this.isCompact() ? 32 : 34)
        .padding({ left: 2, right: 2 })
        .backgroundColor(Color.Transparent)
        .onClick(() => { this.onOpenGpNext(); })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      .margin({ top: this.isCompact() ? 9 : 11 })

      Text('实测来自引擎循环，可能高于屏幕刷新率；是否生效以“实测帧数”为准。')
        .fontSize(this.bodyFontSize())
        .fontColor($r('app.color.panel_text_secondary'))
        .lineHeight(this.isCompact() ? 18 : 20)
        .margin({ top: 9 })

      if (this.frameSchedulerOn) {
        Column({ space: 6 }) {
          Row({ space: 6 }) {
            Image($r('app.media.ic_warning'))
              .width(16)
              .height(16)
              .objectFit(ImageFit.Contain)
            Text('实验帧率调度已开启')
              .fontSize(this.isCompact() ? 13 : 13.5)
              .fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.panel_warn_orange'))
              .lineHeight(19)
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)

          Text('可能造成卡顿；关闭后重新加载即可恢复。')
            .fontSize(this.bodyFontSize())
            .fontColor($r('app.color.panel_text_primary'))
            .lineHeight(this.isCompact() ? 18 : 20)

          Row() {
            Blank()
            this.disableSchedulerButton()
          }
          .width('100%')
          .margin({ top: 2 })
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        .margin({ top: 11 })
        .padding({ left: 12, right: 12, top: 10, bottom: 10 })
        .backgroundColor($r('app.color.panel_warn_bg'))
        .border({ width: 1, color: $r('app.color.panel_warn_border') })
        .borderRadius(8)
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  // ==================== 详情四：数据备份 ====================

  @Builder
  backupButton(kind: string, icon: string, label: string) {
    Button({ type: ButtonType.Normal, stateEffect: true }) {
      Row({ space: 6 }) {
        Text(icon)
          .fontSize(14)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.backupButtonText(kind))
          .lineHeight(18)
        Text(label)
          .fontSize(this.isCompact() ? 13 : 14)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.backupButtonText(kind))
          .lineHeight(19)
      }
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .height(this.isCompact() ? 38 : 42)
    .padding({ left: 10, right: 10 })
    .backgroundColor(this.backupButtonBg(kind))
    .border({ width: 1, color: this.backupButtonBorder(kind) })
    .borderRadius(7)
    .opacity(this.backupBusy ? 0.5 : 1)
    .enabled(!this.backupBusy)
    .accessibilityText(label)
    .onClick(() => {
      if (kind === 'export') {
        this.onExportStorage();
      } else {
        this.onImportStorage();
      }
    })
  }

  @Builder
  backupSection() {
    Column() {
      Text(this.backupDescription())
        .fontSize(this.bodyFontSize())
        .fontColor($r('app.color.panel_text_secondary'))
        .lineHeight(this.isCompact() ? 18 : 20)

      Row({ space: 10 }) {
        Row() {
          this.backupButton('export', '↓', '导出全部数据')
        }
        .layoutWeight(1)

        Row() {
          this.backupButton('import', '↑', '导入数据')
        }
        .layoutWeight(1)
      }
      .width('100%')
      .alignItems(VerticalAlign.Top)
      .margin({ top: 12 })

      if (this.backupBusy) {
        Text('正在处理，请稍候…')
          .fontSize(PANEL_SMALL_FS)
          .fontColor($r('app.color.panel_info_blue'))
          .lineHeight(17)
          .margin({ top: 9 })
      } else if (this.backupHint.length > 0) {
        Text(this.backupHint)
          .fontSize(PANEL_SMALL_FS)
          .fontColor($r('app.color.panel_info_blue'))
          .lineHeight(17)
          .margin({ top: 9 })
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  // ==================== 详情滚动区与底部主操作 ====================

  @Builder
  detailContent() {
    Column() {
      if (this.section === 0) {
        this.screenSection()
      } else if (this.section === 1) {
        this.refreshSection()
      } else if (this.section === 2) {
        this.engineSection()
      } else {
        this.backupSection()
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
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.panel_mask'))
    .onClick(() => { this.onClose(); })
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
