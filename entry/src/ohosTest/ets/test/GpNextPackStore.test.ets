import { describe, it, expect } from '@ohos/hypium';
import { fileIo as fs } from '@kit.CoreFileKit';
import { abilityDelegatorRegistry } from '@kit.TestKit';
import { GpNextFsService } from '../../../main/ets/services/gpnext/GpNextFsService';
import { GpNextPackStore } from '../../../main/ets/services/gpnext/GpNextPackStore';
import { GpNextPathGuard } from '../../../main/ets/services/gpnext/GpNextPathGuard';
import {
  GpNextCaptureResult, GpNextLocalPackEntry, GpNextPackFile, GpNextPackIndexEnvelope, GpNextSourceRef
} from '../../../main/ets/services/gpnext/GpNextTypes';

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
    // 测试清理失败不影响断言结果；临时目录位于 cacheDir
  }
}

function testBaseDir(tag: string): string {
  const context = abilityDelegatorRegistry.getAbilityDelegator().getAppContext();
  return `${context.cacheDir}/gpnext-pack-test-${tag}-${Date.now()}`;
}

function base64Of(files: GpNextPackFile[], path: string): string {
  for (let i = 0; i < files.length; i++) {
    if (files[i].path === path) {
      return files[i].base64;
    }
  }
  return '';
}

/** GpNextPackStore 设备侧测试：只操作 cacheDir 下的临时目录。 */
export default function gpNextPackStoreTest() {
  describe('GpNextPackStore', () => {
    it('installs_pack_and_reads_index_top_level_and_nested_file', 0, () => {
      const guard = new GpNextPathGuard(testBaseDir('io'));
      const fsService = new GpNextFsService(guard);
      fsService.ensureBaseDirs();
      const logs: string[] = [];
      const store = new GpNextPackStore(guard, fsService, (line: string): void => {
        logs.push(line);
      });
      const files: GpNextPackFile[] = [
        { path: 'a.txt', base64: 'aGVsbG8=' },
        { path: 'nested/b.bin', base64: 'AQID' }
      ];
      store.installPack('digestA', files);

      const env: GpNextPackIndexEnvelope | null = store.readPackageIndex('digestA');
      expect(env !== null).assertTrue();
      const envelope = env as GpNextPackIndexEnvelope;
      expect(envelope.index.digest).assertEqual('digestA');
      expect(envelope.index.files.length).assertEqual(2);
      expect(envelope.eager.length).assertEqual(0);
      let nestedLength = -1;
      for (let i = 0; i < envelope.index.files.length; i++) {
        if (envelope.index.files[i].path === 'nested/b.bin') {
          nestedLength = envelope.index.files[i].length;
        }
      }
      expect(nestedLength).assertEqual(3);

      const installed: GpNextPackFile[] | null = store.readInstalledPack('digestA');
      expect(installed !== null).assertTrue();
      const top = installed as GpNextPackFile[];
      expect(top.length).assertEqual(1);
      expect(top[0].path).assertEqual('a.txt');
      expect(top[0].base64).assertEqual('aGVsbG8=');
      const nested: Uint8Array = store.readPackageFile('digestA', 'nested/b.bin');
      expect(nested.byteLength).assertEqual(3);
      expect(nested[0]).assertEqual(1);
      expect(nested[2]).assertEqual(3);
      expect(logs.length > 0).assertTrue();
      expect(store.readPackageIndex('missing') === null).assertTrue();
      expect(store.readInstalledPack('missing') === null).assertTrue();
      removeTree(guard.getBaseDir());
    });

    it('captures_local_directory_file_and_rejects_escape', 0, () => {
      const guard = new GpNextPathGuard(testBaseDir('capture'));
      const fsService = new GpNextFsService(guard);
      fsService.ensureBaseDirs();
      const logs: string[] = [];
      const store = new GpNextPackStore(guard, fsService, (line: string): void => {
        logs.push(line);
      });
      const localDir = `${guard.getRoot()}/packs/local1`;
      fsService.ensureDir(`${localDir}/sub`);
      fsService.writeBytesAtomic(`${localDir}/a.txt`, new Uint8Array([104, 101, 108, 108, 111]));
      fsService.writeBytesAtomic(`${localDir}/sub/b.bin`, new Uint8Array([1, 2, 3]));

      const directoryResult: GpNextCaptureResult = store.captureLocalPack('gp-next/packs/local1');
      expect(directoryResult.zip === null).assertTrue();
      expect(directoryResult.files.length).assertEqual(2);
      expect(base64Of(directoryResult.files, 'a.txt')).assertEqual('aGVsbG8=');
      expect(base64Of(directoryResult.files, 'sub/b.bin')).assertEqual('AQID');

      const fileResult: GpNextCaptureResult = store.captureLocalPack('gp-next/packs/local1/a.txt');
      expect(fileResult.zip).assertEqual('aGVsbG8=');
      expect(fileResult.files.length).assertEqual(0);
      const escaped: GpNextCaptureResult = store.captureLocalPack('../outside');
      expect(escaped.zip === null).assertTrue();
      expect(escaped.files.length).assertEqual(0);
      removeTree(guard.getBaseDir());
    });

    it('lists_local_inventory_and_removes_only_pack_sources', 0, () => {
      const guard = new GpNextPathGuard(testBaseDir('remove'));
      const fsService = new GpNextFsService(guard);
      fsService.ensureBaseDirs();
      const store = new GpNextPackStore(guard, fsService, (line: string): void => {
      });
      const packDir = `${guard.getRoot()}/packs/pack1`;
      fsService.ensureDir(packDir);
      fsService.writeBytesAtomic(`${packDir}/a.txt`, new Uint8Array([1]));
      fsService.writeBytesAtomic(`${guard.getRoot()}/keep.txt`, new Uint8Array([2]));

      const inventory: GpNextLocalPackEntry[] = store.localPackageInventory();
      expect(inventory.length).assertEqual(1);
      expect(inventory[0].path).assertEqual('gp-next/packs/pack1');
      expect(inventory[0].fingerprint.length > 0).assertTrue();
      const ref: GpNextSourceRef = { path: 'gp-next/packs/pack1', fingerprint: 'x' };
      const refs: Object[] = [ref, 'settings.json', 'gp-next/packs/missing'];
      const removed: string[] = store.removeLocalSources(refs);
      expect(removed.length).assertEqual(1);
      expect(removed[0]).assertEqual('gp-next/packs/pack1');
      expect(fs.accessSync(packDir)).assertFalse();
      expect(fs.accessSync(`${guard.getRoot()}/keep.txt`)).assertTrue();
      removeTree(guard.getBaseDir());
    });

    it('handles_empty_and_missing_pack_inputs_gracefully', 0, () => {
      const guard = new GpNextPathGuard(testBaseDir('empty'));
      const fsService = new GpNextFsService(guard);
      fsService.ensureBaseDirs();
      const store = new GpNextPackStore(guard, fsService, (line: string): void => {
      });
      expect(store.readPackageIndex('') === null).assertTrue();
      expect(store.readInstalledPack('') === null).assertTrue();
      const captured: GpNextCaptureResult = store.captureLocalPack('');
      expect(captured.zip === null).assertTrue();
      expect(captured.files.length).assertEqual(0);
      store.installPack('', [{ path: 'a.txt', base64: 'aGVsbG8=' }]);
      expect(fs.accessSync(`${guard.getRoot()}/installed`)).assertFalse();
      removeTree(guard.getBaseDir());
    });
  });
}
