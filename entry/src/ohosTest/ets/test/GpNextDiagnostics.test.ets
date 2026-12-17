import { describe, it, expect } from '@ohos/hypium';
import { fileIo as fs } from '@kit.CoreFileKit';
import { process } from '@kit.ArkTS';
import { abilityDelegatorRegistry } from '@kit.TestKit';
import { GpNextDiagnostics } from '../../../main/ets/services/gpnext/GpNextDiagnostics';
import { GpNextFsService } from '../../../main/ets/services/gpnext/GpNextFsService';
import { GpNextPathGuard } from '../../../main/ets/services/gpnext/GpNextPathGuard';
import { GpNextNativeSnapshot } from '../../../main/ets/services/gpnext/GpNextTypes';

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
  return `${context.cacheDir}/gpnext-diag-test-${tag}-${Date.now()}`;
}

/** GpNextDiagnostics 设备侧测试：只操作 cacheDir 下的临时目录。 */
export default function gpNextDiagnosticsTest() {
  describe('GpNextDiagnostics', () => {
    it('appends_log_and_rotates_over_512kb', 0, () => {
      const guard = new GpNextPathGuard(testBaseDir('log'));
      const fsService = new GpNextFsService(guard);
      fsService.ensureBaseDirs();
      const diagnostics = new GpNextDiagnostics(guard, fsService);
      diagnostics.appendLog('[test] first-line');
      const logPath = `${guard.getRoot()}/logs/bridge.log`;
      expect(fs.accessSync(logPath)).assertTrue();
      expect(fs.readTextSync(logPath)).assertContain('[test] first-line');

      const oversize: number = 512 * 1024 + 1;
      fsService.writeBytesAtomic(logPath, new Uint8Array(oversize));
      diagnostics.appendLog('[test] after-rotate');
      const rotated = `${guard.getRoot()}/logs/bridge.log.1`;
      expect(fs.accessSync(rotated)).assertTrue();
      expect(fs.statSync(rotated).size).assertEqual(oversize);
      expect(fs.readTextSync(logPath)).assertContain('[test] after-rotate');
      removeTree(guard.getBaseDir());
    });

    it('summarizes_data_dir_counts_and_file_sizes', 0, () => {
      const guard = new GpNextPathGuard(testBaseDir('summary'));
      const fsService = new GpNextFsService(guard);
      fsService.ensureBaseDirs();
      const diagnostics = new GpNextDiagnostics(guard, fsService);
      expect(diagnostics.summarizeDataDir()).assertContain('packs/ · 0 项');

      fsService.writeBytesAtomic(`${guard.getRoot()}/small.bin`, new Uint8Array(500));
      fsService.writeBytesAtomic(`${guard.getRoot()}/big.bin`, new Uint8Array(2048));
      fsService.writeBytesAtomic(`${guard.getRoot()}/huge.bin`, new Uint8Array(1024 * 1024));
      fsService.writeBytesAtomic(`${guard.getRoot()}/packs/a.txt`, new Uint8Array(1));
      const summary: string = diagnostics.summarizeDataDir();
      expect(summary).assertContain('small.bin · 500 B');
      expect(summary).assertContain('big.bin · 2.0 KB');
      expect(summary).assertContain('huge.bin · 1.0 MB');
      expect(summary).assertContain('packs/ · 1 项');
      removeTree(guard.getBaseDir());
    });

    it('normalizes_abi_list_to_arch_name', 0, () => {
      const guard = new GpNextPathGuard(testBaseDir('arch'));
      const fsService = new GpNextFsService(guard);
      const diagnostics = new GpNextDiagnostics(guard, fsService);
      expect(diagnostics.normalizeArch('arm64-v8a,armeabi-v7a')).assertEqual('arm64');
      expect(diagnostics.normalizeArch('armeabi-v7a')).assertEqual('arm');
      expect(diagnostics.normalizeArch('armeabi')).assertEqual('arm');
      expect(diagnostics.normalizeArch('x86_64')).assertEqual('x86_64');
      expect(diagnostics.normalizeArch('')).assertEqual('unknown');
      expect(diagnostics.normalizeArch('  arm64-v8a , extra')).assertEqual('arm64');
    });

    it('native_performance_snapshot_json_has_expected_fields', 0, () => {
      const guard = new GpNextPathGuard(testBaseDir('native'));
      const fsService = new GpNextFsService(guard);
      const diagnostics = new GpNextDiagnostics(guard, fsService);
      const raw: string = diagnostics.nativePerformanceSnapshotJson();
      const snapshot = JSON.parse(raw) as GpNextNativeSnapshot;
      expect(snapshot.source).assertEqual('harmonyos/arkts');
      expect(snapshot.status).assertEqual('available');
      expect(Number.isFinite(snapshot.collectedAtMs)).assertTrue();
      expect(typeof snapshot.os.arch === 'string').assertTrue();
      expect(snapshot.os.arch.length > 0).assertTrue();
      expect(typeof snapshot.app.version === 'string').assertTrue();
      expect(snapshot.process.pid).assertEqual(process.pid);
      expect(snapshot.process.cpuStatus === 'available' || snapshot.process.cpuStatus === 'warming').assertTrue();
      expect(snapshot.system.cpuStatus === 'available' || snapshot.system.cpuStatus === 'warming').assertTrue();
    });
  });
}
