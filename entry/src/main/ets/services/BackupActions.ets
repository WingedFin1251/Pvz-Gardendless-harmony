import { BusinessError } from '@kit.BasicServicesKit';
import { StorageBackup, StorageBackupDeps } from './StorageBackup';

export interface BackupActionCallbacks {
  setBusy: (busy: boolean) => void;
  setHint: (hint: string) => void;
  notify: (message: string, duration: number) => void;
}

/**
 * A6 数据备份的交互编排：busy/hint 文案、结果提示与异常处理都在这里；
 * 页面只提供 StorageBackupDeps 和状态回调，StorageBackup 仍负责真正的序列化与落盘。
 */
export class BackupActions {
  private readonly deps: StorageBackupDeps;
  private readonly callbacks: BackupActionCallbacks;
  private busy: boolean = false;

  constructor(deps: StorageBackupDeps, callbacks: BackupActionCallbacks) {
    this.deps = deps;
    this.callbacks = callbacks;
  }

  /** 导出当前全部 localStorage 到用户选择的位置（手动求全，含所有键） */
  async exportAll(): Promise<void> {
    if (this.busy) {
      return;
    }
    this.busy = true;
    this.callbacks.setBusy(true);
    this.callbacks.setHint('正在收集数据…');
    try {
      const result = await StorageBackup.exportAll(this.deps);
      this.callbacks.setHint(result.message);
      // 导出目标是用户文档区（应用沙箱之外），宿主机 hdc 读不到；日志是可靠的排查手段。
      console.info(`[A6] 导出${result.ok ? '成功' : '未完成'}: ${result.message}`);
      this.callbacks.notify(result.message, 6000);
    } catch (err) {
      const error = err as BusinessError;
      console.error(`导出失败: code=${error.code}, message=${error.message}`);
      this.callbacks.setHint('导出失败：' + error.message);
      this.callbacks.notify('导出失败：' + error.message, 6000);
    } finally {
      this.busy = false;
      this.callbacks.setBusy(false);
    }
  }

  /** 从备份文件导入（只覆盖、从不删除；导入前自动备份当前状态） */
  async importFromFile(): Promise<void> {
    if (this.busy) {
      return;
    }
    this.busy = true;
    this.callbacks.setBusy(true);
    this.callbacks.setHint('正在选择备份文件…');
    try {
      const result = await StorageBackup.importFromFile(this.deps);
      this.callbacks.setHint(result.message);
      console.info(`[A6] 导入${result.ok ? '成功' : '未完成'}: ${result.message}`);
      this.callbacks.notify(result.message, 8000);
    } catch (err) {
      const error = err as BusinessError;
      console.error(`导入失败: code=${error.code}, message=${error.message}`);
      this.callbacks.setHint('导入失败：' + error.message);
      this.callbacks.notify('导入失败：' + error.message, 8000);
    } finally {
      this.busy = false;
      this.callbacks.setBusy(false);
    }
  }
}
