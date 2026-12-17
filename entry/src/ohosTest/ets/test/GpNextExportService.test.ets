import { describe, it, expect } from '@ohos/hypium';
import { fileIo as fs } from '@kit.CoreFileKit';
import { abilityDelegatorRegistry } from '@kit.TestKit';
import { GpNextExportService } from '../../../main/ets/services/gpnext/GpNextExportService';
import { GpNextFsService } from '../../../main/ets/services/gpnext/GpNextFsService';
import { GpNextPackageImporter } from '../../../main/ets/services/gpnext/GpNextPackageImporter';
import { GpNextPathGuard } from '../../../main/ets/services/gpnext/GpNextPathGuard';
import {
  GpNextArgs, GpNextNotify, GpNextPickSaveTarget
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
  return `${context.cacheDir}/gpnext-export-test-${tag}-${Date.now()}`;
}

function caughtMessage(action: () => void): string {
  try {
    action();
  } catch (err) {
    return (err as Error).message;
  }
  return '';
}

/** GpNextExportService 设备侧测试：只操作 cacheDir 下的临时目录。 */
export default function gpNextExportServiceTest() {
  describe('GpNextExportService', () => {
    it('prepares_export_with_sanitized_name_and_cancellation', 0, async () => {
      const guard = new GpNextPathGuard(testBaseDir('prepare'));
      const fsService = new GpNextFsService(guard);
      fsService.ensureBaseDirs();
      const importer = new GpNextPackageImporter(guard, fsService);
      let pickedName: string = '';
      let destination: string | null = `${guard.getBaseDir()}/user-save.json`;
      const pick: GpNextPickSaveTarget = async (fileName: string): Promise<string | null> => {
        pickedName = fileName;
        return destination;
      };
      const notify: GpNextNotify = (message: string, duration: number): void => {
      };
      const logs: string[] = [];
      const service = new GpNextExportService(guard, fsService, importer, pick, notify, (line: string): void => {
        logs.push(line);
      });
      const args: GpNextArgs = { options: { defaultPath: '../../evil/My Save?.json' } };
      const temp: string | null = await service.prepareExport(args);
      expect(temp !== null).assertTrue();
      const tempPath = temp as string;
      expect(pickedName).assertEqual('My_Save_.json');
      expect(tempPath.startsWith(`${guard.getExportDir()}/`)).assertTrue();
      expect(tempPath.endsWith('-My_Save_.json')).assertTrue();

      destination = null;
      const canceled: string | null = await service.prepareExport(undefined);
      expect(canceled === null).assertTrue();
      expect(pickedName).assertEqual('export.json');
      removeTree(guard.getBaseDir());
    });

    it('rejects_empty_pending_export_before_write', 0, async () => {
      const guard = new GpNextPathGuard(testBaseDir('empty'));
      const fsService = new GpNextFsService(guard);
      fsService.ensureBaseDirs();
      const importer = new GpNextPackageImporter(guard, fsService);
      let destination: string | null = `${guard.getBaseDir()}/out.json`;
      const pick: GpNextPickSaveTarget = async (fileName: string): Promise<string | null> => {
        return destination;
      };
      const notify: GpNextNotify = (message: string, duration: number): void => {
      };
      const service = new GpNextExportService(guard, fsService, importer, pick, notify, (line: string): void => {
      });
      const temp: string | null = await service.prepareExport(undefined);
      const tempPath = temp as string;
      const emptyMessage = caughtMessage(() => {
        service.beforeWrite(tempPath, 0);
      });
      expect(emptyMessage).assertContain('导出内容为空（0 字节），已中止');
      // 中止时已移除登记，再次写入零字节不应再抛错
      expect(caughtMessage(() => {
        service.beforeWrite(tempPath, 0);
      })).assertEqual('');
      removeTree(guard.getBaseDir());
    });

    it('delivers_copy_keeps_persistent_source_and_notifies', 0, async () => {
      const guard = new GpNextPathGuard(testBaseDir('deliver'));
      const fsService = new GpNextFsService(guard);
      fsService.ensureBaseDirs();
      const importer = new GpNextPackageImporter(guard, fsService);
      const destination = `${guard.getBaseDir()}/delivered/exported.json`;
      const pick: GpNextPickSaveTarget = async (fileName: string): Promise<string | null> => {
        return destination;
      };
      const notes: string[] = [];
      const notify: GpNextNotify = (message: string, duration: number): void => {
        notes.push(message);
      };
      const logs: string[] = [];
      const service = new GpNextExportService(guard, fsService, importer, pick, notify, (line: string): void => {
        logs.push(line);
      });
      const args: GpNextArgs = { options: { defaultPath: 'Fish.json' } };
      const temp = await service.prepareExport(args);
      const tempPath = temp as string;
      const payload = new Uint8Array([123, 34, 97, 34, 58, 49, 125]);
      service.beforeWrite(tempPath, payload.byteLength);
      const written: number = fsService.writeBytesAtomic(tempPath, payload);
      service.afterWrite(tempPath, written);
      expect(fs.accessSync(destination)).assertTrue();
      expect(fsService.readBytes(destination).byteLength).assertEqual(payload.byteLength);
      expect(fs.accessSync(tempPath)).assertTrue();
      expect(notes.length).assertEqual(1);
      expect(notes[0].startsWith('存档已导出')).assertTrue();
      expect(logs.length).assertEqual(1);
      expect(logs[0].startsWith('[export-ok]')).assertTrue();
      removeTree(guard.getBaseDir());
    });

    it('delivery_failure_notifies_and_keeps_source', 0, async () => {
      const guard = new GpNextPathGuard(testBaseDir('fail'));
      const fsService = new GpNextFsService(guard);
      fsService.ensureBaseDirs();
      const importer = new GpNextPackageImporter(guard, fsService);
      const destination = `${guard.getBaseDir()}/blocked-target`;
      fsService.ensureDir(destination);
      const pick: GpNextPickSaveTarget = async (fileName: string): Promise<string | null> => {
        return destination;
      };
      const notes: string[] = [];
      const notify: GpNextNotify = (message: string, duration: number): void => {
        notes.push(message);
      };
      const logs: string[] = [];
      const service = new GpNextExportService(guard, fsService, importer, pick, notify, (line: string): void => {
        logs.push(line);
      });
      const temp = await service.prepareExport(undefined);
      const tempPath = temp as string;
      const written: number = fsService.writeBytesAtomic(tempPath, new Uint8Array([1, 2, 3]));
      service.beforeWrite(tempPath, written);
      service.afterWrite(tempPath, written);
      expect(fs.accessSync(tempPath)).assertTrue();
      expect(notes.length).assertEqual(1);
      expect(notes[0].startsWith('导出失败')).assertTrue();
      expect(logs.length).assertEqual(0);
      removeTree(guard.getBaseDir());
    });
  });
}
