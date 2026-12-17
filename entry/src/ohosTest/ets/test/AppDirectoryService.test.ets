import { describe, it, expect } from '@ohos/hypium';
import { fileIo as fs } from '@kit.CoreFileKit';
import { abilityDelegatorRegistry } from '@kit.TestKit';
import {
  AppDirectoryListing, AppDirectoryService
} from '../../../main/ets/services/files/AppDirectoryService';
import {
  AppDirectoryController, AppDirectoryViewState, emptyAppDirectoryView
} from '../../../main/ets/services/files/AppDirectoryController';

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
  return `${context.cacheDir}/app-directory-test-${tag}-${Date.now()}`;
}

/** 应用目录只读服务与查看控制器测试（临时目录位于 cacheDir）。 */
export default function appDirectoryServiceTest() {
  describe('AppDirectoryService', () => {
    it('lists_directories_first_and_rejects_escaping_paths', 0, () => {
      const root: string = tempRoot('listing');
      try {
        ensureDir(`${root}/alpha`);
        ensureDir(`${root}/beta`);
        writeText(`${root}/alpha/nested.txt`, 'hi');
        writeText(`${root}/root.txt`, 'hello');
        const service = new AppDirectoryService(root);

        const listing: AppDirectoryListing = service.listDirectory('');
        expect(listing.path).assertEqual('');
        expect(listing.error).assertEqual('');
        expect(listing.entries.length).assertEqual(3);
        expect(listing.entries[0].name).assertEqual('alpha');
        expect(listing.entries[0].isDirectory).assertTrue();
        expect(listing.entries[0].itemCount).assertEqual(1);
        expect(listing.entries[1].name).assertEqual('beta');
        expect(listing.entries[1].isDirectory).assertTrue();
        expect(listing.entries[1].itemCount).assertEqual(0);
        expect(listing.entries[2].name).assertEqual('root.txt');
        expect(listing.entries[2].isDirectory).assertFalse();
        expect(listing.entries[2].size).assertEqual(5);
        expect(listing.entries[2].relativePath).assertEqual('root.txt');

        const alpha: AppDirectoryListing = service.listDirectory('alpha');
        expect(alpha.path).assertEqual('alpha');
        expect(alpha.entries.length).assertEqual(1);
        expect(alpha.entries[0].relativePath).assertEqual('alpha/nested.txt');
        expect(alpha.entries[0].size).assertEqual(2);

        const invalid: AppDirectoryListing = service.listDirectory('../');
        expect(invalid.error.length > 0).assertTrue();
        expect(invalid.entries.length).assertEqual(0);
        const traversal: AppDirectoryListing = service.listDirectory('alpha/..');
        expect(traversal.error.length > 0).assertTrue();
        const missing: AppDirectoryListing = service.listDirectory('missing');
        expect(missing.error.length > 0).assertTrue();
      } finally {
        removeTree(root);
      }
    });

    it('controller_navigates_up_and_refreshes_directory_changes', 0, () => {
      const root: string = tempRoot('controller');
      try {
        ensureDir(`${root}/folder`);
        writeText(`${root}/folder/a.txt`, 'abc');
        let state: AppDirectoryViewState = emptyAppDirectoryView();
        const controller = new AppDirectoryController(new AppDirectoryService(root),
          (next: AppDirectoryViewState): void => {
            state = next;
          });

        controller.refresh();
        expect(state.path).assertEqual('');
        expect(state.entries.length).assertEqual(1);
        expect(state.entries[0].isDirectory).assertTrue();
        expect(state.canGoUp).assertFalse();

        controller.openDirectory('folder');
        expect(state.path).assertEqual('folder');
        expect(state.entries.length).assertEqual(1);
        expect(state.entries[0].name).assertEqual('a.txt');
        expect(state.canGoUp).assertTrue();

        writeText(`${root}/folder/b.txt`, 'bb');
        controller.refresh();
        expect(state.entries.length).assertEqual(2);

        controller.goUp();
        expect(state.path).assertEqual('');
        expect(state.entries.length).assertEqual(1);
        expect(state.canGoUp).assertFalse();

        controller.openDirectory('not-a-dir');
        expect(state.error.length > 0).assertTrue();
        expect(state.canGoUp).assertTrue();
        controller.goUp();
        expect(state.path).assertEqual('');
        expect(state.error).assertEqual('');
      } finally {
        removeTree(root);
      }
    });
  });
}
