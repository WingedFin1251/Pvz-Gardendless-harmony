import {
  PANEL_BODY_FS_COMPACT, PANEL_BODY_FS_NORMAL, PANEL_SMALL_FS
} from './SettingsStyle';

/** 设置面板：引擎帧率分区（帧率上限、实验调度、实测帧数、操作与调度告警）。只画界面并转发点击。 */
@Component
export struct SettingsEngineSection {
  @Prop engineFrameRate: string = '—';
  @Prop inGameFrameRate: string = '—';
  @Prop engineFpsMeasured: string = '—';
  @Prop schedulerFrameRate: string = '已关闭';
  @Prop frameSchedulerOn: boolean = false;
  @Prop isCompact: boolean = false;
  onRefreshEngine: () => void = () => { };
  onForceUnlimited: () => void = () => { };
  onOpenGpNext: () => void = () => { };
  onDisableScheduler: () => void = () => { };

  private engineStatColor(index: number): ResourceColor {
    if (index === 1) {
      return this.frameSchedulerOn ? $r('app.color.panel_warn_orange') : $r('app.color.panel_green_text');
    }
    if (index === 2) {
      return $r('app.color.panel_green_text');
    }
    return $r('app.color.panel_text_primary');
  }

  /** 在 @Builder 内按 index 读取当前 @Prop，避免动态文本按值传参导致不刷新。 */
  private engineStatValue(index: number): string {
    if (index === 0) {
      return this.engineFrameRate;
    }
    if (index === 1) {
      return this.schedulerFrameRate;
    }
    return this.engineFpsMeasured;
  }

  private bodyFontSize(): number {
    return this.isCompact ? PANEL_BODY_FS_COMPACT : PANEL_BODY_FS_NORMAL;
  }

  private handleAction(action: string): void {
    if (action === 'refresh-engine') {
      this.onRefreshEngine();
    } else if (action === 'force-unlimited') {
      this.onForceUnlimited();
    }
  }

  @Builder
  engineStat(index: number, label: string) {
    Column({ space: 3 }) {
      Text(label)
        .fontSize(PANEL_SMALL_FS)
        .fontColor($r('app.color.panel_text_muted'))
        .lineHeight(16)
      Text(this.engineStatValue(index))
        .fontSize(this.isCompact ? 15 : 17)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.engineStatColor(index))
        .lineHeight(this.isCompact ? 21 : 24)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .layoutWeight(1)
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  engineAction(label: string, action: string) {
    Button({ type: ButtonType.Normal, stateEffect: true }) {
      Text(label)
        .fontSize(this.isCompact ? 12 : 12.5)
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.panel_text_primary'))
        .lineHeight(18)
    }
    .height(this.isCompact ? 32 : 34)
    .padding({ left: 10, right: 10 })
    .backgroundColor($r('app.color.panel_control_bg'))
    .border({ width: 1, color: $r('app.color.panel_control_border') })
    .borderRadius(6)
    .onClick(() => { this.handleAction(action); })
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
          .fontSize(this.isCompact ? 11.5 : 12)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.panel_danger_text'))
          .lineHeight(18)
      }
      .alignItems(VerticalAlign.Center)
    }
    .height(this.isCompact ? 30 : 32)
    .padding({ left: 10, right: 10 })
    .backgroundColor($r('app.color.panel_danger_bg'))
    .border({ width: 1, color: $r('app.color.panel_danger_border') })
    .borderRadius(6)
    .accessibilityText('关闭实验帧率调度并重新加载')
    .onClick(() => { this.onDisableScheduler(); })
  }

  build() {
    Column() {
      Row() {
        this.engineStat(0, '引擎上限')
        Divider()
          .vertical(true)
          .strokeWidth(1)
          .height(this.isCompact ? 28 : 32)
          .color($r('app.color.panel_divider'))
        this.engineStat(1, '实验调度')
        Divider()
          .vertical(true)
          .strokeWidth(1)
          .height(this.isCompact ? 28 : 32)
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
        this.engineAction('↻ 重新读取', 'refresh-engine')
        this.engineAction('设为不限', 'force-unlimited')
        Blank()
        Button({ type: ButtonType.Normal, stateEffect: true }) {
          Text('打开 GP-Next 设置 ↗')
            .fontSize(this.isCompact ? 11.5 : 12)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.panel_info_blue'))
            .lineHeight(18)
        }
        .height(this.isCompact ? 32 : 34)
        .padding({ left: 2, right: 2 })
        .backgroundColor(Color.Transparent)
        .onClick(() => { this.onOpenGpNext(); })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      .margin({ top: this.isCompact ? 9 : 11 })

      Text('“引擎上限”读取引擎实际值 cc.game.frameRate，实测帧数来自引擎循环。')
        .fontSize(this.bodyFontSize())
        .fontColor($r('app.color.panel_text_secondary'))
        .lineHeight(this.isCompact ? 18 : 20)
        .margin({ top: 9 })

      Text('游戏内「最大帧率」：' + this.inGameFrameRate
        + '。GP-Next 没有单独的普通帧率设置（仅「实验帧率调度」开启时使用实验帧率）；游戏内设置会直接改写引擎上限，「设为不限」会同步修改它。')
        .fontSize(this.bodyFontSize())
        .fontColor($r('app.color.panel_text_secondary'))
        .lineHeight(this.isCompact ? 18 : 20)
        .margin({ top: 4 })

      if (this.frameSchedulerOn) {
        Column({ space: 6 }) {
          Row({ space: 6 }) {
            Image($r('app.media.ic_warning'))
              .width(16)
              .height(16)
              .objectFit(ImageFit.Contain)
            Text('实验帧率调度已开启')
              .fontSize(this.isCompact ? 13 : 13.5)
              .fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.panel_warn_orange'))
              .lineHeight(19)
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)

          Text('可能造成卡顿；关闭后重新加载即可恢复。')
            .fontSize(this.bodyFontSize())
            .fontColor($r('app.color.panel_text_primary'))
            .lineHeight(this.isCompact ? 18 : 20)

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
}
