import {
  PANEL_BODY_FS_COMPACT, PANEL_BODY_FS_NORMAL, PANEL_SMALL_FS
} from './SettingsStyle';

/** 设置面板：数据备份分区（导出/导入全部存档与模组数据）。只画界面并转发点击。 */
@Component
export struct SettingsBackupSection {
  @Prop backupHint: string = '';
  @Prop backupBusy: boolean = false;
  @Prop isCompact: boolean = false;
  onExportStorage: () => void = () => { };
  onImportStorage: () => void = () => { };

  private bodyFontSize(): number {
    return this.isCompact ? PANEL_BODY_FS_COMPACT : PANEL_BODY_FS_NORMAL;
  }

  private backupDescription(): string {
    return '导出全部存档与模组数据；导入时只替换备份里已有的项目，不影响其他数据。';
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
          .fontSize(this.isCompact ? 13 : 14)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.backupButtonText(kind))
          .lineHeight(19)
      }
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .height(this.isCompact ? 38 : 42)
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

  build() {
    Column() {
      Text(this.backupDescription())
        .fontSize(this.bodyFontSize())
        .fontColor($r('app.color.panel_text_secondary'))
        .lineHeight(this.isCompact ? 18 : 20)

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
}
