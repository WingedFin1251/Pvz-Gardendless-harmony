import { describe, it, expect } from '@ohos/hypium';
import { fileIo as fs } from '@kit.CoreFileKit';
import fileUri from '@ohos.file.fileuri';
import { util } from '@kit.ArkTS';
import { abilityDelegatorRegistry } from '@kit.TestKit';
import { GpNextFsService } from '../../../main/ets/services/gpnext/GpNextFsService';
import { GpNextPackageImporter } from '../../../main/ets/services/gpnext/GpNextPackageImporter';
import { GpNextPathGuard } from '../../../main/ets/services/gpnext/GpNextPathGuard';

const WRAPPED_ZIP_B64: string = 'UEsDBBQAAAAIAOuVkV3nmozMJgAAACsAAAAVAAAAV3JhcHBlZFBhY2svcGFjay5qc29uq1bKS8xNVbJSCkktLglITM5W0lEqLc1MAYqUAEV0C4BCumCBWgBQSwMEFAAAAAgA65WRXcho5XIMAAAACgAAABQAAABXcmFwcGVkUGFjay9kYXRhLnR4dMtIzcnJVyhITM4GAFBLAQIUABQAAAAIAOuVkV3nmozMJgAAACsAAAAVAAAAAAAAAAAAAACAAQAAAABXcmFwcGVkUGFjay9wYWNrLmpzb25QSwECFAAUAAAACADrlZFdyGjlcgwAAAAKAAAAFAAAAAAAAAAAAAAAgAFZAAAAV3JhcHBlZFBhY2svZGF0YS50eHRQSwUGAAAAAAIAAgCFAAAAlwAAAAAA';
const NOPACK_ZIP_B64: string = 'UEsDBBQAAAAIAOuVkV2krOISFwAAABUAAAAIAAAAbm90ZS50eHTLzSwuzsxLVyhITM5WyE3My0xLLS4BAFBLAQIUABQAAAAIAOuVkV2krOISFwAAABUAAAAIAAAAAAAAAAAAAACAAQAAAABub3RlLnR4dFBLBQYAAAAAAQABADYAAAA9AAAAAAA=';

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
  return `${context.cacheDir}/gpnext-import-test-${tag}-${Date.now()}`;
}

function zipBytes(base64: string): Uint8Array {
  const helper = new util.Base64Helper();
  return helper.decodeSync(base64);
}

/** GpNextPackageImporter 设备侧测试：只操作 cacheDir 下的临时目录。 */
export default function gpNextPackageImporterTest() {
  describe('GpNextPackageImporter', () => {
    it('imports_json_patch_and_deduplicates_name', 0, async () => {
      const guard = new GpNextPathGuard(testBaseDir('json'));
      const fsService = new GpNextFsService(guard);
      fsService.ensureBaseDirs();
      const importer = new GpNextPackageImporter(guard, fsService);
      const srcDir = `${guard.getBaseDir()}/src`;
      fsService.ensureDir(srcDir);
      const patch = `${srcDir}/patch.json`;
      fsService.writeBytesAtomic(patch, new Uint8Array([123, 125]));

      const first: string = await importer.importPackages([patch]);
      expect(first).assertContain('已导入 1 个');
      expect(fs.accessSync(`${guard.getRoot()}/patches/patch.json`)).assertTrue();
      const second: string = await importer.importPackages([patch]);
      expect(second).assertContain('已导入 1 个');
      expect(fs.accessSync(`${guard.getRoot()}/patches/patch.json-2`)).assertTrue();

      const bad = `${srcDir}/bad.txt`;
      fsService.writeBytesAtomic(bad, new Uint8Array([1]));
      const failed: string = await importer.importPackages([bad]);
      expect(failed).assertContain('成功 0 个，失败 1 个');
      expect(failed).assertContain('仅支持 .zip');
      removeTree(guard.getBaseDir());
    });

    it('imports_wrapped_zip_into_packs_and_flattens_wrapper', 0, async () => {
      const guard = new GpNextPathGuard(testBaseDir('zip'));
      const fsService = new GpNextFsService(guard);
      fsService.ensureBaseDirs();
      const importer = new GpNextPackageImporter(guard, fsService);
      const srcDir = `${guard.getBaseDir()}/src`;
      fsService.ensureDir(srcDir);
      const zip = `${srcDir}/wrappedpack.zip`;
      fsService.writeBytesAtomic(zip, zipBytes(WRAPPED_ZIP_B64));

      const result: string = await importer.importPackages([zip]);
      expect(result).assertContain('已导入 1 个');
      const landed = `${guard.getRoot()}/packs/wrappedpack`;
      expect(fs.accessSync(`${landed}/pack.json`)).assertTrue();
      expect(fs.accessSync(`${landed}/data.txt`)).assertTrue();
      expect(fs.accessSync(`${landed}/WrappedPack`)).assertFalse();
      const incoming: string[] = fs.listFileSync(guard.getIncomingDir());
      expect(incoming.length).assertEqual(0);
      removeTree(guard.getBaseDir());
    });

    it('rejects_zip_without_pack_manifest_and_cleans_temp_files', 0, async () => {
      const guard = new GpNextPathGuard(testBaseDir('nopack'));
      const fsService = new GpNextFsService(guard);
      fsService.ensureBaseDirs();
      const importer = new GpNextPackageImporter(guard, fsService);
      const srcDir = `${guard.getBaseDir()}/src`;
      fsService.ensureDir(srcDir);
      const zip = `${srcDir}/nopack.zip`;
      fsService.writeBytesAtomic(zip, zipBytes(NOPACK_ZIP_B64));

      const result: string = await importer.importPackages([zip]);
      expect(result).assertContain('压缩包内缺少 pack.json');
      expect(fs.accessSync(`${guard.getRoot()}/packs/nopack`)).assertFalse();
      const incoming: string[] = fs.listFileSync(guard.getIncomingDir());
      expect(incoming.length).assertEqual(0);
      removeTree(guard.getBaseDir());
    });

    it('unique_path_file_name_and_copy_path_rules', 0, () => {
      const guard = new GpNextPathGuard(testBaseDir('copy'));
      const fsService = new GpNextFsService(guard);
      fsService.ensureBaseDirs();
      const importer = new GpNextPackageImporter(guard, fsService);
      const dir = `${guard.getRoot()}/scratch`;
      fsService.ensureDir(dir);
      fsService.writeBytesAtomic(`${dir}/name.txt`, new Uint8Array([1]));
      expect(importer.uniquePath(dir, 'name.txt')).assertEqual(`${dir}/name.txt-2`);
      fsService.writeBytesAtomic(`${dir}/name.txt-2`, new Uint8Array([2]));
      expect(importer.uniquePath(dir, 'name.txt')).assertEqual(`${dir}/name.txt-3`);
      expect(importer.fileNameOf('file://docs/My%20Mod.zip?raw=1')).assertEqual('My Mod.zip');

      const src = `${dir}/name.txt-3`;
      fsService.writeBytesAtomic(src, new Uint8Array([9, 8, 7, 6]));
      const dest = `${dir}/nested/copy.bin`;
      importer.copyPath(src, dest);
      const copied: Uint8Array = fsService.readBytes(dest);
      expect(copied.byteLength).assertEqual(4);
      expect(copied[0]).assertEqual(9);
      expect(copied[3]).assertEqual(6);
      removeTree(guard.getBaseDir());
    });

    it('copies_selected_directory_into_incoming_parent', 0, async () => {
      const guard = new GpNextPathGuard(testBaseDir('dir'));
      const fsService = new GpNextFsService(guard);
      fsService.ensureBaseDirs();
      const importer = new GpNextPackageImporter(guard, fsService);
      const srcDir = `${guard.getBaseDir()}/my-folder`;
      fsService.ensureDir(srcDir);
      fsService.writeBytesAtomic(`${srcDir}/inside.txt`, new Uint8Array([1, 2]));
      const uri = fileUri.getUriFromPath(srcDir);
      const landed: string = await importer.copyDirectoryFromUri(uri, guard.getIncomingDir());
      expect(landed).assertEqual(`${guard.getIncomingDir()}/my-folder`);
      expect(fs.accessSync(`${landed}/inside.txt`)).assertTrue();
      removeTree(guard.getBaseDir());
    });
  });
}
