import { PANEL_SMALL_FS } from './SettingsStyle';
import {
  CONTROL_MODE_MOUSE, CONTROL_MODE_TOUCH, normalizeControlMode
} from '../../common/ControlMode';

/**
 * 设置面板：操控分区（触摸为主 / 鼠标为主）。
 * 只画界面并转发选择；切换后的保存、脚本路由与负载重启由 ShellSettingsController 负责。
 */
@Component
export struct SettingsControlSection {
  @Prop controlMode: string = CONTROL_MODE_TOUCH;
  @Prop isCompact: boolean = false;
  @Prop wideLayout: boolean = true;
  onPickControlMode: (value: string) => void = (value: string) => { };

  private isOn(value: string): boolean {
    return normalizeControlMode(this.controlMode) === value;
  }

  private pick(value: string): void {
    if (!this.isOn(value)) {
      this.onPickControlMode(value);
    }
  }

  @Builder
  controlOption(value: string, title: string, tag: string, desc1: string, desc2: string) {
    Button({ type: ButtonType.Normal, stateEffect: true }) {
      Row({ space: 9 }) {
        Stack({ alignContent: Alignment.Center }) {
          Text(value === CONTROL_MODE_MOUSE ? '鼠' : '触')
            .fontSize(13)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.isOn(value)
              ? $r('app.color.panel_on_bright_green')
              : $r('app.color.panel_text_secondary'))
            .lineHeight(17)
        }
        .width(28)
        .height(28)
        .backgroundColor(this.isOn(value)
          ? $r('app.color.panel_primary')
          : $r('app.color.panel_control_bg'))
        .border({
          width: 1,
          color: this.isOn(value)
            ? $r('app.color.panel_primary')
            : $r('app.color.panel_control_border')
        })
        .borderRadius(7)

        Column({ space: 3 }) {
          Row({ space: 7 }) {
            Text(title)
              .fontSize(this.isCompact ? 14 : 15)
              .fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.panel_text_primary'))
              .lineHeight(20)
            Text(tag)
              .fontSize(10.5)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.panel_text_secondary'))
              .lineHeight(15)
              .padding({ left: 6, right: 6, top: 1, bottom: 1 })
              .backgroundColor($r('app.color.panel_detail_bg'))
              .border({ width: 1, color: $r('app.color.panel_control_border') })
              .borderRadius(5)
              .maxLines(1)
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)

          Text(desc1)
            .fontSize(PANEL_SMALL_FS)
            .fontColor($r('app.color.panel_text_secondary'))
            .lineHeight(16)
            .maxLines(2)
          Text(desc2)
            .fontSize(PANEL_SMALL_FS)
            .fontColor($r('app.color.panel_text_muted'))
            .lineHeight(16)
            .maxLines(2)
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        if (this.isOn(value)) {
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
      .alignItems(VerticalAlign.Top)
    }
    .width('100%')
    .constraintSize({ minHeight: this.isCompact ? 92 : 104 })
    .padding({ left: 11, right: 9, top: 12, bottom: 12 })
    .backgroundColor(this.isOn(value)
      ? $r('app.color.panel_selected_bg')
      : $r('app.color.panel_control_bg'))
    .border({
      width: 1,
      color: this.isOn(value)
        ? $r('app.color.panel_selected_border')
        : $r('app.color.panel_control_border')
    })
    .borderRadius(8)
    .accessibilityText(title + '，' + desc1 + '；' + desc2 +
      (this.isOn(value) ? '，当前选中' : ''))
    .onClick(() => { this.pick(value); })
  }

  build() {
    Column() {
      if (this.wideLayout) {
        Row({ space: 10 }) {
          Row() {
            this.controlOption(
              CONTROL_MODE_TOUCH,
              '触摸为主',
              '手机 / 平板',
              '从卡槽拖到格子，松手自动种植',
              '单指可滚动设置列表；双指轻点右键或滚动'
            )
          }
          .layoutWeight(1)

          Row() {
            this.controlOption(
              CONTROL_MODE_MOUSE,
              '鼠标为主',
              '鸿蒙 PC / 2in1',
              '纯原版桌面脚本，保留按下触发与原版冷却',
              '保留拖动扫阳光等桌面鼠标习惯'
            )
          }
          .layoutWeight(1)
        }
        .width('100%')
        .alignItems(VerticalAlign.Top)
      } else {
        Column({ space: 8 }) {
          this.controlOption(
            CONTROL_MODE_TOUCH,
            '触摸为主',
            '手机 / 平板',
            '从卡槽拖到格子，松手自动种植',
            '单指可滚动设置列表；双指轻点右键或滚动'
          )
          this.controlOption(
            CONTROL_MODE_MOUSE,
            '鼠标为主',
            '鸿蒙 PC / 2in1',
            '纯原版桌面脚本，保留按下触发与原版冷却',
            '保留拖动扫阳光等桌面鼠标习惯'
          )
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
      }

      Text('触摸为主在原版桌面脚本上做最小移动端改造；鼠标为主使用纯原版桌面脚本。')
        .fontSize(PANEL_SMALL_FS)
        .fontColor($r('app.color.panel_text_secondary'))
        .lineHeight(17)
        .margin({ top: 10 })

      Row({ space: 7 }) {
        Image($r('app.media.ic_warning'))
          .width(14)
          .height(14)
          .objectFit(ImageFit.Contain)
        Text('选择后会立即重启当前游戏负载并生效，无需重启应用；正在进行的关卡会重新载入，请留意未保存进度。')
          .fontSize(PANEL_SMALL_FS)
          .fontColor($r('app.color.panel_warn_orange'))
          .lineHeight(17)
          .layoutWeight(1)
      }
      .width('100%')
      .alignItems(VerticalAlign.Top)
      .padding({ left: 9, right: 9, top: 7, bottom: 7 })
      .backgroundColor($r('app.color.panel_warn_bg'))
      .border({ width: 1, color: $r('app.color.panel_warn_border') })
      .borderRadius(7)
      .margin({ top: 8 })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }
}
