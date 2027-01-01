import { PANEL_SMALL_FS } from './SettingsStyle';

/**
 * 设置面板：「关于」分区。
 * 只展示游戏项目、应用版本、包名与数据目录等必要信息。
 */
@Component
export struct SettingsAboutSection {
  @Prop versionName: string = 'unknown';
  @Prop versionCode: number = 0;
  @Prop bundleName: string = '';
  @Prop dataRoot: string = '';
  @Prop isCompact: boolean = false;

  private versionLabel(): string {
    return this.versionCode > 0 ? `${this.versionName} (${this.versionCode})` : this.versionName;
  }

  private aboutValue(kind: string): string {
    if (kind === 'version') {
      return this.versionLabel();
    }
    if (kind === 'bundle') {
      return this.bundleName.length > 0 ? this.bundleName : '—';
    }
    if (kind === 'root') {
      return this.dataRoot.length > 0 ? this.dataRoot : '—';
    }
    if (kind === 'site') {
      return 'pvzge.com';
    }
    if (kind === 'upstream') {
      return 'github.com/leogp4343/gp-next-leoremake';
    }
    return '';
  }

  @Builder
  infoRow(label: string, kind: string) {
    Row({ space: 10 }) {
      Text(label)
        .width(86)
        .fontSize(PANEL_SMALL_FS)
        .fontColor($r('app.color.panel_text_muted'))
        .lineHeight(17)
      Text(this.aboutValue(kind))
        .layoutWeight(1)
        .fontSize(this.isCompact ? 12 : 13)
        .fontColor($r('app.color.panel_text_primary'))
        .lineHeight(18)
        .maxLines(kind === 'root' || kind === 'upstream' ? 3 : 2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .width('100%')
    .alignItems(VerticalAlign.Top)
    .padding({ top: 7, bottom: 7 })
  }

  build() {
    Column() {
      Row({ space: 12 }) {
        Image($r('app.media.startIcon'))
          .width(this.isCompact ? 44 : 50)
          .height(this.isCompact ? 44 : 50)
          .objectFit(ImageFit.Cover)
          .borderRadius(this.isCompact ? 9 : 11)
          .border({ width: 1, color: $r('app.color.panel_control_border') })

        Column({ space: 2 }) {
          Text('Gardendless')
            .fontSize(this.isCompact ? 19 : 21)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.panel_title'))
            .lineHeight(this.isCompact ? 24 : 27)
          Text('PvZ2 Gardendless 鸿蒙非官方移植')
            .fontSize(this.isCompact ? 12 : 13)
            .fontColor($r('app.color.panel_text_secondary'))
            .lineHeight(18)
          Text(`版本 ${this.versionLabel()}`)
            .fontSize(PANEL_SMALL_FS)
            .fontColor($r('app.color.panel_info_blue'))
            .lineHeight(17)
            .margin({ top: 2 })
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      .padding({ left: 14, right: 14, top: 12, bottom: 12 })
      .backgroundColor($r('app.color.panel_row_bg'))
      .border({ width: 1, color: $r('app.color.panel_control_border') })
      .borderRadius(8)

      Column({ space: 6 }) {
        Text('游戏项目')
          .fontSize(this.isCompact ? 14 : 15)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.panel_text_primary'))
          .lineHeight(20)

        Text('《PvZ2 Gardendless》是由来自 bilibili 的南Garden及其团队制作的《植物大战僵尸 2》同人重制项目，本应用为其 HarmonyOS / OpenHarmony 非官方移植。与 EA、宝开（PopCap）无关。')
          .fontSize(PANEL_SMALL_FS)
          .fontColor($r('app.color.panel_text_secondary'))
          .lineHeight(18)

        this.infoRow('游戏项目官网', 'site')
        Divider()
          .strokeWidth(1)
          .color($r('app.color.panel_divider'))
        this.infoRow('上游游戏仓库', 'upstream')
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .padding({ left: 12, right: 12, top: 10, bottom: 10 })
      .backgroundColor($r('app.color.panel_row_bg'))
      .border({ width: 1, color: $r('app.color.panel_control_border') })
      .borderRadius(8)
      .margin({ top: 10 })

      Column() {
        this.infoRow('应用版本', 'version')
        Divider()
          .strokeWidth(1)
          .color($r('app.color.panel_divider'))
        this.infoRow('应用包名', 'bundle')
        Divider()
          .strokeWidth(1)
          .color($r('app.color.panel_divider'))
        this.infoRow('数据目录', 'root')
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .padding({ left: 12, right: 12, top: 4, bottom: 4 })
      .backgroundColor($r('app.color.panel_row_bg'))
      .border({ width: 1, color: $r('app.color.panel_control_border') })
      .borderRadius(8)
      .margin({ top: 10 })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }
}
