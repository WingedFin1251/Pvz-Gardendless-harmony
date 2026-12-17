import {
  PANEL_BODY_FS_COMPACT, PANEL_BODY_FS_NORMAL, PANEL_SMALL_FS
} from './SettingsStyle';
import { AppStorageItem, formatStorageBytes } from '../../services/files/AppStorageService';

/**
 * 设置面板：存储管理分区。
 * 展示应用 gp-next 各分类占用，允许清理导入缓存 / 导出缓存 / 运行日志（需二次确认）；
 * 已安装模组、数据包、补丁、存档备份只展示，不提供清理入口。
 */
@Component
export struct SettingsStorageSection {
  @Prop totalBytes: number = 0;
  @Prop items: AppStorageItem[] = [];
  @Prop errorText: string = '';
  @Prop pendingClearKind: string = '';
  @Prop message: string = '';
  @Prop isCompact: boolean = false;
  onRequestClear: (kind: string) => void = (kind: string) => { };
  onConfirmClear: () => void = () => { };
  onCancelClear: () => void = () => { };
  onRefresh: () => void = () => { };

  private bodyFontSize(): number {
    return this.isCompact ? PANEL_BODY_FS_COMPACT : PANEL_BODY_FS_NORMAL;
  }

  private pendingItemLabel(): string {
    for (let i = 0; i < this.items.length; i++) {
      if (this.items[i].kind === this.pendingClearKind) {
        return this.items[i].label;
      }
    }
    return '缓存';
  }

  private pendingItemBytes(): number {
    for (let i = 0; i < this.items.length; i++) {
      if (this.items[i].kind === this.pendingClearKind) {
        return this.items[i].bytes;
      }
    }
    return 0;
  }

  private pendingExplanation(): string {
    if (this.pendingClearKind === 'incoming') {
      return '只删除 .incoming 中由文件选择器复制进来的暂存副本，已安装模组不受影响。';
    }
    if (this.pendingClearKind === 'exports') {
      return '只删除应用内 exports 里的导出副本，已保存到系统位置的原文件不受影响。';
    }
    if (this.pendingClearKind === 'logs') {
      return '删除 logs 中的运行日志，之后需要时会重新生成。';
    }
    return '此操作不可撤销。';
  }

  @Builder
  storageRow(item: AppStorageItem) {
    Row({ space: 8 }) {
      Column({ space: 2 }) {
        Row({ space: 6 }) {
          Text(item.label)
            .fontSize(this.isCompact ? 13 : 14)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.panel_text_primary'))
            .lineHeight(19)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(item.clearable ? '可清理' : '用户数据')
            .fontSize(10)
            .fontWeight(FontWeight.Medium)
            .fontColor(item.clearable
              ? $r('app.color.panel_green_text')
              : $r('app.color.panel_text_muted'))
            .lineHeight(14)
        }
        .alignItems(VerticalAlign.Center)

        Text(item.clearable ? '缓存副本，可按需清理' : '仅查看，不参与清理')
          .fontSize(PANEL_SMALL_FS)
          .fontColor($r('app.color.panel_text_secondary'))
          .lineHeight(16)
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      Text(formatStorageBytes(item.bytes))
        .fontSize(this.isCompact ? 12.5 : 13.5)
        .fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.panel_text_primary'))
        .lineHeight(19)
        .maxLines(1)

      if (item.clearable) {
        Button({ type: ButtonType.Normal, stateEffect: true }) {
          Text('清理')
            .fontSize(this.isCompact ? 11.5 : 12)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.panel_danger_text'))
            .lineHeight(18)
        }
        .height(this.isCompact ? 28 : 30)
        .padding({ left: 10, right: 10 })
        .backgroundColor($r('app.color.panel_danger_bg'))
        .border({ width: 1, color: $r('app.color.panel_danger_border') })
        .borderRadius(6)
        .enabled(item.bytes > 0 && this.pendingClearKind.length === 0)
        .opacity(item.bytes > 0 && this.pendingClearKind.length === 0 ? 1 : 0.4)
        .accessibilityText('清理' + item.label)
        .onClick(() => {
          this.onRequestClear(item.kind);
        })
      }
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
    .padding({ left: 12, right: 10, top: 8, bottom: 8 })
    .backgroundColor($r('app.color.panel_row_bg'))
    .border({
      width: 1,
      color: item.clearable
        ? $r('app.color.panel_control_border')
        : $r('app.color.panel_divider')
    })
    .borderRadius(8)
  }

  build() {
    Column() {
      Column({ space: 4 }) {
        Row({ space: 8 }) {
          Column({ space: 2 }) {
            Text('应用数据总占用')
              .fontSize(PANEL_SMALL_FS)
              .fontColor($r('app.color.panel_text_muted'))
              .lineHeight(16)
            Text(formatStorageBytes(this.totalBytes))
              .fontSize(this.isCompact ? 26 : 30)
              .fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.panel_green_text'))
              .lineHeight(this.isCompact ? 31 : 36)
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)

          Button({ type: ButtonType.Normal, stateEffect: true }) {
            Text('↻ 刷新')
              .fontSize(this.isCompact ? 11.5 : 12)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.panel_green_text'))
              .lineHeight(18)
          }
          .height(this.isCompact ? 32 : 34)
          .padding({ left: 10, right: 10 })
          .backgroundColor($r('app.color.panel_control_bg'))
          .border({ width: 1, color: $r('app.color.panel_control_border') })
          .borderRadius(6)
          .accessibilityText('刷新存储占用')
          .onClick(() => { this.onRefresh(); })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        Text('gp-next 目录 · 含导入/导出缓存、运行日志与已保存的用户数据')
          .fontSize(PANEL_SMALL_FS)
          .fontColor($r('app.color.panel_text_secondary'))
          .lineHeight(17)
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .padding({ left: 14, right: 14, top: 11, bottom: 11 })
      .backgroundColor($r('app.color.panel_row_bg'))
      .border({ width: 1, color: $r('app.color.panel_control_border') })
      .borderRadius(8)

      if (this.errorText.length > 0) {
        Column({ space: 4 }) {
          Row({ space: 6 }) {
            Image($r('app.media.ic_warning'))
              .width(16)
              .height(16)
              .objectFit(ImageFit.Contain)
            Text('读取存储占用失败')
              .fontSize(this.isCompact ? 13 : 13.5)
              .fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.panel_warn_orange'))
              .lineHeight(19)
          }
          .alignItems(VerticalAlign.Center)

          Text(this.errorText)
            .fontSize(this.bodyFontSize())
            .fontColor($r('app.color.panel_text_primary'))
            .lineHeight(this.isCompact ? 18 : 20)
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        .padding({ left: 12, right: 12, top: 10, bottom: 10 })
        .backgroundColor($r('app.color.panel_warn_bg'))
        .border({ width: 1, color: $r('app.color.panel_warn_border') })
        .borderRadius(8)
        .margin({ top: 10 })
      }

      if (this.pendingClearKind.length > 0) {
        Column({ space: 6 }) {
          Text(`确认清理「${this.pendingItemLabel()}」？`)
            .fontSize(this.isCompact ? 13 : 13.5)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.panel_warn_orange'))
            .lineHeight(19)

          Text(`将释放 ${formatStorageBytes(this.pendingItemBytes())}。${this.pendingExplanation()}`)
            .fontSize(this.bodyFontSize())
            .fontColor($r('app.color.panel_text_primary'))
            .lineHeight(this.isCompact ? 18 : 20)

          Row({ space: 8 }) {
            Blank()
            Button({ type: ButtonType.Normal, stateEffect: true }) {
              Text('取消')
                .fontSize(this.isCompact ? 12 : 12.5)
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.panel_text_primary'))
                .lineHeight(18)
            }
            .height(this.isCompact ? 30 : 32)
            .padding({ left: 12, right: 12 })
            .backgroundColor($r('app.color.panel_control_bg'))
            .border({ width: 1, color: $r('app.color.panel_control_border') })
            .borderRadius(6)
            .onClick(() => { this.onCancelClear(); })

            Button({ type: ButtonType.Normal, stateEffect: true }) {
              Text('确认清理')
                .fontSize(this.isCompact ? 12 : 12.5)
                .fontWeight(FontWeight.Bold)
                .fontColor($r('app.color.panel_danger_text'))
                .lineHeight(18)
            }
            .height(this.isCompact ? 30 : 32)
            .padding({ left: 12, right: 12 })
            .backgroundColor($r('app.color.panel_danger_bg'))
            .border({ width: 1, color: $r('app.color.panel_danger_border') })
            .borderRadius(6)
            .accessibilityText('确认清理缓存')
            .onClick(() => { this.onConfirmClear(); })
          }
          .width('100%')
          .margin({ top: 2 })
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        .padding({ left: 12, right: 12, top: 10, bottom: 10 })
        .backgroundColor($r('app.color.panel_warn_bg'))
        .border({ width: 1, color: $r('app.color.panel_warn_border') })
        .borderRadius(8)
        .margin({ top: 10 })
      }

      if (this.message.length > 0) {
        Text(this.message)
          .fontSize(PANEL_SMALL_FS)
          .fontColor($r('app.color.panel_info_blue'))
          .lineHeight(17)
          .margin({ top: 9 })
      }

      Column({ space: 6 }) {
        ForEach(this.items, (item: AppStorageItem) => {
          this.storageRow(item);
        }, (item: AppStorageItem) =>
          item.kind + '|' + item.bytes + '|' + (item.clearable ? 'c' : 'u'))
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .margin({ top: 10 })

      Text('清理只删除应用内的缓存副本，不会删除已安装模组、数据包、补丁、存档或备份。')
        .fontSize(PANEL_SMALL_FS)
        .fontColor($r('app.color.panel_info_blue'))
        .lineHeight(17)
        .margin({ top: 9 })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }
}
