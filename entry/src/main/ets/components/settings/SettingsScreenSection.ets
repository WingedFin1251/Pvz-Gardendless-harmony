import { PANEL_BODY_FS_COMPACT, PANEL_BODY_FS_NORMAL } from './SettingsStyle';

/** 设置面板：画面分区（铺满 / 留边选择）。只画界面并转发点击，不持有业务状态。 */
@Component
export struct SettingsScreenSection {
  @Prop isFillScreen: boolean = true;
  @Prop pcStartFullscreen: boolean = false;
  @Prop showPcFullscreenOption: boolean = false;
  @Prop isCompact: boolean = false;
  @Prop wideLayout: boolean = true;
  onToggleFill: () => void = () => { };
  onTogglePcStartFullscreen: () => void = () => { };

  private isScreenOptionOn(value: string): boolean {
    if (value === 'fill') {
      return this.isFillScreen;
    }
    return !this.isFillScreen;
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

  private bodyFontSize(): number {
    return this.isCompact ? PANEL_BODY_FS_COMPACT : PANEL_BODY_FS_NORMAL;
  }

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
            .fontSize(this.isCompact ? 14 : 15)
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
    .height(this.isCompact ? 50 : 58)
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

  build() {
    Column() {
      if (this.wideLayout) {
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
        .lineHeight(this.isCompact ? 18 : 20)
        .margin({ top: 10 })

      if (this.showPcFullscreenOption) {
        Row({ space: 10 }) {
          Column({ space: 2 }) {
            Text('启动时全屏')
              .fontSize(this.isCompact ? 14 : 15)
              .fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.panel_text_primary'))
              .lineHeight(20)
            Text('在鸿蒙 PC 或平板电脑模式下，启动时进入全屏；关闭则普通最大化。')
              .fontSize(11)
              .fontColor($r('app.color.panel_text_secondary'))
              .lineHeight(16)
              .maxLines(2)
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)

          Toggle({ type: ToggleType.Switch, isOn: this.pcStartFullscreen })
            .selectedColor($r('app.color.panel_primary'))
            .accessibilityText('启动时全屏')
            .onChange((isOn: boolean) => {
              if (isOn !== this.pcStartFullscreen) {
                this.onTogglePcStartFullscreen();
              }
            })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
        .padding({ left: 10, right: 10, top: 10, bottom: 10 })
        .backgroundColor($r('app.color.panel_row_bg'))
        .border({ width: 1, color: $r('app.color.panel_control_border') })
        .borderRadius(8)
        .margin({ top: 10 })
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }
}
