import { describe, it, expect } from '@ohos/hypium';
import { fileIo as fs } from '@kit.CoreFileKit';
import { common } from '@kit.AbilityKit';
import { abilityDelegatorRegistry } from '@kit.TestKit';
import { GpNextDiagnostics } from '../../../main/ets/services/gpnext/GpNextDiagnostics';
import { GpNextDispatcher } from '../../../main/ets/services/gpnext/GpNextDispatcher';
import { GpNextExportService } from '../../../main/ets/services/gpnext/GpNextExportService';
import { GpNextFsService } from '../../../main/ets/services/gpnext/GpNextFsService';
import { GpNextPackageImporter } from '../../../main/ets/services/gpnext/GpNextPackageImporter';
import { GpNextPackStore } from '../../../main/ets/services/gpnext/GpNextPackStore';
import { GpNextPathGuard } from '../../../main/ets/services/gpnext/GpNextPathGuard';
import {
  GpNextDirEntry, GpNextFileInfo, GpNextImportPackages, GpNextNotify, GpNextOpenExternal,
  GpNextPickOpenTargets, GpNextPickSaveTarget, GpNextRequest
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
  return `${context.cacheDir}/gpnext-dispatcher-test-${tag}-${Date.now()}`;
}

function makeDispatcher(tag: string): GpNextDispatcher {
  const context = abilityDelegatorRegistry.getAbilityDelegator().getAppContext() as common.UIAbilityContext;
  const guard = new GpNextPathGuard(testBaseDir(tag));
  const fsService = new GpNextFsService(guard);
  fsService.ensureBaseDirs();
  const diagnostics = new GpNextDiagnostics(guard, fsService);
  const packageImporter = new GpNextPackageImporter(guard, fsService);
  const noLog = (line: string): void => {
  };
  const pickSave: GpNextPickSaveTarget = async (fileName: string): Promise<string | null> => {
    return null;
  };
  const notify: GpNextNotify = (message: string, duration: number): void => {
  };
  const exportService = new GpNextExportService(guard, fsService, packageImporter, pickSave, notify, noLog);
  const packStore = new GpNextPackStore(guard, fsService, noLog);
  const openExternal: GpNextOpenExternal = (url: string): void => {
  };
  const importPackages: GpNextImportPackages = async (): Promise<void> => {
  };
  const pickOpen: GpNextPickOpenTargets = async (extensions: string[], multiple: boolean,
    directory: boolean): Promise<string[]> => {
    return [];
  };
  return new GpNextDispatcher(context, guard, fsService, packStore, packageImporter, exportService,
    diagnostics, openExternal, importPackages, pickOpen);
}

/** GpNextDispatcher 设备侧测试：验证路径与文件系统命令往返、fallback 与显式拒绝。 */
export default function gpNextDispatcherTest() {
  describe('GpNextDispatcher', () => {
    it('dispatches_path_and_fs_commands_roundtrip', 0, async () => {
      const context = abilityDelegatorRegistry.getAbilityDelegator().getAppContext();
      const baseDir = `${context.cacheDir}/gpnext-dispatcher-test-fs-${Date.now()}`;
      const guard = new GpNextPathGuard(baseDir);
      const fsService = new GpNextFsService(guard);
      fsService.ensureBaseDirs();
      const diagnostics = new GpNextDiagnostics(guard, fsService);
      const packageImporter = new GpNextPackageImporter(guard, fsService);
      const noLog = (line: string): void => {
      };
      const pickSave: GpNextPickSaveTarget = async (fileName: string): Promise<string | null> => {
        return null;
      };
      const notify: GpNextNotify = (message: string, duration: number): void => {
      };
      const exportService = new GpNextExportService(guard, fsService, packageImporter, pickSave, notify, noLog);
      const packStore = new GpNextPackStore(guard, fsService, noLog);
      const openExternal: GpNextOpenExternal = (url: string): void => {
      };
      const importPackages: GpNextImportPackages = async (): Promise<void> => {
      };
      const pickOpen: GpNextPickOpenTargets = async (extensions: string[], multiple: boolean,
        directory: boolean): Promise<string[]> => {
        return [];
      };
      const abilityContext = context as common.UIAbilityContext;
      const dispatcher = new GpNextDispatcher(abilityContext, guard, fsService, packStore, packageImporter,
        exportService, diagnostics, openExternal, importPackages, pickOpen);

      const dirnameReq: GpNextRequest = {
        command: 'plugin:path|dirname',
        args: { path: `${guard.getRoot()}/packs/a` }
      };
      expect(await dispatcher.dispatch(dirnameReq)).assertEqual(JSON.stringify(`${guard.getRoot()}/packs`));
      const joinReq: GpNextRequest = {
        command: 'plugin:path|join',
        args: { paths: ['/root', '/override', 'x'] }
      };
      expect(await dispatcher.dispatch(joinReq)).assertEqual(JSON.stringify('/override/x'));

      const mkdirReq: GpNextRequest = { command: 'plugin:fs|mkdir', args: { path: 'gp-next/testdir' } };
      expect(await dispatcher.dispatch(mkdirReq)).assertEqual('null');
      expect(fs.accessSync(`${guard.getRoot()}/testdir`)).assertTrue();
      const writeReq: GpNextRequest = {
        command: 'plugin:fs|write_text_file',
        args: { path: 'gp-next/testdir/a.txt', __gpNextBytes: 'aGVsbG8=' }
      };
      expect(await dispatcher.dispatch(writeReq)).assertEqual('null');
      const readReq: GpNextRequest = {
        command: 'plugin:fs|read_text_file',
        args: { path: 'gp-next/testdir/a.txt' }
      };
      expect(await dispatcher.dispatch(readReq)).assertEqual(JSON.stringify({ __gpNextBytes: 'aGVsbG8=' }));
      const statReq: GpNextRequest = {
        command: 'plugin:fs|lstat',
        args: { path: 'gp-next/testdir/a.txt' }
      };
      const info = JSON.parse(await dispatcher.dispatch(statReq)) as GpNextFileInfo;
      expect(info.isFile).assertTrue();
      expect(info.size).assertEqual(5);
      const readDirReq: GpNextRequest = {
        command: 'plugin:fs|read_dir',
        args: { path: 'gp-next/testdir' }
      };
      const entries = JSON.parse(await dispatcher.dispatch(readDirReq)) as GpNextDirEntry[];
      expect(entries.length).assertEqual(1);
      expect(entries[0].name).assertEqual('a.txt');
      const existsReq: GpNextRequest = {
        command: 'plugin:fs|exists',
        args: { path: 'gp-next/testdir/a.txt' }
      };
      expect(await dispatcher.dispatch(existsReq)).assertEqual('true');
      const removeReq: GpNextRequest = {
        command: 'plugin:fs|remove',
        args: { path: 'gp-next/testdir', options: { recursive: true } }
      };
      expect(await dispatcher.dispatch(removeReq)).assertEqual('null');
      expect(fs.accessSync(`${guard.getRoot()}/testdir`)).assertFalse();
      removeTree(guard.getBaseDir());
    });

    it('handles_safe_window_fallbacks_and_rejects_unknown_command', 0, async () => {
      const dispatcher = makeDispatcher('fallback');
      const innerSize: GpNextRequest = { command: 'plugin:window|inner_size' };
      expect(await dispatcher.dispatch(innerSize)).assertEqual('{"width":0,"height":0}');
      const theme: GpNextRequest = { command: 'plugin:window|theme' };
      expect(await dispatcher.dispatch(theme)).assertEqual(JSON.stringify('dark'));
      const unknown: GpNextRequest = { command: 'unknown_gpnext_command' };
      let message = '';
      try {
        await dispatcher.dispatch(unknown);
      } catch (err) {
        message = (err as Error).message;
      }
      expect(message).assertContain('未兼容的 GP-Next 命令：unknown_gpnext_command');
    });
  });
}
