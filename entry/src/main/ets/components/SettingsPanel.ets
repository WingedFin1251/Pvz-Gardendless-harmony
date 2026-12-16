import {
  PANEL_SERIF_FAMILY, PANEL_MAX_WIDTH, PANEL_MAX_HEIGHT, PANEL_RADIUS, PANEL_TOP_RULE,
  PANEL_HPAD_NORMAL, PANEL_HPAD_COMPACT, PANEL_HPAD_TINY,
  PANEL_VPAD_TOP_NORMAL, PANEL_VPAD_TOP_COMPACT, PANEL_VPAD_BOTTOM_NORMAL, PANEL_VPAD_BOTTOM_COMPACT,
  PANEL_COVER_WIDTH_NORMAL, PANEL_COVER_WIDTH_MEDIUM, PANEL_COVER_WIDTH_NARROW,
  PANEL_SPREAD_GAP_NORMAL, PANEL_SPREAD_GAP_MEDIUM, PANEL_SPREAD_GAP_NARROW,
  PANEL_LEDGER_PAD_NORMAL, PANEL_LEDGER_PAD_MEDIUM, PANEL_LEDGER_PAD_NARROW,
  PANEL_LABEL_WIDTH_NORMAL, PANEL_LABEL_WIDTH_MEDIUM, PANEL_LABEL_WIDTH_NARROW,
  PANEL_ENTRY_GAP_NORMAL, PANEL_ENTRY_GAP_MEDIUM, PANEL_ENTRY_GAP_NARROW,
  PANEL_FS_COVER_NORMAL, PANEL_FS_COVER_MEDIUM, PANEL_FS_COVER_NARROW,
  PANEL_FS_ENTRY_NORMAL, PANEL_FS_ENTRY_MEDIUM, PANEL_FS_ENTRY_NARROW,
  PANEL_FS_BODY, PANEL_FS_HINT_NORMAL, PANEL_FS_HINT_COMPACT, PANEL_ENGINE_STACK_BELOW
} from '../common/PanelStyle';
import { parseVp } from '../common/AspectRatio';

/**
 * 壳层设置面板（长按 GP 按钮打开）—— 纸上庭园 · 横屏原生版。
 *
 * 视觉依据：用户 2026-12-17 修改的横屏版 almanac.html（封面索引 + 账本式设置条目）。
 * 设计约定：**本组件只负责画和转发点击**，不持有任何业务状态、不做读写。
 * 所有显示值由父组件算好后通过 @Prop 传入（刷新率标题/说明/色调已由 Index 拆好），
 * 所有动作通过回调交回父组件执行 —— 刷新率投票/帧率读取等逻辑仍集中在 Index 一处。
 *
 * 布局：
 *   - 整屏为暗色遮罩，面板最大 1180×636vp，居中；点击遮罩关闭（由根节点接住）。
 *   - 面板内是「左封面 + 右账本」的固定双栏：封面不随账本滚动，方便随时点「完成」或索引。
 *   - 右栏用 List 承载四个设置条目；窄屏/矮屏时账本独立滚动，封面索引调用 scrollToIndex。
 *   - 只有横屏：按可用宽高三档缩放，不实现竖屏底栏/单栏布局（module.json5 已锁 landscape）。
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
  private ledgerScroller: Scroller = new Scroller();

  // ==================== 响应断点与尺寸 ====================

  private isCompact(): boolean {
    return this.availH > 0 && this.availH < 720;
  }

  private isUltraShort(): boolean {
    return this.availH > 0 && this.availH < 400;
  }

  private isMedium(): boolean {
    return this.availW < 1080;
  }

  private isNarrow(): boolean {
    return this.availW < 860;
  }

  private isTiny(): boolean {
    return this.availW < 760;
  }

  private panelWidth(): number {
    if (this.availW <= 0) {
      return PANEL_MAX_WIDTH;
    }
    const margin: number = this.availW < 720 ? 16 : 40;
    return Math.min(PANEL_MAX_WIDTH, Math.max(300, this.availW - margin));
  }

  private panelHeight(): number {
    if (this.availH <= 0) {
      return 507;
    }
    const margin: number = this.isCompact() ? (this.availH < 520 ? 18 : 26) : 32;
    // 估算值按 ArkUI 实际行高留 24vp 余量：避免最后一行的说明文字被 List 视口裁掉半行。
    const natural: number = this.pagePadTop() + this.headerHeightEstimate()
      + Math.max(this.coverHeightEstimate(), this.ledgerHeightEstimate()) + this.pagePadBottom() + 24;
    return Math.min(PANEL_MAX_HEIGHT, Math.max(300, Math.min(natural, this.availH - margin)));
  }

  /** 只用于估算面板自然高度（设计稿 1180×507vp，不随内容固定拉满 636vp） */
  private textLines(text: string, width: number, fontSize: number): number {
    const usable: number = Math.max(1, width);
    const lines: number = Math.ceil((text.length * fontSize) / usable);
    return Math.max(1, lines);
  }

  private headerHeightEstimate(): number {
    return 36 + this.headerPadBottom() + 1 + this.spreadTop();
  }

  private coverHeightEstimate(): number {
    let height: number = this.coverTitleLineHeight();
    if (!this.isUltraShort()) {
      height += this.ledeMarginTop() + this.ledeLineHeight();
    }
    height += this.indexMarginTop() + 1 + this.indexHeight() * 4;
    height += this.bottomMarginTop() + this.doneHeight() + this.noteMarginTop()
      + Math.round(this.noteFontSize() * 1.45);
    return height;
  }

  private ledgerHeightEstimate(): number {
    const w: number = Math.max(160, this.contentWidth());
    const hintH: number = this.hintLineHeight();
    const screenLines: number = this.textLines(
      '留边按 3:2–19:10 的比例完整显示，四周留黑边，不拉伸画面。', w, this.hintFontSize());
    const screenH: number = this.entryPadBottom() + this.screenHeight() + this.hintMarginTop() + hintH * screenLines;

    const statusW: number = this.isNarrow()
      ? w
      : Math.max(100, w - (this.isCompact() ? 170 : 198) - this.refreshGap() - this.statusPadLeft());
    const detailLines: number = this.textLines(this.refreshStateDetail, statusW, this.statusDetailSize());
    const statusH: number = this.statusTitleLineHeight() + 2 + detailLines * this.statusDetailLineHeight();
    const metricsH: number = 14 + this.currentLineHeight() + 2;
    const topH: number = this.isNarrow()
      ? metricsH + 8 + statusH
      : Math.max(metricsH, statusH);
    const refreshH: number = 1 + this.entryPadTop() + this.entryPadBottom() + topH + this.rateMarginTop()
      + this.rateHeight() + this.refreshFootMarginTop() + this.refreshFootSize() + 5;

    const statsH: number = this.statLabelSize() + 4 + 2 + this.statValueLineHeight();
    const engineTopH: number = this.engineStacked()
      ? statsH + 8 + this.actionHeight()
      : Math.max(statsH, this.actionHeight());
    const engineLines: number = this.textLines(
      '实测来自引擎循环，可能高于屏幕刷新率；是否生效以“实测帧数”为准。', w, this.hintFontSize());
    let engineH: number = 1 + this.entryPadTop() + this.entryPadBottom() + engineTopH
      + this.engineHintMarginTop() + hintH * engineLines;
    if (this.frameSchedulerOn) {
      const alertText: string = '「实验帧率调度」已开启，可能造成卡顿；关闭后重新加载即可恢复。';
      const alertW: number = this.isTiny() ? w - 28 : Math.max(80, w - 20 - 12 - 118);
      const alertLines: number = this.textLines(alertText, alertW, this.alertLineSize());
      let alertH: number = this.alertPadV() * 2 + Math.max(this.dangerHeight(), alertLines * this.alertLineHeight());
      if (this.isTiny()) {
        alertH += 8 + this.dangerHeight();
      }
      engineH += this.alertMarginTop() + alertH;
    }

    let backupH: number = 1 + this.entryPadTop();
    if (this.isTiny()) {
      const backupLines: number = this.textLines(this.backupHintText(), w, this.backupHintSize());
      backupH += backupLines * this.backupHintLineHeight() + 8 + this.actionHeight();
    } else {
      const hintW: number = Math.max(100, w - 14 - 178);
      const backupLines: number = this.textLines(this.backupHintText(), hintW, this.backupHintSize());
      backupH += Math.max(backupLines * this.backupHintLineHeight(), this.actionHeight());
    }

    return screenH + refreshH + engineH + backupH;
  }

  private pagePadH(): number {
    if (this.isTiny()) {
      return PANEL_HPAD_TINY;
    }
    return this.isCompact() ? PANEL_HPAD_COMPACT : PANEL_HPAD_NORMAL;
  }

  private pagePadTop(): number {
    return this.isCompact() ? PANEL_VPAD_TOP_COMPACT : PANEL_VPAD_TOP_NORMAL;
  }

  private pagePadBottom(): number {
    return this.isCompact() ? PANEL_VPAD_BOTTOM_COMPACT : PANEL_VPAD_BOTTOM_NORMAL;
  }

  private coverWidth(): number {
    if (this.isNarrow()) {
      return PANEL_COVER_WIDTH_NARROW;
    }
    return this.isMedium() ? PANEL_COVER_WIDTH_MEDIUM : PANEL_COVER_WIDTH_NORMAL;
  }

  private spreadGap(): number {
    if (this.isNarrow()) {
      return PANEL_SPREAD_GAP_NARROW;
    }
    return this.isMedium() ? PANEL_SPREAD_GAP_MEDIUM : PANEL_SPREAD_GAP_NORMAL;
  }

  private spreadTop(): number {
    return this.isCompact() ? 11 : 16;
  }

  private ledgerPadLeft(): number {
    if (this.isNarrow()) {
      return PANEL_LEDGER_PAD_NARROW;
    }
    return this.isMedium() ? PANEL_LEDGER_PAD_MEDIUM : PANEL_LEDGER_PAD_NORMAL;
  }

  private labelWidth(): number {
    if (this.isNarrow()) {
      return PANEL_LABEL_WIDTH_NARROW;
    }
    return this.isMedium() ? PANEL_LABEL_WIDTH_MEDIUM : PANEL_LABEL_WIDTH_NORMAL;
  }

  private entryGap(): number {
    if (this.isNarrow()) {
      return PANEL_ENTRY_GAP_NARROW;
    }
    return this.isMedium() ? PANEL_ENTRY_GAP_MEDIUM : PANEL_ENTRY_GAP_NORMAL;
  }

  private contentWidth(): number {
    return this.panelWidth() - this.pagePadH() * 2 - this.coverWidth() - this.spreadGap()
      - this.ledgerPadLeft() - this.labelWidth() - this.entryGap();
  }

  private engineStacked(): boolean {
    return this.contentWidth() < PANEL_ENGINE_STACK_BELOW;
  }

  private headerPadBottom(): number {
    return this.isCompact() ? 8 : 11;
  }

  private coverTitleSize(): number {
    if (this.isUltraShort()) {
      return 34;
    }
    if (this.isNarrow()) {
      return PANEL_FS_COVER_NARROW;
    }
    if (this.isMedium() || this.isCompact()) {
      return PANEL_FS_COVER_MEDIUM;
    }
    return PANEL_FS_COVER_NORMAL;
  }

  private coverTitleLineHeight(): number {
    return Math.round(this.coverTitleSize() * 1.04);
  }

  private ledeFontSize(): number {
    return this.isCompact() ? 12.5 : PANEL_FS_BODY;
  }

  private ledeLineHeight(): number {
    return this.isCompact() ? 19 : 20.8;
  }

  private ledeMarginTop(): number {
    return this.isCompact() ? 8 : 10;
  }

  private indexMarginTop(): number {
    if (this.isUltraShort()) {
      return 8;
    }
    return this.isCompact() ? 14 : 18;
  }

  private indexPadV(): number {
    if (this.isUltraShort()) {
      return 4;
    }
    return this.isCompact() ? 6 : 8;
  }

  private indexTitleSize(): number {
    return this.isUltraShort() ? 12 : 13;
  }

  private indexTitleLineHeight(): number {
    return Math.round(this.indexTitleSize() * 1.35);
  }

  private indexSubSize(): number {
    return 10;
  }

  private indexSubLineHeight(): number {
    return 14;
  }

  private indexHeight(): number {
    return this.indexPadV() * 2 + this.indexTitleLineHeight();
  }

  private bottomMarginTop(): number {
    return this.isUltraShort() ? 4 : 8;
  }

  private doneHeight(): number {
    if (this.isUltraShort()) {
      return 38;
    }
    return this.isCompact() ? 42 : 48;
  }

  private noteMarginTop(): number {
    if (this.isUltraShort()) {
      return 3;
    }
    return this.isCompact() ? 6 : 9;
  }

  private noteFontSize(): number {
    return this.isCompact() ? 10 : 10.5;
  }

  private entryPadTop(): number {
    return this.isCompact() ? 9 : 13;
  }

  private entryPadBottom(): number {
    return this.isCompact() ? 9 : 12;
  }

  private labelTitleSize(): number {
    if (this.isNarrow()) {
      return PANEL_FS_ENTRY_NARROW;
    }
    if (this.isMedium() || this.isCompact()) {
      return PANEL_FS_ENTRY_MEDIUM;
    }
    return PANEL_FS_ENTRY_NORMAL;
  }

  private labelTitleLineHeight(): number {
    return this.labelTitleSize() + 4;
  }

  private labelSubSize(): number {
    return this.isCompact() ? 10.3 : 10.5;
  }

  private labelSubLineHeight(): number {
    return Math.round(this.labelSubSize() * 1.5);
  }

  private hintFontSize(): number {
    return this.isCompact() ? PANEL_FS_HINT_COMPACT : PANEL_FS_HINT_NORMAL;
  }

  private hintLineHeight(): number {
    return this.isCompact() ? 15.1 : 17;
  }

  private hintMarginTop(): number {
    return this.isCompact() ? 5 : 8;
  }

  private screenHeight(): number {
    return this.isCompact() ? 42 : 50;
  }

  private screenPadH(): number {
    if (this.isUltraShort()) {
      return 8;
    }
    return this.isCompact() ? 10 : 12;
  }

  private screenNameSize(): number {
    return this.isNarrow() ? 15 : 16;
  }

  private screenDescSize(): number {
    return this.isNarrow() ? 10 : 11;
  }

  private screenMarkSize(): number {
    return this.isNarrow() ? 16 : 18;
  }

  private metricsGap(): number {
    return this.isCompact() ? 10 : 14;
  }

  private currentSize(): number {
    return this.isCompact() ? 40 : 48;
  }

  private currentLineHeight(): number {
    return Math.round(this.currentSize() * 0.95);
  }

  private hzSize(): number {
    return this.isCompact() ? 12 : 14;
  }

  private targetSize(): number {
    return this.isCompact() ? 18 : 19;
  }

  private refreshGap(): number {
    return this.isCompact() ? 13 : 17;
  }

  private statusPadLeft(): number {
    return this.isCompact() ? 13 : 16;
  }

  private statusTitleSize(): number {
    return this.isCompact() ? 15.5 : 17;
  }

  private statusTitleLineHeight(): number {
    return this.isCompact() ? 20 : 22;
  }

  private statusDetailSize(): number {
    return this.isCompact() ? 10.3 : 10.8;
  }

  private statusDetailLineHeight(): number {
    return this.isCompact() ? 15 : 16.8;
  }

  private rateHeight(): number {
    return this.isCompact() ? 36 : 40;
  }

  private rateFontSize(): number {
    return this.isCompact() ? 12.5 : 13.5;
  }

  private rateMarginTop(): number {
    return this.isCompact() ? 8 : 11;
  }

  private refreshFootSize(): number {
    return this.isCompact() ? 10.2 : 10.7;
  }

  private refreshFootMarginTop(): number {
    return this.isCompact() ? 5 : 8;
  }

  private statPadH(): number {
    return this.isCompact() ? 12 : 17;
  }

  private statLabelSize(): number {
    return this.isCompact() ? 10 : 10.3;
  }

  private statValueSize(): number {
    return this.isCompact() ? 19 : 22;
  }

  private statValueLineHeight(): number {
    return this.isCompact() ? 23 : 26;
  }

  private statDividerHeight(): number {
    return this.statValueLineHeight() + this.statLabelSize() + 8;
  }

  private actionHeight(): number {
    return this.isCompact() ? 30 : 32;
  }

  private actionFontSize(): number {
    return this.isCompact() ? 10.4 : 10.8;
  }

  private actionGap(): number {
    return this.isCompact() ? 5 : 6;
  }

  private engineHintMarginTop(): number {
    return this.isCompact() ? 5 : 8;
  }

  private alertMarginTop(): number {
    return this.isCompact() ? 8 : 10;
  }

  private alertPadV(): number {
    return this.isCompact() ? 7 : 8;
  }

  private alertLineSize(): number {
    return this.isCompact() ? 10.4 : 10.8;
  }

  private alertLineHeight(): number {
    return this.isCompact() ? 15 : 16.7;
  }

  private dangerHeight(): number {
    return this.isCompact() ? 32 : 34;
  }

  private dangerFontSize(): number {
    return this.isCompact() ? 10.4 : 10.8;
  }

  private backupHintSize(): number {
    return this.isCompact() ? 10.4 : 11;
  }

  private backupHintLineHeight(): number {
    return this.isCompact() ? 15.1 : 17;
  }

  // ==================== 显示值派生（只读） ====================

  private isBackupStyle(styleKind: string): boolean {
    return styleKind === 'export' || styleKind === 'import';
  }

  /** 普通操作是纸色描边；导出用苔绿实底（主操作），导入用暖金实底（次主操作但同样重要） */
  private actionBackground(styleKind: string): ResourceColor {
    if (styleKind === 'export') {
      return $r('app.color.panel_moss_deep');
    }
    if (styleKind === 'import') {
      return $r('app.color.panel_sun');
    }
    return $r('app.color.panel_button_light');
  }

  private actionBorder(styleKind: string): ResourceColor {
    if (styleKind === 'export') {
      return $r('app.color.panel_moss_deep');
    }
    if (styleKind === 'import') {
      return $r('app.color.panel_amber');
    }
    return $r('app.color.panel_rule_strong');
  }

  private actionForeground(styleKind: string): ResourceColor {
    if (styleKind === 'export') {
      return $r('app.color.panel_on_moss');
    }
    if (styleKind === 'import') {
      return $r('app.color.panel_ink');
    }
    return $r('app.color.panel_ink_soft');
  }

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
      return $r('app.color.panel_moss');
    }
    if (this.refreshStateTone === 'partial') {
      return $r('app.color.panel_amber');
    }
    if (this.refreshStateTone === 'bad') {
      return $r('app.color.panel_red');
    }
    return $r('app.color.panel_ink_soft');
  }

  private supportedHzText(): string {
    return this.supportedText.length > 0 ? this.supportedText : '读取中…';
  }

  private backupHintText(): string {
    if (this.backupHint.length > 0) {
      return this.backupHint;
    }
    return '导出全部存档与模组数据；导入时只替换备份里已有的项目，不影响其他数据。';
  }

  // ==================== 动作转发 ====================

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

  private scrollToSection(index: number): void {
    this.ledgerScroller.scrollToIndex(index, true, ScrollAlign.START);
  }

  // ==================== 页头 ====================

  @Builder
  headerBar() {
    Row() {
      Row({ space: 8 }) {
        Image($r('app.media.startIcon'))
          .width(23)
          .height(23)
          .objectFit(ImageFit.Cover)
          .border({ width: 1, color: $r('app.color.panel_rule_strong') })
          .borderRadius(3)
        Text('GARDENDLESS')
          .fontSize(13)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.panel_ink'))
          .letterSpacing(0.8)
        Row()
          .width(1)
          .height(12)
          .backgroundColor($r('app.color.panel_rule_strong'))
        Text('壳层设置')
          .fontSize(12)
          .fontColor($r('app.color.panel_ink_soft'))
          .letterSpacing(0.2)
      }
      .alignItems(VerticalAlign.Center)

      Blank()

      if (!this.isTiny()) {
        Text('长按 GP 按钮打开')
          .fontSize(11)
          .fontColor($r('app.color.panel_muted'))
          .letterSpacing(0.2)
          .margin({ right: 13 })
      }

      Button({ type: ButtonType.Normal, stateEffect: true }) {
        Row({ space: 5 }) {
          Text('关闭')
            .fontSize(11.5)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.panel_ink_soft'))
          Text('✕')
            .fontSize(16)
            .fontColor($r('app.color.panel_ink_soft'))
        }
        .alignItems(VerticalAlign.Center)
      }
      .height(36)
      .padding({ left: 8, right: 4 })
      .backgroundColor(Color.Transparent)
      .borderRadius(0)
      .accessibilityText('关闭设置')
      .onClick(() => { this.onClose(); })
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
    .padding({ bottom: this.headerPadBottom() })
    .border({ width: { bottom: 1 }, color: $r('app.color.panel_ink') })
    .margin({ bottom: this.spreadTop() })
  }

  // ==================== 左封面 ====================

  @Builder
  coverIndexButton(title: string, sub: string, index: number) {
    Button({ type: ButtonType.Normal, stateEffect: true }) {
      Row({ space: 8 }) {
        Text(title)
          .fontSize(this.indexTitleSize())
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.panel_ink'))
          .lineHeight(this.indexTitleLineHeight())
          .layoutWeight(1)
        Text(sub)
          .fontSize(this.indexSubSize())
          .fontColor($r('app.color.panel_muted'))
          .lineHeight(this.indexSubLineHeight())
          .maxLines(1)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .height(this.indexHeight())
    .padding({ left: 2, right: 0 })
    .backgroundColor(Color.Transparent)
    .border({ width: { top: 1 }, color: $r('app.color.panel_rule') })
    .borderRadius(0)
    .accessibilityText(title + '，' + sub)
    .onClick(() => { this.scrollToSection(index); })
  }

  @Builder
  coverColumn() {
    Column() {
      Text('设置')
        .fontFamily(PANEL_SERIF_FAMILY)
        .fontSize(this.coverTitleSize())
        .fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.panel_ink'))
        .lineHeight(this.coverTitleLineHeight())
        .letterSpacing(1.5)

      if (!this.isUltraShort()) {
        Text('画面、刷新率与引擎帧率。')
          .fontSize(this.ledeFontSize())
          .fontColor($r('app.color.panel_ink_soft'))
          .lineHeight(this.ledeLineHeight())
          .margin({ top: this.ledeMarginTop() })
      }

      Column() {
        this.coverIndexButton('画面', '显示比例', 0)
        this.coverIndexButton('期望刷新率', '系统声明', 1)
        this.coverIndexButton('引擎帧率', 'GP-Next', 2)
        this.coverIndexButton('数据备份', '存档与模组', 3)
      }
      .width('100%')
      .margin({ top: this.indexMarginTop() })
      .border({ width: { bottom: 1 }, color: $r('app.color.panel_rule') })

      Blank()

      Column() {
        Button({ type: ButtonType.Normal, stateEffect: true }) {
          Row() {
            Text('完成并返回游戏')
              .fontSize(14)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.panel_on_moss'))
              .letterSpacing(1)
            Blank()
            Text('→')
              .fontSize(17)
              .fontColor($r('app.color.panel_on_moss'))
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
        }
        .width('100%')
        .height(this.doneHeight())
        .padding({ left: 17, right: 14 })
        .backgroundColor($r('app.color.panel_moss_deep'))
        .borderRadius(0)
        .accessibilityText('完成并返回游戏')
        .onClick(() => { this.onClose(); })

        Row({ space: 6 }) {
          Text('✓')
            .fontSize(12)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.panel_moss'))
          Text('选项更改后即时保存')
            .fontSize(this.noteFontSize())
            .fontColor($r('app.color.panel_muted'))
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
        .margin({ top: this.noteMarginTop() })
      }
      .width('100%')
      .margin({ top: this.bottomMarginTop() })
    }
    .width(this.coverWidth())
    .height('100%')
    .alignItems(HorizontalAlign.Start)
  }

  // ==================== 账本公共：标签 / 按钮 ====================

  @Builder
  entryLabel(title: string, sub: string) {
    Column() {
      Text(title)
        .fontFamily(PANEL_SERIF_FAMILY)
        .fontSize(this.labelTitleSize())
        .fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.panel_ink'))
        .lineHeight(this.labelTitleLineHeight())
        .letterSpacing(0.7)
      Text(sub)
        .fontSize(this.labelSubSize())
        .fontColor($r('app.color.panel_muted'))
        .lineHeight(this.labelSubLineHeight())
        .margin({ top: 1 })
    }
    .width(this.labelWidth())
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  lineActionButton(label: string, icon: string, action: string, styleKind: string) {
    Button({ type: ButtonType.Normal, stateEffect: true }) {
      Row({ space: 5 }) {
        if (icon.length > 0) {
          Text(icon)
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.actionForeground(styleKind))
        }
        Text(label)
          .fontSize(this.actionFontSize())
          .fontWeight(FontWeight.Medium)
          .fontColor(this.actionForeground(styleKind))
      }
      .alignItems(VerticalAlign.Center)
    }
    .height(this.actionHeight())
    .padding({ left: 9, right: 9 })
    .backgroundColor(this.actionBackground(styleKind))
    .border({ width: 1, color: this.actionBorder(styleKind) })
    .borderRadius(0)
    .opacity(this.isBackupStyle(styleKind) && this.backupBusy ? 0.42 : 1)
    .enabled(!(this.isBackupStyle(styleKind) && this.backupBusy))
    .onClick(() => { this.handleLineAction(action); })
  }

  @Builder
  gpNextLink() {
    Button({ type: ButtonType.Normal, stateEffect: true }) {
      Row({ space: 4 }) {
        Text('打开 GP-Next 设置')
          .fontSize(this.actionFontSize())
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.panel_moss_deep'))
        Text('↗')
          .fontSize(12)
          .fontColor($r('app.color.panel_moss_deep'))
      }
      .alignItems(VerticalAlign.Center)
    }
    .height(this.actionHeight())
    .padding({ left: 2, right: 2 })
    .backgroundColor(Color.Transparent)
    .border({ width: { bottom: 1 }, color: $r('app.color.panel_link_rule') })
    .borderRadius(0)
    .onClick(() => { this.onOpenGpNext(); })
  }

  // ==================== 条目一：画面 ====================

  @Builder
  screenOption(value: string, title: string, sub: string, isFit: boolean) {
    Button({ type: ButtonType.Normal, stateEffect: true }) {
      Row({ space: this.isNarrow() ? 6 : 9 }) {
        Stack({ alignContent: Alignment.Center }) {
          Row()
            .width('100%')
            .height(isFit ? 15 : 24)
            .backgroundColor($r('app.color.panel_moss'))
        }
        .width(36)
        .height(24)
        .backgroundColor(isFit ? $r('app.color.panel_ink') : $r('app.color.panel_paper_deep'))
        .border({ width: 1, color: $r('app.color.panel_rule_strong') })
        .clip(true)

        if (this.isNarrow()) {
          Column() {
            Text(title)
              .fontSize(this.screenNameSize())
              .fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.panel_ink'))
              .lineHeight(this.screenNameSize() + 3)
            Text(sub)
              .fontSize(this.screenDescSize())
              .fontColor($r('app.color.panel_muted'))
              .lineHeight(this.screenDescSize() + 3)
              .maxLines(1)
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)
        } else {
          Row({ space: 8 }) {
            Text(title)
              .fontSize(this.screenNameSize())
              .fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.panel_ink'))
              .lineHeight(this.screenNameSize() + 3)
            Text(sub)
              .fontSize(this.screenDescSize())
              .fontColor($r('app.color.panel_muted'))
              .lineHeight(this.screenDescSize() + 3)
              .maxLines(1)
          }
          .alignItems(VerticalAlign.Center)
          .layoutWeight(1)
        }

        Stack({ alignContent: Alignment.Center }) {
          if (this.isScreenOptionOn(value)) {
            Text('✓')
              .fontSize(11)
              .fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.panel_ink'))
          }
        }
        .width(this.screenMarkSize())
        .height(this.screenMarkSize())
        .borderRadius(this.screenMarkSize() / 2)
        .backgroundColor(this.isScreenOptionOn(value) ? $r('app.color.panel_sun') : Color.Transparent)
        .border({
          width: 1,
          color: this.isScreenOptionOn(value) ? $r('app.color.panel_ink') : $r('app.color.panel_rule_strong')
        })
      }
      .width('100%')
      .padding({ left: this.screenPadH(), right: this.screenPadH() })
      .alignItems(VerticalAlign.Center)
    }
    .layoutWeight(1)
    .height(this.screenHeight())
    .padding(0)
    .backgroundColor(this.isScreenOptionOn(value) ? $r('app.color.panel_option_soft') : Color.Transparent)
    .border({ width: { bottom: this.isScreenOptionOn(value) ? 3 : 0 }, color: $r('app.color.panel_moss') })
    .borderRadius(0)
    .accessibilityText(title + '，' + sub)
    .onClick(() => { this.selectScreen(value); })
  }

  @Builder
  screenEntry() {
    Column() {
      Row({ space: this.entryGap() }) {
        this.entryLabel('画面', '显示比例')
        Column() {
          Row() {
            this.screenOption('fill', '铺满', '填满整个屏幕', false)
            Divider()
              .vertical(true)
              .strokeWidth(1)
              .color($r('app.color.panel_rule_strong'))
              .height(this.screenHeight())
            this.screenOption('fit', '留边', '按比例保留黑边', true)
          }
          .width('100%')
          .backgroundColor($r('app.color.panel_option_bg'))
          .border({ width: 1, color: $r('app.color.panel_rule_strong') })
          .alignItems(VerticalAlign.Center)

          Text('留边按 3:2–19:10 的比例完整显示，四周留黑边，不拉伸画面。')
            .fontSize(this.hintFontSize())
            .fontColor($r('app.color.panel_muted'))
            .lineHeight(this.hintLineHeight())
            .margin({ top: this.hintMarginTop() })
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
      }
      .width('100%')
      .alignItems(VerticalAlign.Top)
      .padding({ bottom: this.entryPadBottom() })
    }
    .width('100%')
  }

  // ==================== 条目二：期望刷新率 ====================

  @Builder
  refreshMetrics() {
    Row({ space: this.metricsGap() }) {
      Column() {
        Text('当前屏幕')
          .fontSize(10.5)
          .fontColor($r('app.color.panel_muted'))
          .lineHeight(14)
        Row({ space: 4 }) {
          Text(this.currentRefresh.toString())
            .fontSize(this.currentSize())
            .fontWeight(FontWeight.Normal)
            .fontColor($r('app.color.panel_ink'))
            .lineHeight(this.currentLineHeight())
          Text('Hz')
            .fontSize(this.hzSize())
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.panel_muted'))
            .lineHeight(this.hzSize() + 3)
            .margin({ bottom: 6 })
        }
        .alignItems(VerticalAlign.Bottom)
      }
      .alignItems(HorizontalAlign.Start)

      Text('→')
        .fontSize(18)
        .fontColor($r('app.color.panel_rule_strong'))
        .margin({ top: 12 })

      Column() {
        Text('期望值')
          .fontSize(10.5)
          .fontColor($r('app.color.panel_muted'))
          .lineHeight(14)
        Text(this.expectedLabel)
          .fontSize(this.targetSize())
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.panel_moss_deep'))
          .lineHeight(this.targetSize() + 6)
      }
      .alignItems(HorizontalAlign.Start)
    }
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  refreshStatusBlock() {
    Column() {
      Text(this.refreshStateTitle)
        .fontFamily(PANEL_SERIF_FAMILY)
        .fontSize(this.statusTitleSize())
        .fontWeight(FontWeight.Bold)
        .fontColor(this.refreshStateColor())
        .lineHeight(this.statusTitleLineHeight())
        .letterSpacing(0.4)
      Text(this.refreshStateDetail)
        .fontSize(this.statusDetailSize())
        .fontColor($r('app.color.panel_muted'))
        .lineHeight(this.statusDetailLineHeight())
        .margin({ top: 2 })
    }
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  rateButton(label: string, value: string) {
    Button({ type: ButtonType.Normal, stateEffect: true }) {
      Text(label)
        .fontSize(this.rateFontSize())
        .fontWeight(FontWeight.Medium)
        .fontColor(this.isRateOptionOn(value)
          ? $r('app.color.panel_on_moss_soft')
          : $r('app.color.panel_ink_soft'))
        .letterSpacing(0.35)
    }
    .layoutWeight(1)
    .height(this.rateHeight() - 2)
    .padding(0)
    .backgroundColor(this.isRateOptionOn(value) ? $r('app.color.panel_moss_deep') : Color.Transparent)
    .borderRadius(0)
    .accessibilityText(label)
    .onClick(() => { this.selectRefresh(value); })
  }

  @Builder
  rateChoices() {
    Row() {
      this.rateButton('关闭', 'off')
      Divider()
        .vertical(true)
        .strokeWidth(1)
        .color($r('app.color.panel_rule_strong'))
        .height(this.rateHeight() - 2)
      this.rateButton('60', '60')
      Divider()
        .vertical(true)
        .strokeWidth(1)
        .color($r('app.color.panel_rule_strong'))
        .height(this.rateHeight() - 2)
      this.rateButton('120', '120')
      Divider()
        .vertical(true)
        .strokeWidth(1)
        .color($r('app.color.panel_rule_strong'))
        .height(this.rateHeight() - 2)
      this.rateButton('最高', 'max')
    }
    .width('100%')
    .height(this.rateHeight())
    .backgroundColor($r('app.color.panel_paper_light'))
    .border({ width: 1, color: $r('app.color.panel_rule_strong') })
    .margin({ top: this.rateMarginTop() })
  }

  @Builder
  refreshFoot() {
    Row() {
      Text() {
        Span('屏幕档位：')
        Span(this.supportedHzText())
          .fontColor($r('app.color.panel_ink_soft'))
          .fontWeight(FontWeight.Medium)
      }
      .fontSize(this.refreshFootSize())
      .fontColor($r('app.color.panel_muted'))
      .lineHeight(this.refreshFootSize() + 5)

      Blank()

      Text('仅声明期望，不锁帧')
        .fontSize(this.refreshFootSize())
        .fontColor($r('app.color.panel_muted'))
        .lineHeight(this.refreshFootSize() + 5)
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
    .margin({ top: this.refreshFootMarginTop() })
  }

  @Builder
  refreshEntry() {
    Column() {
      Divider()
        .strokeWidth(1)
        .color($r('app.color.panel_rule'))
        .width('100%')

      Row({ space: this.entryGap() }) {
        this.entryLabel('期望刷新率', '系统声明')

        Column() {
          if (this.isNarrow()) {
            Column() {
              this.refreshMetrics()
              Column() {
                this.refreshStatusBlock()
              }
              .width('100%')
              .alignItems(HorizontalAlign.Start)
              .margin({ top: 8 })
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
          } else {
            Row() {
              this.refreshMetrics()
              Column() {
                this.refreshStatusBlock()
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)
              .margin({ left: this.refreshGap() })
              .padding({ left: this.statusPadLeft() })
              .border({ width: { left: 1 }, color: $r('app.color.panel_rule') })
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)
          }

          this.rateChoices()
          this.refreshFoot()
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
      }
      .width('100%')
      .alignItems(VerticalAlign.Top)
      .padding({ top: this.entryPadTop(), bottom: this.entryPadBottom() })
    }
    .width('100%')
  }

  // ==================== 条目三：引擎帧率 ====================

  @Builder
  engineStat(label: string, value: string, measured: boolean) {
    Column() {
      Text(label)
        .fontSize(this.statLabelSize())
        .fontColor($r('app.color.panel_muted'))
        .lineHeight(this.statLabelSize() + 4)
      Text(value)
        .fontSize(this.statValueSize())
        .fontWeight(FontWeight.Medium)
        .fontColor(measured ? $r('app.color.panel_moss') : $r('app.color.panel_ink'))
        .lineHeight(this.statValueLineHeight())
        .margin({ top: 2 })
        .maxLines(1)
    }
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  engineStats() {
    Row() {
      Column() {
        this.engineStat('帧率上限', this.engineFrameRate, false)
      }
      .padding({ left: 0, right: this.statPadH() })

      Divider()
        .vertical(true)
        .strokeWidth(1)
        .color($r('app.color.panel_rule'))
        .height(this.statDividerHeight())

      Column() {
        this.engineStat('实验调度', this.schedulerFrameRate, false)
      }
      .padding({ left: this.statPadH(), right: this.statPadH() })

      Divider()
        .vertical(true)
        .strokeWidth(1)
        .color($r('app.color.panel_rule'))
        .height(this.statDividerHeight())

      Column() {
        this.engineStat('实测帧数', this.engineFpsMeasured, true)
      }
      .padding({ left: this.statPadH(), right: 0 })
    }
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  engineTools() {
    Row({ space: this.actionGap() }) {
      this.lineActionButton('重新读取', '↻', 'refresh-engine', 'normal')
      this.lineActionButton('设为不限', '', 'force-unlimited', 'normal')
      this.gpNextLink()
    }
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  schedulerAlertLine() {
    Row({ space: 6 }) {
      Text('!')
        .fontSize(14)
        .fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.panel_red'))
        .lineHeight(this.alertLineHeight())
      Text('「实验帧率调度」已开启，可能造成卡顿；关闭后重新加载即可恢复。')
        .fontSize(this.alertLineSize())
        .fontColor($r('app.color.panel_alert_text'))
        .lineHeight(this.alertLineHeight())
        .layoutWeight(1)
    }
    .width('100%')
    .alignItems(VerticalAlign.Top)
  }

  @Builder
  disableSchedulerButton() {
    Button({ type: ButtonType.Normal, stateEffect: true }) {
      Row({ space: 5 }) {
        Text('↻')
          .fontSize(12)
          .fontColor($r('app.color.panel_on_red'))
        Text('关闭并重新加载')
          .fontSize(this.dangerFontSize())
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.panel_on_red'))
      }
      .alignItems(VerticalAlign.Center)
    }
    .height(this.dangerHeight())
    .padding({ left: 11, right: 11 })
    .backgroundColor($r('app.color.panel_red'))
    .borderRadius(0)
    .accessibilityText('关闭实验帧率调度并重新加载')
    .onClick(() => { this.onDisableScheduler(); })
  }

  @Builder
  engineAlert() {
    if (this.isTiny()) {
      Column() {
        this.schedulerAlertLine()
        Row() {
          this.disableSchedulerButton()
        }
        .width('100%')
        .margin({ top: 8 })
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .margin({ top: this.alertMarginTop() })
      .padding({ left: 10, right: 10, top: this.alertPadV(), bottom: this.alertPadV() })
      .backgroundColor($r('app.color.panel_alert_bg'))
      .border({ width: { left: 3 }, color: $r('app.color.panel_red') })
    } else {
      Row({ space: 12 }) {
        Column() {
          this.schedulerAlertLine()
        }
        .layoutWeight(1)
        this.disableSchedulerButton()
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      .margin({ top: this.alertMarginTop() })
      .padding({ left: 10, right: 10, top: this.alertPadV(), bottom: this.alertPadV() })
      .backgroundColor($r('app.color.panel_alert_bg'))
      .border({ width: { left: 3 }, color: $r('app.color.panel_red') })
    }
  }

  @Builder
  engineEntry() {
    Column() {
      Divider()
        .strokeWidth(1)
        .color($r('app.color.panel_rule'))
        .width('100%')

      Row({ space: this.entryGap() }) {
        this.entryLabel('引擎帧率', 'GP-Next')

        Column() {
          if (this.engineStacked()) {
            Column() {
              this.engineStats()
              Row() {
                this.engineTools()
              }
              .width('100%')
              .margin({ top: 8 })
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
          } else {
            Row() {
              this.engineStats()
              Blank()
              this.engineTools()
            }
            .width('100%')
            .alignItems(VerticalAlign.Top)
          }

          Text('实测来自引擎循环，可能高于屏幕刷新率；是否生效以“实测帧数”为准。')
            .fontSize(this.hintFontSize())
            .fontColor($r('app.color.panel_muted'))
            .lineHeight(this.hintLineHeight())
            .margin({ top: this.engineHintMarginTop() })

          if (this.frameSchedulerOn) {
            this.engineAlert()
          }
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
      }
      .width('100%')
      .alignItems(VerticalAlign.Top)
      .padding({ top: this.entryPadTop(), bottom: this.entryPadBottom() })
    }
    .width('100%')
  }

  // ==================== 条目四：数据备份 ====================

  @Builder
  backupActions() {
    Row({ space: 6 }) {
      this.lineActionButton('导出全部数据', '↓', 'export-storage', 'export')
      this.lineActionButton('导入数据', '↑', 'import-storage', 'import')
    }
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  backupEntry() {
    Column() {
      Divider()
        .strokeWidth(1)
        .color($r('app.color.panel_rule'))
        .width('100%')

      Row({ space: this.entryGap() }) {
        this.entryLabel('数据备份', '存档与模组')

        Column() {
          if (this.isTiny()) {
            Column() {
              Text(this.backupHintText())
                .fontSize(this.backupHintSize())
                .fontColor($r('app.color.panel_muted'))
                .lineHeight(this.backupHintLineHeight())
              Row() {
                this.backupActions()
              }
              .width('100%')
              .margin({ top: 8 })
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
          } else {
            Row({ space: 14 }) {
              Text(this.backupHintText())
                .fontSize(this.backupHintSize())
                .fontColor($r('app.color.panel_muted'))
                .lineHeight(this.backupHintLineHeight())
                .layoutWeight(1)
              this.backupActions()
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)
          }
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
      }
      .width('100%')
      .alignItems(VerticalAlign.Top)
      .padding({ top: this.entryPadTop() })
    }
    .width('100%')
  }

  // ==================== 右账本（独立滚动） ====================

  @Builder
  ledger() {
    List({ space: 0, scroller: this.ledgerScroller }) {
      ListItem() {
        this.screenEntry()
      }

      ListItem() {
        this.refreshEntry()
      }

      ListItem() {
        this.engineEntry()
      }

      ListItem() {
        this.backupEntry()
      }
    }
    .width('100%')
    .height('100%')
    .scrollBar(BarState.Auto)
    .edgeEffect(EdgeEffect.None)
    .cachedCount(4)
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      Stack() {
        Column() {
          this.headerBar()

          Row() {
            this.coverColumn()

            Column() {
              this.ledger()
            }
            .layoutWeight(1)
            .height('100%')
            .padding({ left: this.ledgerPadLeft() })
            .border({ width: { left: 1 }, color: $r('app.color.panel_rule') })
          }
          .width('100%')
          .layoutWeight(1)
          .alignItems(VerticalAlign.Top)
        }
        .width('100%')
        .height('100%')
        .padding({
          top: this.pagePadTop(),
          bottom: this.pagePadBottom(),
          left: this.pagePadH(),
          right: this.pagePadH()
        })
        .alignItems(HorizontalAlign.Start)
      }
      .width(this.panelWidth())
      .height(this.panelHeight())
      .backgroundColor($r('app.color.panel_paper'))
      .border({
        width: { top: PANEL_TOP_RULE, left: 1, right: 1, bottom: 1 },
        color: {
          top: $r('app.color.panel_ink'),
          left: $r('app.color.panel_rule_strong'),
          right: $r('app.color.panel_rule_strong'),
          bottom: $r('app.color.panel_rule_strong')
        }
      })
      .borderRadius(PANEL_RADIUS)
      .clip(true)
      .shadow({ radius: 46, color: $r('app.color.panel_shadow'), offsetX: 0, offsetY: 22 })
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
