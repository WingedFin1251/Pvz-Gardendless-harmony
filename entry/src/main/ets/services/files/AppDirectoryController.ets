import {
  AppDirectoryEntry, AppDirectoryListing, AppDirectoryService, AppFilePreview
} from './AppDirectoryService';

/** 应用目录查看器的 UI 状态镜像；页面收到完整快照后写入 @State。 */
export interface AppDirectoryViewState {
  path: string;
  entries: AppDirectoryEntry[];
  error: string;
  canGoUp: boolean;
  truncated: boolean;
  preview: AppFilePreview | null;
}

/** 空状态（首次打开前）。 */
export function emptyAppDirectoryView(): AppDirectoryViewState {
  return { path: '', entries: [], error: '', canGoUp: false, truncated: false, preview: null };
}

/**
 * 应用目录查看控制器：持有当前相对路径并驱动只读列目录。
 * 只暴露浏览/返回上一级/刷新；不提供删除、重命名或写入入口。
 */
export class AppDirectoryController {
  private readonly service: AppDirectoryService;
  private readonly applyState: (state: AppDirectoryViewState) => void;
  private currentPath: string = '';
  private currentEntries: AppDirectoryEntry[] = [];
  private currentError: string = '';
  private currentTruncated: boolean = false;
  private currentPreview: AppFilePreview | null = null;
  private generation: number = 0;

  constructor(service: AppDirectoryService, applyState: (state: AppDirectoryViewState) => void) {
    this.service = service;
    this.applyState = applyState;
  }

  private parentPath(relativePath: string): string {
    if (relativePath.length === 0) {
      return '';
    }
    const slash: number = relativePath.lastIndexOf('/');
    return slash < 0 ? '' : relativePath.substring(0, slash);
  }

  private showDirectory(relativePath: string): void {
    this.generation++;
    const listing: AppDirectoryListing = this.service.listDirectory(relativePath);
    this.currentPath = listing.path;
    this.currentEntries = listing.entries;
    this.currentError = listing.error;
    this.currentTruncated = listing.truncated;
    this.currentPreview = null;
    this.emitCurrent();
  }

  private emitCurrent(): void {
    this.applyState({
      path: this.currentPath,
      entries: this.currentEntries,
      error: this.currentError,
      canGoUp: this.currentPath.length > 0,
      truncated: this.currentTruncated,
      preview: this.currentPreview
    });
  }

  /** 重新读取当前目录。 */
  refresh(): void {
    this.showDirectory(this.currentPath);
  }

  /** 进入一个文件夹（relativePath 来自服务返回的条目）；调用方保证是文件夹。 */
  openDirectory(relativePath: string): void {
    this.showDirectory(relativePath);
  }

  /** 返回上一级；在根目录时无操作。 */
  goUp(): void {
    if (this.currentPath.length === 0) {
      return;
    }
    this.showDirectory(this.parentPath(this.currentPath));
  }

  /** 只读打开文件预览；仅展示最近一次点击的文件。 */
  async openFile(relativePath: string): Promise<void> {
    this.generation++;
    const requestGeneration: number = this.generation;
    const preview: AppFilePreview = await this.service.readFilePreview(relativePath);
    if (requestGeneration !== this.generation) {
      if (preview.image !== null) {
        try {
          await preview.image.release();
        } catch (err) {
          console.warn(`释放过期预览图片失败: ${String(err)}`);
        }
      }
      return;
    }
    this.currentPreview = preview;
    this.emitCurrent();
  }

  /** 关闭文件预览，回到当前目录列表。 */
  closePreview(): void {
    if (this.currentPreview === null) {
      return;
    }
    this.currentPreview = null;
    this.emitCurrent();
  }
}
