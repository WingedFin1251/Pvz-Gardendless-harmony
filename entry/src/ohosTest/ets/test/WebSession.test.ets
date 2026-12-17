import { describe, it, expect } from '@ohos/hypium';
import {
  isExternalWindowUrl, shouldOpenExternalForLoad
} from '../../../main/ets/services/web/WebSession';

/** WebSession 的 URL 策略纯函数测试（不需要挂载 Web 组件）。 */
export default function webSessionTest() {
  describe('WebSessionPolicy', () => {
    it('classifies_external_window_targets', 0, () => {
      expect(isExternalWindowUrl('https://example.com/path')).assertTrue();
      expect(isExternalWindowUrl('http://example.com')).assertTrue();
      expect(isExternalWindowUrl('https://cocos.local/game/index.html')).assertFalse();
      expect(isExternalWindowUrl('data:text/html,hello')).assertFalse();
      expect(isExternalWindowUrl('about:blank')).assertFalse();
    });

    it('decides_external_main_frame_load_interception', 0, () => {
      expect(shouldOpenExternalForLoad('https://example.com/path', true)).assertTrue();
      expect(shouldOpenExternalForLoad('http://example.com', true)).assertTrue();
      expect(shouldOpenExternalForLoad('https://example.com/asset.js', false)).assertFalse();
      expect(shouldOpenExternalForLoad('https://cocos.local/game/index.html', true)).assertFalse();
      expect(shouldOpenExternalForLoad('data:text/plain,ok', true)).assertFalse();
      expect(shouldOpenExternalForLoad('about:blank', true)).assertFalse();
    });
  });
}
