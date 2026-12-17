import { PANEL_BODY_FS_COMPACT, PANEL_BODY_FS_NORMAL, PANEL_SMALL_FS } from './SettingsStyle';

/**
 * 设置面板：「关于」分区。
 * 介绍 PvZ2 Gardendless 游戏同人项目、鸿蒙非官方移植与壳层能力；
 * 应用内可展开查看 Gardendless 游戏（GPL-3.0）与 Lucide Icons（ISC/MIT）的完整许可文本。
 */
@Component
export struct SettingsAboutSection {
  @Prop versionName: string = 'unknown';
  @Prop versionCode: number = 0;
  @Prop bundleName: string = '';
  @Prop dataRoot: string = '';
  @Prop lucideLicenseText: string = '';
  @Prop gameLicenseText: string = '';
  @Prop isCompact: boolean = false;
  @State private lucideOpen: boolean = false;
  @State private gameLicenseOpen: boolean = false;

  private bodyFontSize(): number {
    return this.isCompact ? PANEL_BODY_FS_COMPACT : PANEL_BODY_FS_NORMAL;
  }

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
    if (kind === 'agreement') {
      return 'pvzge.com/instructions/Agreement';
    }
    if (kind === 'upstream') {
      return 'github.com/Gzh0821/pvzge_web';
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
        .maxLines(kind === 'root' || kind === 'upstream' || kind === 'agreement' ? 3 : 2)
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

        Text('《PvZ2 Gardendless》（植物大战僵尸 2 无花园重制版）是由《植物大战僵尸 2》爱好者社群自主发起并制作的同人衍生作品，并非 Electronic Arts (EA) 或 PopCap Games 官方开发、授权或发行的产品。本应用是该项目在 HarmonyOS / OpenHarmony 上的非官方移植版本，内置 GP-Next 面板，支持模组导入、存档导出/导入与原生性能读数。')
          .fontSize(this.bodyFontSize())
          .fontColor($r('app.color.panel_text_primary'))
          .lineHeight(this.isCompact ? 18 : 20)

        this.infoRow('游戏项目官网', 'site')
        Divider()
          .strokeWidth(1)
          .color($r('app.color.panel_divider'))
        this.infoRow('用户协议', 'agreement')
        Divider()
          .strokeWidth(1)
          .color($r('app.color.panel_divider'))
        this.infoRow('上游游戏仓库', 'upstream')

        Text('本应用与 Electronic Arts Inc.、PopCap Games 不存在隶属、授权、赞助或背书关系。游戏内美术资源、音乐、音效、角色形象（植物、僵尸等）及相关设计元素的知识产权归 Electronic Arts / PopCap Games 及其他相关权利人所有。游戏素材不在 GPL-3.0 代码许可范围内，未经授权请勿单独分发或销售；建议支持正版《植物大战僵尸 2》系列游戏。')
          .fontSize(PANEL_SMALL_FS)
          .fontColor($r('app.color.panel_text_secondary'))
          .lineHeight(17)
          .margin({ top: 2 })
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

      Column({ space: 6 }) {
        Row({ space: 8 }) {
          Column({ space: 2 }) {
            Text('Gardendless 游戏（Web 构建代码）许可')
              .fontSize(this.isCompact ? 13 : 14)
              .fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.panel_text_primary'))
              .lineHeight(19)
            Text('GNU General Public License v3.0（GPL-3.0）')
              .fontSize(PANEL_SMALL_FS)
              .fontColor($r('app.color.panel_text_secondary'))
              .lineHeight(16)
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)

          Button({ type: ButtonType.Normal, stateEffect: true }) {
            Text(this.gameLicenseOpen ? '收起' : '查看')
              .fontSize(this.isCompact ? 11.5 : 12)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.panel_green_text'))
              .lineHeight(18)
          }
          .height(this.isCompact ? 30 : 32)
          .padding({ left: 10, right: 10 })
          .backgroundColor($r('app.color.panel_control_bg'))
          .border({ width: 1, color: $r('app.color.panel_control_border') })
          .borderRadius(6)
          .accessibilityText(this.gameLicenseOpen ? '收起 Gardendless 游戏许可' : '查看 Gardendless 游戏许可')
          .onClick(() => { this.gameLicenseOpen = !this.gameLicenseOpen; })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        Text('Web 构建代码遵循 GNU General Public License v3.0（GPL-3.0）；其他版本（如 Windows 桌面版等）不在该开源许可范围内，游戏资源权利归原权利人所有。')
          .fontSize(PANEL_SMALL_FS)
          .fontColor($r('app.color.panel_text_secondary'))
          .lineHeight(16)

        Text('Gardendless Web 构建对应源代码见上方「上游游戏仓库」。')
          .fontSize(PANEL_SMALL_FS)
          .fontColor($r('app.color.panel_info_blue'))
          .lineHeight(16)

        Text('依据 GPL-3.0 修改和分发 Web 构建内容时，请保留原版权声明并同样以 GPL-3.0 开源；修改版本必须明确标注为“非官方修改版”，不得使用可能造成官方误导的标识。')
          .fontSize(PANEL_SMALL_FS)
          .fontColor($r('app.color.panel_text_secondary'))
          .lineHeight(16)

        if (this.gameLicenseOpen) {
          Scroll() {
            Text(this.gameLicenseText.length > 0 ? this.gameLicenseText : '许可文本未加载')
              .fontSize(PANEL_SMALL_FS)
              .fontColor($r('app.color.panel_text_secondary'))
              .lineHeight(17)
              .width('100%')
          }
          .width('100%')
          .height(this.isCompact ? 200 : 270)
          .scrollBar(BarState.Auto)
          .edgeEffect(EdgeEffect.None)
          .backgroundColor($r('app.color.panel_control_bg'))
          .border({ width: 1, color: $r('app.color.panel_control_border') })
          .borderRadius(6)
          .padding(10)
          .margin({ top: 4 })
        }
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .padding({ left: 12, right: 12, top: 10, bottom: 10 })
      .backgroundColor($r('app.color.panel_row_bg'))
      .border({ width: 1, color: $r('app.color.panel_control_border') })
      .borderRadius(8)
      .margin({ top: 10 })

      Column({ space: 6 }) {
        Row({ space: 8 }) {
          Column({ space: 2 }) {
            Text('Lucide Icons 图标许可')
              .fontSize(this.isCompact ? 13 : 14)
              .fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.panel_primary'))
              .lineHeight(19)
            Text('Lucide Icons v1.93.0 · ISC License；部分 Feather 衍生图标 · MIT License')
              .fontSize(PANEL_SMALL_FS)
              .fontColor($r('app.color.panel_text_secondary'))
              .lineHeight(16)
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)

          Button({ type: ButtonType.Normal, stateEffect: true }) {
            Text(this.lucideOpen ? '收起' : '查看')
              .fontSize(this.isCompact ? 11.5 : 12)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.panel_green_text'))
              .lineHeight(18)
          }
          .height(this.isCompact ? 30 : 32)
          .padding({ left: 10, right: 10 })
          .backgroundColor($r('app.color.panel_control_bg'))
          .border({ width: 1, color: $r('app.color.panel_control_border') })
          .borderRadius(6)
          .accessibilityText(this.lucideOpen ? '收起 Lucide Icons 许可' : '查看 Lucide Icons 许可')
          .onClick(() => { this.lucideOpen = !this.lucideOpen; })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        Text('来源：github.com/lucide-icons/lucide')
          .fontSize(PANEL_SMALL_FS)
          .fontColor($r('app.color.panel_info_blue'))
          .lineHeight(16)

        if (this.lucideOpen) {
          Scroll() {
            Text(this.lucideLicenseText.length > 0 ? this.lucideLicenseText : '许可文本未加载')
              .fontSize(PANEL_SMALL_FS)
              .fontColor($r('app.color.panel_text_secondary'))
              .lineHeight(17)
              .width('100%')
          }
          .width('100%')
          .height(this.isCompact ? 180 : 230)
          .scrollBar(BarState.Auto)
          .edgeEffect(EdgeEffect.None)
          .backgroundColor($r('app.color.panel_control_bg'))
          .border({ width: 1, color: $r('app.color.panel_control_border') })
          .borderRadius(6)
          .padding(10)
          .margin({ top: 4 })
        }
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .padding({ left: 12, right: 12, top: 10, bottom: 10 })
      .backgroundColor($r('app.color.panel_row_bg'))
      .border({ width: 1, color: $r('app.color.panel_control_border') })
      .borderRadius(8)
      .margin({ top: 10 })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }
}
