import {
  PANEL_BODY_FS_COMPACT, PANEL_BODY_FS_NORMAL, PANEL_SMALL_FS
} from './SettingsStyle';

/** 设置面板：期望刷新率分区（指标、状态、档位与屏幕档位说明）。只画界面并转发点击。 */
@Component
export struct SettingsRefreshSection {
  @Prop currentRefresh: number = 0;
  @Prop expectedRefresh: string = '120';
  @Prop expectedLabel: string = '120 Hz';
  @Prop refreshStateTitle: string = '系统未接受';
  @Prop refreshStateDetail: string = '';
  @Prop refreshStateTone: string = 'bad';
  @Prop supportedText: string = '';
  @Prop isCompact: boolean = false;
  onPickRefresh: (value: string) => void = () => { };

  private isRateOptionOn(value: string): boolean {
    return this.expectedRefresh === value;
  }

  private selectRefresh(value: string): void {
    if (this.expectedRefresh !== value) {
      this.onPickRefresh(value);
    }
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

  private bodyFontSize(): number {
    return this.isCompact ? PANEL_BODY_FS_COMPACT : PANEL_BODY_FS_NORMAL;
  }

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
            .fontSize(this.isCompact ? 32 : 38)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.panel_text_primary'))
            .lineHeight(this.isCompact ? 36 : 42)
          Text('Hz')
            .fontSize(12)
            .fontColor($r('app.color.panel_text_muted'))
            .lineHeight(18)
            .margin({ bottom: this.isCompact ? 3 : 5 })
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
          .fontSize(this.isCompact ? 20 : 24)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.panel_green_text'))
          .lineHeight(this.isCompact ? 24 : 30)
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
          .fontSize(this.isCompact ? 14 : 15)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.refreshStateColor())
          .lineHeight(this.isCompact ? 19 : 21)
      }
      .alignItems(VerticalAlign.Center)

      Text(this.refreshDetailText())
        .fontSize(this.bodyFontSize())
        .fontColor($r('app.color.panel_text_primary'))
        .lineHeight(this.isCompact ? 18 : 20)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .margin({ top: 10 })
  }

  @Builder
  rateOption(value: string, label: string) {
    Button({ type: ButtonType.Normal, stateEffect: true }) {
      Text(label)
        .fontSize(this.isCompact ? 13 : 14)
        .fontWeight(this.isRateOptionOn(value) ? FontWeight.Bold : FontWeight.Medium)
        .fontColor(this.isRateOptionOn(value)
          ? $r('app.color.panel_text_primary')
          : $r('app.color.panel_text_secondary'))
        .lineHeight(20)
    }
    .layoutWeight(1)
    .height(this.isCompact ? 36 : 40)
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

  build() {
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
      .margin({ top: this.isCompact ? 10 : 12 })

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
}
