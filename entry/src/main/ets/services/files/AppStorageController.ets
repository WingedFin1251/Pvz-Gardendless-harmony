import {
  AppStorageClearResult, AppStorageItem, AppStorageReport, AppStorageService, formatStorageBytes
} from './AppStorageService';

/** 存储管理界面的状态快照。 */
export interface AppStorageViewState {
  totalBytes: number;
  items: AppStorageItem[];
  error: string;
  pendingClearKind: string;
  message: string;
}

export function emptyAppStorageView(): AppStorageViewState {
  return {
    totalBytes: 0,
    items: [],
    error: '',
    pendingClearKind: '',
    message: ''
  };
}

/**
 * 存储管理控制器：刷新占用统计、发起/确认/取消缓存清理。
 * 清理前必须经过 requestClear → confirmClear 两步；只允许服务白名单中的缓存类别。
 */
export class AppStorageController {
  private readonly service: AppStorageService;
  private readonly applyState: (state: AppStorageViewState) => void;
  private totalBytes: number = 0;
  private items: AppStorageItem[] = [];
  private error: string = '';
  private pendingClearKind: string = '';
  private message: string = '';

  constructor(service: AppStorageService, applyState: (state: AppStorageViewState) => void) {
    this.service = service;
    this.applyState = applyState;
  }

  private emit(): void {
    this.applyState({
      totalBytes: this.totalBytes,
      items: this.items,
      error: this.error,
      pendingClearKind: this.pendingClearKind,
      message: this.message
    });
  }

  private reload(): void {
    const report: AppStorageReport = this.service.measure();
    this.totalBytes = report.totalBytes;
    this.items = report.items;
    this.error = report.error;
  }

  /** 重新统计占用，并取消未确认的清理提示。 */
  refresh(): void {
    this.pendingClearKind = '';
    this.message = '';
    this.reload();
    this.emit();
  }

  /** 第一步：请求清理某个可清理类别（进入确认状态，不删除任何文件）。 */
  requestClear(kind: string): void {
    if (!this.service.isClearable(kind)) {
      return;
    }
    let allowed: boolean = false;
    for (const item of this.items) {
      if (item.kind === kind) {
        allowed = item.clearable && item.bytes > 0;
        break;
      }
    }
    if (!allowed) {
      return;
    }
    this.pendingClearKind = kind;
    this.message = '';
    this.emit();
  }

  /** 取消待确认的清理。 */
  cancelClear(): void {
    if (this.pendingClearKind.length === 0) {
      return;
    }
    this.pendingClearKind = '';
    this.emit();
  }

  /** 第二步：执行确认清理，重新统计并给出结果提示。 */
  confirmClear(): void {
    if (this.pendingClearKind.length === 0) {
      return;
    }
    const kind: string = this.pendingClearKind;
    const result: AppStorageClearResult = this.service.clearCache(kind);
    this.pendingClearKind = '';
    this.reload();
    if (result.ok) {
      this.message = `已清理「${result.label}」，释放 ${formatStorageBytes(result.freedBytes)}`;
    } else {
      this.message = `清理「${result.label}」失败：${result.error}`;
    }
    this.emit();
  }
}
