/** 壳层设置面板中「期望刷新率」的状态展示（纯展示计算，不参与投票/系统设置） */
export interface RefreshVoteView {
  title: string;
  detail: string;
  tone: string;
}

export function formatExpectedRefresh(expectedRefresh: string): string {
  if (expectedRefresh === 'off') {
    return '已关闭';
  }
  if (expectedRefresh === 'max') {
    return '最高';
  }
  return expectedRefresh + ' Hz';
}

export function formatSupportedRefresh(supportedRefresh: number[]): string {
  return supportedRefresh.length > 0 ? supportedRefresh.join(' / ') + ' Hz' : '读取中…';
}

/**
 * 根据用户声明的期望值与当前屏幕读数，给出面板显示的标题/说明/色调。
 * 只做展示，不参与系统投票与硬件能力判断；tone: good | partial | bad | neutral。
 */
export function describeRefreshVote(expectedRefresh: string, currentRefresh: number,
  supportedRefresh: number[]): RefreshVoteView {
  if (expectedRefresh === 'off') {
    return {
      title: '由系统自行决定',
      detail: '期望刷新率已关闭，由系统自行决定。',
      tone: 'neutral'
    };
  }
  let top = 0;
  for (let i = 0; i < supportedRefresh.length; i++) {
    if (supportedRefresh[i] > top) {
      top = supportedRefresh[i];
    }
  }
  let want = 0;
  if (expectedRefresh === 'max') {
    want = top;
  } else {
    want = Number(expectedRefresh);
  }
  if (want > 0 && currentRefresh >= want) {
    return {
      title: '生效中',
      detail: `屏幕当前运行在 ${currentRefresh} Hz，已达到期望值。`,
      tone: 'good'
    };
  }
  if (top > 0 && top <= 60) {
    return {
      title: '本机最高 60 Hz',
      detail: '本机屏幕只有 60 Hz，无法声明更高刷新率。',
      tone: 'neutral'
    };
  }
  // 高刷已经上去了、只是没到期望值（例如期望「最高」=144 而屏幕上到 120）——
  // 说明声明生效但被系统按能力/策略封顶，不能说成“未接受”。
  if (currentRefresh > 60) {
    return {
      title: '部分生效',
      detail: `当前 ${currentRefresh} Hz，低于期望的 ${want} Hz；声明已生效，但被屏幕能力或系统策略封顶。`,
      tone: 'partial'
    };
  }
  // 仍停在 60：系统不接受该声明。可操作建议：把系统刷新率设为“高”。
  return {
    title: '系统未接受',
    detail: '把系统「显示和亮度 → 屏幕刷新率」设为“高”后再试；部分机型仍不会接受。',
    tone: 'bad'
  };
}
