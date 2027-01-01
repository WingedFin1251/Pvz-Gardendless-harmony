import { PANEL_BODY_FS_COMPACT, PANEL_BODY_FS_NORMAL } from './SettingsStyle';
import {
  normalizeScreenMode, SCREEN_MODE_FIT, SCREEN_MODE_RAW, SCREEN_MODE_STRETCH
} from '../../common/ScreenMode';

/** 设置面板：画面分区（不处理 / 留边 / 强制拉伸选择）。只画界面并转发点击，不持有业务状态。 */
@Component
export struct SettingsScreenSection {
  @Prop screenMode: string = SCREEN_MODE_FIT;
  @Prop pcStartFullscreen: boolean = false;
  @Prop showPcFullscreenOption: boolean = false;
  @Prop renderResolution: string = '100';
  @Prop isCompact: boolean = false;
  @Prop wideLayout: boolean = true;
  onPickScreenMode: (value: string) => void = (value: string) => { };
  onTogglePcStartFullscreen: () => void = () => { };
  onPickRenderResolution: (value: string) => void = (value: string) => { };

  private isScreenOptionOn(value: string): boolean {
    return normalizeScreenMode(this.screenMode) === normalizeScreenMode(value);
  }

  private selectScreen(value: string): void {
    const next: string = normalizeScreenMode(value);
    if (normalizeScreenMode(this.screenMode) !== next) {
      this.onPickScreenMode(next);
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
            .width(value === SCREEN_MODE_FIT ? 26 : '100%')
            .height(18)
            .backgroundColor(this.isScreenOptionOn(value)
              ? $r('app.color.panel_primary')
              : $r('app.color.panel_text_muted'))
            .borderRadius(1)
        }
        .width(32)
        .height(18)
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

  @Builder
  resolutionOption(value: string, label: string) {
    Button({ type: ButtonType.Normal, stateEffect: true }) {
      Text(label)
        .fontSize(this.isCompact ? 13 : 14)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.renderResolution === value
          ? $r('app.color.panel_text_primary')
          : $r('app.color.panel_text_secondary'))
        .lineHeight(20)
    }
    .layoutWeight(1)
    .height(this.isCompact ? 34 : 38)
    .backgroundColor(this.renderResolution === value
      ? $r('app.color.panel_selected_bg')
      : $r('app.color.panel_control_bg'))
    .border({
      width: 1,
      color: this.renderResolution === value
        ? $r('app.color.panel_selected_border')
        : $r('app.color.panel_control_border')
    })
    .borderRadius(6)
    .accessibilityText('渲染分辨率 ' + label + (this.renderResolution === value ? '，当前选中' : ''))
    .onClick(() => {
      if (this.renderResolution !== value) {
        this.onPickRenderResolution(value);
      }
    })
  }

  build() {
    Column() {
      if (this.wideLayout) {
        Row({ space: 10 }) {
          Row() {
            this.screenOption(SCREEN_MODE_RAW, '铺满', '按高度铺满，窄窗裁边')
          }
          .layoutWeight(1)

          Row() {
            this.screenOption(SCREEN_MODE_FIT, '留边', '按比例保留黑边')
          }
          .layoutWeight(1)

          Row() {
            this.screenOption(SCREEN_MODE_STRETCH, '强制拉伸', '拉伸铺满，可能变形')
          }
          .layoutWeight(1)
        }
        .width('100%')
        .alignItems(VerticalAlign.Top)
      } else {
        Column({ space: 8 }) {
          this.screenOption(SCREEN_MODE_RAW, '铺满', '按高度铺满，窄窗裁边')
          this.screenOption(SCREEN_MODE_FIT, '留边', '按比例保留黑边')
          this.screenOption(SCREEN_MODE_STRETCH, '强制拉伸', '拉伸铺满，可能变形')
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
      }

      Text('铺满：保持 16:10 设计高度铺满窗口，宽屏展示更多横向画面，窄于 16:10 时裁切左右两侧；留边：按 3:2–19:10 比例完整显示，多余部分留黑边；强制拉伸：先按 16:10–19:10 的完整画面铺满，再拉伸到窗口，可能变形。')
        .fontSize(this.bodyFontSize())
        .fontColor($r('app.color.panel_text_secondary'))
        .lineHeight(this.isCompact ? 18 : 20)
        .margin({ top: 10 })

      Column({ space: 6 }) {
        Row() {
          Text('渲染分辨率')
            .fontSize(this.isCompact ? 14 : 15)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.panel_text_primary'))
            .lineHeight(20)
          Blank()
          Text(this.renderResolution + '%')
            .fontSize(this.isCompact ? 13 : 14)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.panel_primary'))
            .lineHeight(20)
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        Text('降低渲染分辨率可减少 GPU 与显存占用，画面会更柔；仅调整游戏画面，不影响设置界面。切换后会自动重启游戏负载。')
          .fontSize(11)
          .fontColor($r('app.color.panel_text_secondary'))
          .lineHeight(16)
          .maxLines(3)

        Row({ space: 8 }) {
          this.resolutionOption('100', '100%')
          this.resolutionOption('75', '75%')
          this.resolutionOption('50', '50%')
        }
        .width('100%')
        .margin({ top: 2 })
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .padding({ left: 12, right: 12, top: 10, bottom: 10 })
      .backgroundColor($r('app.color.panel_row_bg'))
      .border({ width: 1, color: $r('app.color.panel_control_border') })
      .borderRadius(8)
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
