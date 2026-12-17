import { describe, it, expect } from '@ohos/hypium';
import { fileIo as fs } from '@kit.CoreFileKit';
import { abilityDelegatorRegistry } from '@kit.TestKit';
import {
  AppStorageClearResult, AppStorageItem, AppStorageReport, AppStorageService
} from '../../../main/ets/services/files/AppStorageService';
import {
  AppStorageController, AppStorageViewState, emptyAppStorageView
} from '../../../main/ets/services/files/AppStorageController';

function ensureDir(path: string): void {
  try {
    if (!fs.accessSync(path)) {
      fs.mkdirSync(path, true);
    }
  } catch (err) {
    console.error(`创建测试目录失败: ${path}`, err);
  }
}

function writeText(path: string, text: string): void {
  try {
    const file = fs.openSync(path, fs.OpenMode.CREATE | fs.OpenMode.READ_WRITE | fs.OpenMode.TRUNC);
    fs.writeSync(file.fd, text);
    fs.closeSync(file);
  } catch (err) {
    console.error(`写入测试文件失败: ${path}`, err);
  }
}

function removeTree(path: string): void {
  try {
    if (!fs.accessSync(path)) {
      return;
    }
    const stat = fs.lstatSync(path);
    if (stat.isDirectory()) {
      const names: string[] = fs.listFileSync(path);
      for (let i = 0; i < names.length; i++) {
        removeTree(`${path}/${names[i]}`);
      }
      fs.rmdirSync(path);
    } else {
      fs.unlinkSync(path);
    }
  } catch (err) {
    // 清理失败不影响断言结果；临时目录位于 cacheDir
  }
}

function tempRoot(tag: string): string {
  const context = abilityDelegatorRegistry.getAbilityDelegator().getAppContext();
  return `${context.cacheDir}/app-storage-test-${tag}-${Date.now()}`;
}

function prepareFixture(root: string): void {
  ensureDir(`${root}/.incoming/sub`);
  ensureDir(`${root}/exports`);
  ensureDir(`${root}/logs`);
  ensureDir(`${root}/installed`);
  ensureDir(`${root}/packs`);
  ensureDir(`${root}/patches`);
  ensureDir(`${root}/save-backups`);
  writeText(`${root}/.incoming/a.txt`, '12345');
  writeText(`${root}/.incoming/sub/b.txt`, '123');
  writeText(`${root}/exports/out.txt`, '1234');
  writeText(`${root}/logs/bridge.log`, '12');
  writeText(`${root}/installed/main.js`, '123456');
  writeText(`${root}/packs/pack.json`, '1');
  writeText(`${root}/patches/patch.json`, '2');
  writeText(`${root}/save-backups/save.json`, '12');
  writeText(`${root}/settings.json`, 'ab');
}

function bytesOf(items: AppStorageItem[], kind: string): number {
  for (let i = 0; i < items.length; i++) {
    if (items[i].kind === kind) {
      return items[i].bytes;
    }
  }
  return -1;
}

function clearableOf(items: AppStorageItem[], kind: string): boolean {
  for (let i = 0; i < items.length; i++) {
    if (items[i].kind === kind) {
      return items[i].clearable;
    }
  }
  return false;
}

/** 应用存储占用统计与白名单缓存清理测试（临时目录位于 cacheDir）。 */
export default function appStorageServiceTest() {
  describe('AppStorageService', () => {
    it('measures_all_storage_categories', 0, () => {
      const root: string = tempRoot('measure');
      try {
        prepareFixture(root);
        const service = new AppStorageService(root);
        const report: AppStorageReport = service.measure();
        expect(report.error).assertEqual('');
        expect(report.totalBytes).assertEqual(26);
        expect(report.items.length).assertEqual(8);
        expect(bytesOf(report.items, 'incoming')).assertEqual(8);
        expect(bytesOf(report.items, 'exports')).assertEqual(4);
        expect(bytesOf(report.items, 'logs')).assertEqual(2);
        expect(bytesOf(report.items, 'installed')).assertEqual(6);
        expect(bytesOf(report.items, 'packs')).assertEqual(1);
        expect(bytesOf(report.items, 'patches')).assertEqual(1);
        expect(bytesOf(report.items, 'saveBackups')).assertEqual(2);
        expect(bytesOf(report.items, 'other')).assertEqual(2);
        expect(clearableOf(report.items, 'incoming')).assertTrue();
        expect(clearableOf(report.items, 'exports')).assertTrue();
        expect(clearableOf(report.items, 'logs')).assertTrue();
        expect(clearableOf(report.items, 'installed')).assertFalse();
        expect(clearableOf(report.items, 'packs')).assertFalse();
        expect(clearableOf(report.items, 'patches')).assertFalse();
        expect(clearableOf(report.items, 'saveBackups')).assertFalse();
        expect(clearableOf(report.items, 'other')).assertFalse();
      } finally {
        removeTree(root);
      }
    });

    it('clears_only_whitelisted_cache_directories', 0, () => {
      const root: string = tempRoot('clear');
      try {
        prepareFixture(root);
        const service = new AppStorageService(root);

        const incomingClear: AppStorageClearResult = service.clearCache('incoming');
        expect(incomingClear.ok).assertTrue();
        expect(incomingClear.freedBytes).assertEqual(8);
        expect(fs.accessSync(`${root}/.incoming`)).assertTrue();
        expect(fs.listFileSync(`${root}/.incoming`).length).assertEqual(0);
        expect(fs.accessSync(`${root}/installed/main.js`)).assertTrue();

        const installedClear: AppStorageClearResult = service.clearCache('installed');
        expect(installedClear.ok).assertFalse();
        expect(installedClear.error.length > 0).assertTrue();
        expect(fs.accessSync(`${root}/installed/main.js`)).assertTrue();

        const exportsClear: AppStorageClearResult = service.clearCache('exports');
        expect(exportsClear.ok).assertTrue();
        expect(exportsClear.freedBytes).assertEqual(4);
        expect(fs.listFileSync(`${root}/exports`).length).assertEqual(0);

        const logsClear: AppStorageClearResult = service.clearCache('logs');
        expect(logsClear.ok).assertTrue();
        expect(logsClear.freedBytes).assertEqual(2);
        expect(fs.accessSync(`${root}/packs/pack.json`)).assertTrue();
        expect(fs.accessSync(`${root}/save-backups/save.json`)).assertTrue();

        const unknownClear: AppStorageClearResult = service.clearCache('../');
        expect(unknownClear.ok).assertFalse();
        expect(unknownClear.freedBytes).assertEqual(0);
      } finally {
        removeTree(root);
      }
    });

    it('controller_confirms_cancels_and_reports_freed_bytes', 0, () => {
      const root: string = tempRoot('controller');
      try {
        ensureDir(`${root}/.incoming`);
        ensureDir(`${root}/installed`);
        writeText(`${root}/.incoming/a.txt`, '12345');
        writeText(`${root}/installed/main.js`, '123');
        let state: AppStorageViewState = emptyAppStorageView();
        const controller = new AppStorageController(new AppStorageService(root),
          (next: AppStorageViewState): void => {
            state = next;
          });

        controller.refresh();
        expect(state.totalBytes).assertEqual(8);
        expect(bytesOf(state.items, 'incoming')).assertEqual(5);

        controller.requestClear('installed');
        expect(state.pendingClearKind).assertEqual('');
        controller.requestClear('incoming');
        expect(state.pendingClearKind).assertEqual('incoming');
        expect(fs.accessSync(`${root}/.incoming/a.txt`)).assertTrue();

        controller.cancelClear();
        expect(state.pendingClearKind).assertEqual('');
        expect(fs.accessSync(`${root}/.incoming/a.txt`)).assertTrue();

        controller.requestClear('incoming');
        controller.confirmClear();
        expect(state.pendingClearKind).assertEqual('');
        expect(state.message).assertContain('已清理');
        expect(state.message).assertContain('5 B');
        expect(bytesOf(state.items, 'incoming')).assertEqual(0);
        expect(state.totalBytes).assertEqual(3);
        expect(fs.accessSync(`${root}/.incoming/a.txt`)).assertFalse();
        expect(fs.accessSync(`${root}/installed/main.js`)).assertTrue();
      } finally {
        removeTree(root);
      }
    });
  });
}
