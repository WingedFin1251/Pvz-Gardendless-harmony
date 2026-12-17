import { describe, it, expect } from '@ohos/hypium';
import { GpNextPathGuard } from '../../../main/ets/services/gpnext/GpNextPathGuard';
import { GpNextOptions } from '../../../main/ets/services/gpnext/GpNextTypes';

function caughtMessage(action: () => void): string {
  try {
    action();
  } catch (err) {
    return (err as Error).message;
  }
  return '';
}

/** GpNextPathGuard 纯路径规则测试：目录布局、join/dirname、baseDir 与沙箱越界。 */
export default function gpNextPathGuardTest() {
  describe('GpNextPathGuard', () => {
    it('derives_layout_and_trims_trailing_slash', 0, () => {
      const guard = new GpNextPathGuard('/data/storage/el2/base/haps/entry/files/');
      expect(guard.getBaseDir()).assertEqual('/data/storage/el2/base/haps/entry/files');
      expect(guard.getRoot()).assertEqual('/data/storage/el2/base/haps/entry/files/gp-next');
      expect(guard.getExportDir()).assertEqual('/data/storage/el2/base/haps/entry/files/gp-next/exports');
      expect(guard.getIncomingDir()).assertEqual('/data/storage/el2/base/haps/entry/files/gp-next/.incoming');
      expect(guard.getLegacyExportDir()).assertEqual('/data/storage/el2/base/haps/entry/files/gp-next/.exports');
    });

    it('dirname_follows_last_slash', 0, () => {
      const guard = new GpNextPathGuard('/data/files');
      expect(guard.dirname('/a/b/c.txt')).assertEqual('/a/b');
      expect(guard.dirname('/a')).assertEqual('/');
      expect(guard.dirname('relative')).assertEqual('/');
      expect(guard.dirname('/a/b/')).assertEqual('/a/b');
    });

    it('joinPath_follows_tauri_push_semantics', 0, () => {
      const guard = new GpNextPathGuard('/data/files');
      expect(guard.joinPath(['/root', 'gp-next', 'packs', 'a.zip'])).assertEqual('/root/gp-next/packs/a.zip');
      expect(guard.joinPath(['/root', '/override', 'a'])).assertEqual('/override/a');
      expect(guard.joinPath(['relative', '', 'folder'])).assertEqual('relative/folder');
      expect(guard.joinPath(['a\\b', 'c'])).assertEqual('a/b/c');
      expect(guard.joinPath(['/a', '..', 'b'])).assertEqual('/a/../b');
    });

    it('packDirOf_uses_last_digest_segment', 0, () => {
      const guard = new GpNextPathGuard('/data/files');
      expect(guard.packDirOf('abcdef123456')).assertEqual('/data/files/gp-next/installed/abcdef123456');
      expect(guard.packDirOf('installed/.views/xyz/abcdef123456'))
        .assertEqual('/data/files/gp-next/installed/abcdef123456');
    });

    it('resolve_accepts_relative_absolute_and_file_uri_inside_sandbox', 0, () => {
      const guard = new GpNextPathGuard('/data/files');
      expect(guard.resolve('gp-next/packs/a.zip', undefined))
        .assertEqual('/data/files/gp-next/packs/a.zip');
      expect(guard.resolve('  /data/files/gp-next/packs/a.zip  ', undefined))
        .assertEqual('/data/files/gp-next/packs/a.zip');
      expect(guard.resolve('file:///data/files/gp-next/packs/a.zip', undefined))
        .assertEqual('/data/files/gp-next/packs/a.zip');
      expect(guard.resolve('gp-next\\packs\\a.zip', undefined))
        .assertEqual('/data/files/gp-next/packs/a.zip');
      expect(guard.resolve('/data/files', undefined)).assertEqual('/data/files');
      expect(guard.resolve('/data/files/', undefined)).assertEqual('/data/files');
    });

    it('resolve_allows_base_dir_14_and_rejects_other_base_dir', 0, () => {
      const guard = new GpNextPathGuard('/data/files');
      const allowed: GpNextOptions = { baseDir: 14 };
      expect(guard.resolve('gp-next/packs/a.zip', allowed))
        .assertEqual('/data/files/gp-next/packs/a.zip');
      const rejected: GpNextOptions = { baseDir: 15 };
      const message = caughtMessage(() => {
        guard.resolve('gp-next/packs/a.zip', rejected);
      });
      expect(message).assertContain('不允许访问 Tauri baseDir 15');
    });

    it('resolve_rejects_dot_segments_and_sandbox_escape', 0, () => {
      const guard = new GpNextPathGuard('/data/files');
      const dotMessage = caughtMessage(() => {
        guard.resolve('gp-next/./packs/a.zip', undefined);
      });
      expect(dotMessage).assertContain('GP-Next 路径非法');
      const dotDotMessage = caughtMessage(() => {
        guard.resolve('/data/files/../secret', undefined);
      });
      expect(dotDotMessage).assertContain('GP-Next 路径非法');
      const outsideMessage = caughtMessage(() => {
        guard.resolve('/etc/passwd', undefined);
      });
      expect(outsideMessage).assertContain('GP-Next 路径越界');
      const siblingPrefixMessage = caughtMessage(() => {
        guard.resolve('/data/files2/x', undefined);
      });
      expect(siblingPrefixMessage).assertContain('GP-Next 路径越界');
    });
  });
}
