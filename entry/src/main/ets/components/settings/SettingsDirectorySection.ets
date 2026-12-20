import {
  PANEL_BODY_FS_COMPACT, PANEL_BODY_FS_NORMAL, PANEL_SMALL_FS
} from './SettingsStyle';
import { AppDirectoryEntry, AppFilePreview } from '../../services/files/AppDirectoryService';
import { image } from '@kit.ImageKit';

/**
 * 设置面板：应用目录分区（只读查看 gp-next 数据目录）。
 * 支持点开文件夹、返回上一级、刷新，以及点击文件在应用内只读预览文本/图片。
 * 不提供删除、重命名、编辑或写入入口。
 */
@Component
export struct SettingsDirectorySection {
  @Prop relativePath: string = '';
  @Prop entries: AppDirectoryEntry[] = [];
  @Prop errorText: string = '';
  @Prop canGoUp: boolean = false;
  @Prop truncated: boolean = false;
  @Prop preview: AppFilePreview | null = null;
  @Prop isCompact: boolean = false;
  onOpenDirectory: (relativePath: string) => void = (relativePath: string) => { };
  onOpenFile: (relativePath: string) => void = (relativePath: string) => { };
  onClosePreview: () => void = () => { };
  onGoUp: () => void = () => { };
  onRefresh: () => void = () => { };

  private bodyFontSize(): number {
    return this.isCompact ? PANEL_BODY_FS_COMPACT : PANEL_BODY_FS_NORMAL;
  }

  private pathLabel(): string {
    return this.relativePath.length === 0 ? 'gp-next' : `gp-next/${this.relativePath}`;
  }

  private humanSize(bytes: number): string {
    if (bytes >= 1024 * 1024) {
      return `${(bytes / (1024 * 1024)).toFixed(1)} MB`;
    }
    if (bytes >= 1024) {
      return `${(bytes / 1024).toFixed(1)} KB`;
    }
    return `${bytes} B`;
  }

  private entryDetail(item: AppDirectoryEntry): string {
    if (item.isDirectory) {
      return `文件夹 · ${item.itemCount} 项`;
    }
    return `文件 · ${this.humanSize(item.size)}`;
  }

  private fileExtension(name: string): string {
    const dot: number = name.lastIndexOf('.');
    if (dot <= 0 || dot >= name.length - 1) {
      return '';
    }
    return name.substring(dot + 1).toLowerCase();
  }

  private iconFor(item: AppDirectoryEntry): Resource {
    if (item.isDirectory) {
      return $r('app.media.ic_folder');
    }
    const ext: string = this.fileExtension(item.name);
    if (ext === 'json' || ext === 'json5') {
      return $r('app.media.ic_file_json');
    }
    if (ext === 'js' || ext === 'mjs' || ext === 'cjs' || ext === 'ts' || ext === 'tsx' || ext === 'jsx'
      || ext === 'html' || ext === 'htm' || ext === 'css' || ext === 'vue' || ext === 'py' || ext === 'sh'
      || ext === 'java' || ext === 'kt' || ext === 'c' || ext === 'h' || ext === 'cpp' || ext === 'ps1'
      || ext === 'bat') {
      return $r('app.media.ic_file_code');
    }
    if (ext === 'zip' || ext === 'rar' || ext === '7z' || ext === 'tar' || ext === 'gz' || ext === 'tgz'
      || ext === 'bz2' || ext === 'xz') {
      return $r('app.media.ic_file_archive');
    }
    if (ext === 'txt' || ext === 'md' || ext === 'log' || ext === 'ini' || ext === 'conf' || ext === 'cfg'
      || ext === 'xml' || ext === 'yaml' || ext === 'yml' || ext === 'toml' || ext === 'csv') {
      return $r('app.media.ic_file_text');
    }
    if (ext === 'png' || ext === 'jpg' || ext === 'jpeg' || ext === 'gif' || ext === 'webp' || ext === 'bmp'
      || ext === 'svg' || ext === 'ico') {
      return $r('app.media.ic_file_image');
    }
    if (ext === 'mp3' || ext === 'wav' || ext === 'ogg' || ext === 'm4a' || ext === 'flac' || ext === 'aac') {
      return $r('app.media.ic_file_audio');
    }
    if (ext === 'mp4' || ext === 'mov' || ext === 'mkv' || ext === 'avi' || ext === 'webm' || ext === 'm4v') {
      return $r('app.media.ic_file_video');
    }
    return $r('app.media.ic_file_generic');
  }

  private previewKindLabel(kind: string): string {
    if (kind === 'text') {
      return '文本';
    }
    if (kind === 'image') {
      return '图片';
    }
    if (kind === 'binary') {
      return '文件信息';
    }
    return '无法预览';
  }

  private previewSubtitle(preview: AppFilePreview): string {
    return `${this.previewKindLabel(preview.kind)} · ${this.humanSize(preview.size)} · gp-next/${preview.relativePath}`;
  }

  @Builder
  previewView(preview: AppFilePreview) {
    Row({ space: 7 }) {
      Button({ type: ButtonType.Normal, stateEffect: true }) {
        Text('← 返回目录')
          .fontSize(this.isCompact ? 11.5 : 12)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.panel_text_primary'))
          .lineHeight(18)
      }
      .height(this.isCompact ? 32 : 34)
      .padding({ left: 10, right: 10 })
      .backgroundColor($r('app.color.panel_control_bg'))
      .border({ width: 1, color: $r('app.color.panel_control_border') })
      .borderRadius(6)
      .accessibilityText('返回目录')
      .onClick(() => { this.onClosePreview(); })

      Column({ space: 2 }) {
        Text(preview.name)
          .fontSize(this.isCompact ? 13 : 14)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.panel_text_primary'))
          .lineHeight(19)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(this.previewSubtitle(preview))
          .fontSize(PANEL_SMALL_FS)
          .fontColor($r('app.color.panel_text_secondary'))
          .lineHeight(16)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)

    if (preview.kind === 'text') {
      if (preview.truncated) {
        Text(`文件较大（共 ${this.humanSize(preview.size)}），仅显示前 1 MB。`)
          .fontSize(PANEL_SMALL_FS)
          .fontColor($r('app.color.panel_warn_orange'))
          .lineHeight(17)
          .margin({ top: 9 })
      }
      Scroll() {
        Text(preview.text.length > 0 ? preview.text : '（空文件）')
          .fontSize(this.isCompact ? 11.5 : 12)
          .fontColor($r('app.color.panel_text_primary'))
          .lineHeight(17)
          .width('100%')
          .copyOption(CopyOptions.LocalDevice)
      }
      .width('100%')
      .height(this.isCompact ? 290 : 360)
      .scrollBar(BarState.Auto)
      .edgeEffect(EdgeEffect.None)
      .backgroundColor($r('app.color.panel_control_bg'))
      .border({ width: 1, color: $r('app.color.panel_control_border') })
      .borderRadius(8)
      .padding(10)
      .margin({ top: 9 })

      Text('只读预览 · 长按文本可选择并复制')
        .fontSize(PANEL_SMALL_FS)
        .fontColor($r('app.color.panel_info_blue'))
        .lineHeight(17)
        .margin({ top: 8 })
    } else if (preview.kind === 'image' && preview.image !== null) {
      Image(preview.image as image.PixelMap)
        .width('100%')
        .height(this.isCompact ? 240 : 320)
        .objectFit(ImageFit.Contain)
        .backgroundColor($r('app.color.panel_control_bg'))
        .border({ width: 1, color: $r('app.color.panel_control_border') })
        .borderRadius(8)
        .margin({ top: 9 })
      Text('图片只读预览 · 已按最大 1600px 边长缩放')
        .fontSize(PANEL_SMALL_FS)
        .fontColor($r('app.color.panel_info_blue'))
        .lineHeight(17)
        .margin({ top: 8 })
    } else {
      Column({ space: 6 }) {
        Image(preview.kind === 'error'
          ? $r('app.media.ic_warning')
          : $r('app.media.ic_file_generic'))
          .width(24)
          .height(24)
          .objectFit(ImageFit.Contain)
        Text(preview.message.length > 0 ? preview.message : '此文件暂不支持应用内预览。')
          .fontSize(this.bodyFontSize())
          .fontColor(preview.kind === 'error'
            ? $r('app.color.panel_warn_orange')
            : $r('app.color.panel_text_primary'))
          .lineHeight(this.isCompact ? 18 : 20)
        Text(`文件大小：${this.humanSize(preview.size)}`)
          .fontSize(PANEL_SMALL_FS)
          .fontColor($r('app.color.panel_text_secondary'))
          .lineHeight(17)
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .padding({ left: 12, right: 12, top: 12, bottom: 12 })
      .backgroundColor($r('app.color.panel_control_bg'))
      .border({ width: 1, color: $r('app.color.panel_control_border') })
      .borderRadius(8)
      .margin({ top: 9 })
    }
  }

  @Builder
  entryRow(item: AppDirectoryEntry) {
    Button({ type: ButtonType.Normal, stateEffect: true }) {
      Row({ space: 9 }) {
        Stack({ alignContent: Alignment.Center }) {
          Image(this.iconFor(item))
            .width(this.isCompact ? 17 : 19)
            .height(this.isCompact ? 17 : 19)
            .objectFit(ImageFit.Contain)
        }
        .width(32)
        .height(32)
        .backgroundColor(item.isDirectory
          ? $r('app.color.panel_info_blue_deep')
          : $r('app.color.panel_control_bg'))
        .border({
          width: 1,
          color: item.isDirectory
            ? $r('app.color.panel_control_border')
            : $r('app.color.panel_divider')
        })
        .borderRadius(7)

        Column({ space: 2 }) {
          Text(item.name)
            .fontSize(this.isCompact ? 13 : 14)
            .fontWeight(item.isDirectory ? FontWeight.Bold : FontWeight.Medium)
            .fontColor($r('app.color.panel_text_primary'))
            .lineHeight(19)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(this.entryDetail(item))
            .fontSize(PANEL_SMALL_FS)
            .fontColor($r('app.color.panel_text_secondary'))
            .lineHeight(16)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        if (item.isDirectory) {
          Text('›')
            .fontSize(18)
            .fontColor($r('app.color.panel_text_muted'))
            .lineHeight(20)
        } else {
          Text('查看 ›')
            .fontSize(PANEL_SMALL_FS)
            .fontColor($r('app.color.panel_text_muted'))
            .lineHeight(17)
        }
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .height(this.isCompact ? 46 : 52)
    .padding({ left: 10, right: 10 })
    .backgroundColor($r('app.color.panel_row_bg'))
    .border({
      width: 1,
      color: $r('app.color.panel_control_border')
    })
    .borderRadius(7)
    .accessibilityText(item.name + '，' + this.entryDetail(item) +
      (item.isDirectory ? '，点击打开' : '，点击预览'))
    .onClick(() => {
      if (item.isDirectory) {
        this.onOpenDirectory(item.relativePath);
      } else {
        this.onOpenFile(item.relativePath);
      }
    })
  }

  @Builder
  directoryView() {
    Row({ space: 7 }) {
      Button({ type: ButtonType.Normal, stateEffect: true }) {
        Text('← 上一级')
          .fontSize(this.isCompact ? 11.5 : 12)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.panel_text_primary'))
          .lineHeight(18)
      }
      .height(this.isCompact ? 32 : 34)
      .padding({ left: 10, right: 10 })
      .backgroundColor($r('app.color.panel_control_bg'))
      .border({ width: 1, color: $r('app.color.panel_control_border') })
      .borderRadius(6)
      .enabled(this.canGoUp)
      .opacity(this.canGoUp ? 1 : 0.45)
      .accessibilityText('返回上一级文件夹')
      .onClick(() => { this.onGoUp(); })

      Text(this.pathLabel())
        .layoutWeight(1)
        .fontSize(this.isCompact ? 11.5 : 12)
        .fontColor($r('app.color.panel_text_secondary'))
        .lineHeight(18)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .margin({ left: 2, right: 2 })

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
      .accessibilityText('刷新当前目录')
      .onClick(() => { this.onRefresh(); })
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)

    Text(this.truncated
      ? '条目较多，仅显示前 200 项。'
      : '只读查看：点击文件夹进入，点击文件预览；不支持删除、重命名或编辑。')
      .fontSize(PANEL_SMALL_FS)
      .fontColor(this.truncated
        ? $r('app.color.panel_warn_orange')
        : $r('app.color.panel_info_blue'))
      .lineHeight(17)
      .margin({ top: 9 })

    if (this.errorText.length > 0) {
      Column({ space: 5 }) {
        Row({ space: 6 }) {
          Image($r('app.media.ic_warning'))
            .width(16)
            .height(16)
            .objectFit(ImageFit.Contain)
          Text('目录读取失败')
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
    } else if (this.entries.length === 0) {
      Text('当前目录为空')
        .fontSize(this.bodyFontSize())
        .fontColor($r('app.color.panel_text_secondary'))
        .lineHeight(this.isCompact ? 18 : 20)
        .margin({ top: 10 })
    } else {
      Column({ space: 6 }) {
        ForEach(this.entries, (item: AppDirectoryEntry) => {
          this.entryRow(item);
        }, (item: AppDirectoryEntry) =>
          item.relativePath + '|' + (item.isDirectory ? 'd' + item.itemCount : 'f' + item.size))
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .margin({ top: 10 })
    }
  }

  build() {
    Column() {
      if (this.preview !== null) {
        this.previewView(this.preview);
      } else {
        this.directoryView();
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }
}
