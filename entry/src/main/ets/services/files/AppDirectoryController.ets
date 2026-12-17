import { AppDirectoryEntry, AppDirectoryListing, AppDirectoryService } from './AppDirectoryService';

/** 应用目录查看器的 UI 状态镜像；页面收到完整快照后写入 @State。 */
export interface AppDirectoryViewState {
  path: string;
  entries: AppDirectoryEntry[];
  error: string;
  canGoUp: boolean;
  truncated: boolean;
}

/** 空状态（首次打开前）。 */
export function emptyAppDirectoryView(): AppDirectoryViewState {
  return { path: '', entries: [], error: '', canGoUp: false, truncated: false };
}

/**
 * 应用目录查看控制器：持有当前相对路径并驱动只读列目录。
 * 只暴露浏览/返回上一级/刷新；不提供删除、重命名或写入入口。
 */
export class AppDirectoryController {
  private readonly service: AppDirectoryService;
  private readonly applyState: (state: AppDirectoryViewState) => void;
  private currentPath: string = '';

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
    const listing: AppDirectoryListing = this.service.listDirectory(relativePath);
    this.currentPath = listing.path;
    this.applyState({
      path: listing.path,
      entries: listing.entries,
      error: listing.error,
      canGoUp: listing.path.length > 0,
      truncated: listing.truncated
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
}
