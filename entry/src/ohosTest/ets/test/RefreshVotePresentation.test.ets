import { describe, it, expect } from '@ohos/hypium';
import {
  describeRefreshVote,
  formatExpectedRefresh,
  formatSupportedRefresh
} from '../../../main/ets/services/settings/RefreshVotePresentation';

/** RefreshVotePresentation 纯函数测试：不依赖真机显示服务，只验证展示文案与语义色调。 */
export default function refreshVotePresentationTest() {
  describe('RefreshVotePresentation', () => {
    it('off_means_system_decides', 0, () => {
      const view = describeRefreshVote('off', 60, [30, 60, 120, 144]);
      expect(view.title).assertEqual('由系统自行决定');
      expect(view.tone).assertEqual('neutral');
      expect(view.detail).assertEqual('期望刷新率已关闭，由系统自行决定。');
    });

    it('reaching_expected_rate_is_good', 0, () => {
      const view = describeRefreshVote('120', 120, [30, 60, 90, 120, 144]);
      expect(view.title).assertEqual('生效中');
      expect(view.tone).assertEqual('good');
      expect(view.detail).assertEqual('屏幕当前运行在 120 Hz，已达到期望值。');
    });

    it('max_below_cap_is_partial', 0, () => {
      const view = describeRefreshVote('max', 120, [60, 120, 144]);
      expect(view.title).assertEqual('部分生效');
      expect(view.tone).assertEqual('partial');
      expect(view.detail).assertEqual('当前 120 Hz，低于期望的 144 Hz；声明已生效，但被屏幕能力或系统策略封顶。');
    });

    it('only_sixty_hz_panel_is_reported', 0, () => {
      const view = describeRefreshVote('120', 60, [60]);
      expect(view.title).assertEqual('本机最高 60 Hz');
      expect(view.tone).assertEqual('neutral');
      expect(view.detail).assertEqual('本机屏幕只有 60 Hz，无法声明更高刷新率。');
    });

    it('stuck_at_sixty_is_not_accepted', 0, () => {
      const view = describeRefreshVote('120', 60, [30, 60, 90, 120, 144]);
      expect(view.title).assertEqual('系统未接受');
      expect(view.tone).assertEqual('bad');
      expect(view.detail).assertEqual('把系统「显示和亮度 → 屏幕刷新率」设为“高”后再试；部分机型仍不会接受。');
    });

    it('formats_expected_and_supported_labels', 0, () => {
      expect(formatExpectedRefresh('off')).assertEqual('已关闭');
      expect(formatExpectedRefresh('max')).assertEqual('最高');
      expect(formatExpectedRefresh('120')).assertEqual('120 Hz');
      expect(formatSupportedRefresh([])).assertEqual('读取中…');
      expect(formatSupportedRefresh([30, 60, 120])).assertEqual('30 / 60 / 120 Hz');
    });
  });
}
