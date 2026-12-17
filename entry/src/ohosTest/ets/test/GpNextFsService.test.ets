import { describe, it, expect } from '@ohos/hypium';
import { fileIo as fs } from '@kit.CoreFileKit';
import { abilityDelegatorRegistry } from '@kit.TestKit';
import { GpNextFsService } from '../../../main/ets/services/gpnext/GpNextFsService';
import { GpNextPathGuard } from '../../../main/ets/services/gpnext/GpNextPathGuard';
import { GpNextDirEntry, GpNextFileInfo } from '../../../main/ets/services/gpnext/GpNextTypes';

function caughtMessage(action: () => void): string {
  try {
    action();
  } catch (err) {
    return (err as Error).message;
  }
  return '';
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
    // 测试清理失败不影响断言结果；临时目录位于 cacheDir
  }
}

function testBaseDir(tag: string): string {
  const context = abilityDelegatorRegistry.getAbilityDelegator().getAppContext();
  return `${context.cacheDir}/gpnext-fs-test-${tag}-${Date.now()}`;
}

/** GpNextFsService 设备侧文件系统测试：只操作 cacheDir 下的临时目录。 */
export default function gpNextFsServiceTest() {
  describe('GpNextFsService', () => {
    it('creates_layout_and_seeds_default_settings_without_overwrite', 0, () => {
      const guard = new GpNextPathGuard(testBaseDir('init'));
      const service = new GpNextFsService(guard);
      service.ensureBaseDirs();
      expect(fs.accessSync(guard.getRoot())).assertTrue();
      expect(fs.accessSync(`${guard.getRoot()}/packs`)).assertTrue();
      expect(fs.accessSync(`${guard.getRoot()}/patches`)).assertTrue();
      expect(fs.accessSync(guard.getExportDir())).assertTrue();
      expect(fs.accessSync(guard.getIncomingDir())).assertTrue();

      service.seedDefaultSettings();
      const settingsPath = `${guard.getRoot()}/settings.json`;
      const seeded: GpNextFileInfo = service.statInfo(settingsPath, false);
      expect(seeded.isFile).assertTrue();
      expect(seeded.size > 0).assertTrue();

      const custom = new Uint8Array([123, 125]);
      service.writeBytesAtomic(settingsPath, custom);
      service.seedDefaultSettings();
      expect(service.readBytes(settingsPath).byteLength).assertEqual(2);
      removeTree(guard.getBaseDir());
    });

    it('migrates_legacy_exports_into_persistent_exports', 0, () => {
      const guard = new GpNextPathGuard(testBaseDir('migrate'));
      const service = new GpNextFsService(guard);
      service.ensureBaseDirs();
      service.ensureDir(guard.getLegacyExportDir());
      const source = `${guard.getLegacyExportDir()}/old.json`;
      service.writeBytesAtomic(source, new Uint8Array([65, 66, 67]));

      service.migrateLegacyExports();
      expect(fs.accessSync(`${guard.getExportDir()}/old.json`)).assertTrue();
      expect(fs.accessSync(source)).assertFalse();
      removeTree(guard.getBaseDir());
    });

    it('atomically_writes_reads_and_stats_file', 0, () => {
      const guard = new GpNextPathGuard(testBaseDir('io'));
      const service = new GpNextFsService(guard);
      service.ensureBaseDirs();
      const dir = `${guard.getRoot()}/data`;
      service.ensureDir(dir);
      const target = `${dir}/a.bin`;
      const written: number = service.writeBytesAtomic(target, new Uint8Array([1, 2, 3]));
      expect(written).assertEqual(3);
      const read: Uint8Array = service.readBytes(target);
      expect(read.byteLength).assertEqual(3);
      expect(read[0]).assertEqual(1);
      expect(read[2]).assertEqual(3);
      const info: GpNextFileInfo = service.statInfo(target, false);
      expect(info.isFile).assertTrue();
      expect(info.isDirectory).assertFalse();
      expect(info.size).assertEqual(3);

      service.writeBytesAtomic(target, new Uint8Array([9, 8]));
      expect(service.readBytes(target).byteLength).assertEqual(2);
      const missing = caughtMessage(() => {
        service.readBytes(`${dir}/missing.bin`);
      });
      expect(missing).assertContain('File not found');
      removeTree(guard.getBaseDir());
    });

    it('reads_entries_and_removes_files_and_directories', 0, () => {
      const guard = new GpNextPathGuard(testBaseDir('remove'));
      const service = new GpNextFsService(guard);
      service.ensureBaseDirs();
      const dir = `${guard.getRoot()}/folder`;
      service.ensureDir(dir);
      service.writeBytesAtomic(`${dir}/f.txt`, new Uint8Array([1]));
      const entries: GpNextDirEntry[] = service.readDir(dir);
      expect(entries.length).assertEqual(1);
      expect(entries[0].name).assertEqual('f.txt');
      expect(entries[0].isFile).assertTrue();
      expect(entries[0].isDirectory).assertFalse();

      const rootMessage = caughtMessage(() => {
        service.removePath(guard.getRoot(), true);
      });
      expect(rootMessage).assertContain('拒绝删除 GP-Next 根目录');
      const missingMessage = caughtMessage(() => {
        service.removePath(`${guard.getRoot()}/missing`, true);
      });
      expect(missingMessage).assertContain('要删除的路径不存在');

      service.removePath(dir, true);
      expect(fs.accessSync(dir)).assertFalse();
      service.safeRemove(`${guard.getRoot()}/missing`);
      removeTree(guard.getBaseDir());
    });
  });
}
