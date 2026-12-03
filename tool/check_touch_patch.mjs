// touchPatch.js 的可执行契约测试（node:vm 载入真实文件 + 假时钟）
// 用法：node tool/check_touch_patch.mjs
// 目的：把 2026-10-06 修掉的四个回归固化成断言，防止改输入状态机时再次自己引入。
import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const here = path.dirname(fileURLToPath(import.meta.url));
const SRC = path.resolve(here, '../entry/src/main/resources/rawfile/touchPatch.js');
const source = fs.readFileSync(SRC, 'utf8');

const DELAY = 16;       // 与脚本里的 DELAY_TIME 对齐

/** 造一个"可接收事件"的元素桩（classes 用于模拟负载里的覆盖元素） */
function makeTarget(name, id, classes) {
  const cls = classes || [];
  const el = {
    name,
    id: id || '',
    tagName: 'DIV',
    isContentEditable: false,
    hasAttribute: () => false,
    classList: { contains: (c) => cls.indexOf(c) >= 0 },
    parentElement: null,
    dispatched: [],
    dispatchEvent(ev) {
      el.dispatched.push(ev.type);
      rec.events.push({ type: ev.type, to: name, button: ev.button });
      return true;
    },
  };
  return el;
}

/** 每次 loadMachine() 重建的记录器与假时钟 */
let rec = null;

function loadMachine() {
  const events = [];
  const timers = [];
  let now = 0;
  let seq = 1;

  const styleTags = [];
  const nativeCalls = [];      // ⚠️ 必须在 rec = {...} 之前声明（否则 TDZ：Cannot access before initialization）
  const doc = {
    body: null,
    head: null,
    visibilityState: 'visible',
    _handlers: {},
    addEventListener(type, fn) { (doc._handlers[type] ||= []).push(fn); },
    getElementById(id) { return id === 'GameCanvas' ? rec.canvas : null; },
    createElement() { return { id: '', textContent: '', appendChild() {} }; },
  };
  const canvas = makeTarget('canvas', 'GameCanvas');
  const outside = makeTarget('outside');            // 非 canvas、非面板（模拟负载里的覆盖元素）
  const panel = makeTarget('panel', 'gp-overlay');  // GP 面板
  const f1hint = makeTarget('f1hint', '', ['gp-f1-hint']);       // 负载的提示条（pointer-events:auto + click）
  const recovery = makeTarget('recovery', '', ['gp-recovery-screen']); // 启动失败恢复界面（全屏）
  const body = makeTarget('body');
  body.appendChild = (node) => { styleTags.push(node); };
  doc.body = body;
  panel.parentElement = body;
  outside.parentElement = body;
  canvas.parentElement = body;
  f1hint.parentElement = body;
  recovery.parentElement = body;

  rec = { events, canvas, outside, panel, f1hint, recovery, body, doc, styleTags, nativeCalls, ls: null };

  const nativeStorage = {
    saveToNative: (k, v) => { nativeCalls.push({ k, v }); return Promise.resolve(); },
    persistedKeys: () => Promise.resolve([]),
    loadFromNative: () => Promise.resolve(''),
    saveToNativeSync: () => 0,
  };

  const win = {
    NativeStorage: nativeStorage,
    _handlers: {},
    addEventListener(type, fn) { (win._handlers[type] ||= []).push(fn); },
    getComputedStyle(node) { return (node && node._cs) || { position: "static", pointerEvents: "auto", display: "block" }; },
  };
  const sandbox = {
    document: doc,
    window: win,
    localStorage: { _m: new Map(), getItem(k) { return this._m.has(k) ? this._m.get(k) : null; }, setItem(k, v) { this._m.set(k, String(v)); }, removeItem(k) { this._m.delete(k); } },
    console: { log: () => {}, info: () => {}, warn: () => {}, error: () => {}, debug: () => {} },
    setTimeout(fn, ms) { const id = seq++; timers.push({ id, at: now + (ms || 0), fn }); return id; },
    clearTimeout(id) { const i = timers.findIndex((t) => t.id === id); if (i >= 0) timers.splice(i, 1); },
    // 假 rAF：挂在假时钟上（16ms），这样 tick() 能驱动它
    requestAnimationFrame(fn) { const id = seq++; timers.push({ id, at: now + 16, fn }); return id; },
    cancelAnimationFrame(id) { const i = timers.findIndex((t) => t.id === id); if (i >= 0) timers.splice(i, 1); },
    setInterval() { return 0; },
    clearInterval() {},
    MouseEvent: class MouseEvent { constructor(type, init) { Object.assign(this, { type }, init); } },
    WheelEvent: class WheelEvent { constructor(type, init) { Object.assign(this, { type }, init); } },
  };
  sandbox.window.__proto__ = sandbox;
  rec.ls = sandbox.localStorage;
  sandbox.globalThis = sandbox;
  vm.createContext(sandbox);
  vm.runInContext(source, sandbox);

  /** 推进假时钟（按到期顺序执行定时器） */
  function tick(ms) {
    const until = now + ms;
    for (let guard = 0; guard < 1000; guard++) {
      const due = timers.filter((t) => t.at <= until).sort((a, b) => a.at - b.at || a.id - b.id)[0];
      if (!due) break;
      timers.splice(timers.indexOf(due), 1);
      now = due.at;
      due.fn();
    }
    now = until;
  }

  /** 派发一个触摸事件到 document 上的处理器 */
  function fire(type, { target, points, changed }) {
    const handler = (doc._handlers[type] || [])[0];
    if (!handler) throw new Error('没有 ' + type + ' 处理器');
    const mk = (p) => ({ identifier: p.id, screenX: p.x, screenY: p.y, clientX: p.x, clientY: p.y, target });
    const touchList = points.map(mk);
    // changed=本次新增/抬起的手指；touchstart 默认"全部都是新按下的"，其它事件默认第一个
    const changedPoints = changed || (type === 'touchstart' ? points : points.slice(0, 1));
    const ev = {
      type,
      target,
      touches: touchList,
      changedTouches: changedPoints.map(mk),
      cancelable: true,
      preventDefault() {},
      stopPropagation() {},
    };
    handler(ev);
  }

  /** 触发 window 上的事件（如 blur） */
  function fireWindow(type) {
    for (const fn of (win._handlers[type] || [])) fn({ type });
  }

  return {
    tick, fire, fireWindow, events, canvas, outside, panel, f1hint, recovery, styleTags,
    ls: rec.ls,
    doc,
    fireDoc: (type) => { for (const fn of (doc._handlers[type] || [])) fn({ type }); },
    nativeSaveCount: () => rec.nativeCalls.length,
    lastNativeValue: (k) => {
      for (let i = rec.nativeCalls.length - 1; i >= 0; i--) {
        if (rec.nativeCalls[i].k === k) { return rec.nativeCalls[i].v; }
      }
      return undefined;
    },
  };
}

const results = [];
function test(name, fn) {
  try { fn(); results.push({ name, ok: true }); }
  catch (e) { results.push({ name, ok: false, err: e.message }); }
}
const p = (id, x, y) => ({ id, x, y });
const typesOf = (events) => events.map((e) => e.type);

// ---------- 契约 1：touchcancel 之后必须补出 mouseup ----------
test('① touchcancel 后必须有 mouseup（按下已派发的情况下）', () => {
  const m = loadMachine();
  m.fire('touchstart', { target: m.canvas, points: [p(1, 10, 10)] });
  m.tick(50);                       // 让延迟的 mousedown 落地
  assert.ok(typesOf(m.events).includes('mousedown'), '应先有 mousedown');
  m.fire('touchcancel', { target: m.canvas, points: [] });
  m.tick(50);
  assert.ok(typesOf(m.events).includes('mouseup'), 'touchcancel 后必须有 mouseup');
});

// ---------- 契约 2：短于 DELAY 的轻点必须合成完整点击 ----------
test('② 短于 16ms 的轻点必须有 mousedown + mouseup，且 down 在前', () => {
  const m = loadMachine();
  m.fire('touchstart', { target: m.canvas, points: [p(1, 20, 20)] });
  m.tick(5);                        // 早于 DELAY_TIME
  m.fire('touchend', { target: m.canvas, points: [] });
  m.tick(50);
  const t = typesOf(m.events);
  assert.ok(t.includes('mousedown'), '轻点也必须补出 mousedown');
  assert.ok(t.includes('mouseup'), '轻点必须有 mouseup');
  assert.ok(t.indexOf('mousedown') < t.lastIndexOf('mouseup'), 'down 必须先于 up');
});

// ---------- 契约 3：从游戏区拖到面板上松手，仍然要发 mouseup ----------
test('③ 拖到 GP 面板上松手仍须发 mouseup', () => {
  const m = loadMachine();
  m.fire('touchstart', { target: m.canvas, points: [p(1, 30, 30)] });
  m.tick(50);
  assert.ok(typesOf(m.events).includes('mousedown'));
  // 松手时 target 变成面板元素 —— 这正是当初漏发 up 的场景
  m.fire('touchend', { target: m.panel, points: [] });
  m.tick(50);
  assert.ok(typesOf(m.events).includes('mouseup'), '跨元素松手必须补上 mouseup');
});

// ---------- 契约 4：多指手势不得多发 down / up ----------
test('④ 第二根手指落下不得再发 mousedown，全指抬起只发一次 mouseup', () => {
  const m = loadMachine();
  m.fire('touchstart', { target: m.canvas, points: [p(1, 40, 40)] });
  m.tick(50);
  const downAfterFirst = typesOf(m.events).filter((x) => x === 'mousedown').length;
  assert.equal(downAfterFirst, 1, '第一根手指应恰好一个 mousedown');
  // 第二根手指落下（双指滚动的手势起点）——按"仅第二指是新增"建模
  m.fire('touchstart', { target: m.canvas, points: [p(1, 40, 40), p(2, 90, 140)], changed: [p(2, 90, 140)] });
  m.tick(50);
  assert.equal(m.events.filter((e) => e.type === 'mousedown' && e.button === 0).length, 1, '第二根手指不得再发左键 mousedown');
  // 多指升级时必须把已发出的左键按下收尾（v2 语义）
  assert.equal(m.events.filter((e) => e.type === 'mouseup' && e.button === 0).length, 1, '升级为多指时应补一次左键 mouseup');
  // 抬起第一根（还剩一根）
  m.fire('touchend', { target: m.canvas, points: [p(2, 90, 140)] });
  m.tick(50);
  // 全部抬起
  m.fire('touchend', { target: m.canvas, points: [] });
  m.tick(50);
  assert.equal(m.events.filter((e) => e.type === 'mouseup' && e.button === 0).length, 1, '全指抬起不得重复发左键 mouseup');
});

// ---------- 契约 5：合成鼠标事件必须打在 #GameCanvas 上（B1，当前预期失败）----------
test('⑤ 落点不是 canvas 时，合成事件仍须派发到 #GameCanvas', () => {
  const m = loadMachine();
  m.fire('touchstart', { target: m.outside, points: [p(1, 50, 50)] });
  m.tick(50);
  m.fire('touchend', { target: m.outside, points: [] });
  m.tick(50);
  const bad = m.events.filter((e) => e.to === 'outside');
  assert.equal(bad.length, 0, '不应有任何合成事件打到非 canvas 元素（实际: ' + JSON.stringify(bad) + '）');
});

// ---------- 契约 6：负载的覆盖元素必须原样放行（不翻译、不 consume）----------
test('⑥ gp-f1-hint / gp-recovery-screen 上的触摸必须原样放行', () => {
  for (const [name, el] of [['gp-f1-hint', 'f1hint'], ['gp-recovery-screen', 'recovery']]) {
    const m = loadMachine();
    const target = m[el];
    m.fire('touchstart', { target, points: [p(1, 60, 60)] });
    m.tick(60);
    m.fire('touchmove', { target, points: [p(1, 70, 70)] });
    m.tick(60);
    m.fire('touchend', { target, points: [] });
    m.tick(60);
    assert.equal(m.events.length, 0, name + ' 上不应产生任何合成鼠标事件（实际: ' + JSON.stringify(m.events) + '）');
  }
});

// ---------- 契约 12：第三方模组浮层（GE Plus 胶囊）必须原样放行 ----------
// 背景（2026-11-30）：GE Plus 的 #ge-plus-fab 自带 touchstart/touchend/click；
// 若被翻译成游戏点击，胶囊就点不动（真实故障）。
test('⑫ 模组浮层（#ge-plus-fab / data-gp-ui）上的触摸必须原样放行', () => {
  for (const [name, id] of [['ge-plus-fab', 'ge-plus-fab'], ['gep- 前缀', 'gep-foo']]) {
    const m = loadMachine();
    const el = makeTarget(name, id);
    el.parentElement = m.body;
    m.fire('touchstart', { target: el, points: [p(1, 60, 60)] });
    m.tick(60);
    m.fire('touchend', { target: el, points: [] });
    m.tick(60);
    assert.equal(m.events.length, 0, name + ' 上不应产生合成鼠标事件（实际: ' + JSON.stringify(m.events) + '）');
  }
  // 显式契约：带 data-gp-ui 的任意元素同样放行
  const m2 = loadMachine();
  const el2 = makeTarget('mod-ui');
  el2.parentElement = m2.body;
  el2.hasAttribute = (n) => n === 'data-gp-ui';
  m2.fire('touchstart', { target: el2, points: [p(1, 10, 10)] });
  m2.tick(60);
  m2.fire('touchend', { target: el2, points: [] });
  m2.tick(60);
  assert.equal(m2.events.length, 0, 'data-gp-ui 元素上不应产生合成鼠标事件');
});
// ---------- 契约 13：固定定位的模组浮层（任意 id）也必须放行 ----------
// 依据：24 个 JS 模组里有多个自建 position:fixed HUD；不按 id 白名单，而按"fixed + 可交互"判定。
test('⑬ position:fixed 的可交互浮层必须放行（pointer-events:none 的不放行）', () => {
  const mk = (cs) => {
    const m = loadMachine();
    const el = makeTarget('mod-hud', 'some-mod-hud');
    el.parentElement = m.body;
    el._cs = cs;
    return { m, el };
  };
  {
    const { m, el } = mk({ position: 'fixed', pointerEvents: 'auto', display: 'block' });
    m.fire('touchstart', { target: el, points: [p(1, 50, 50)] });
    m.tick(60);
    m.fire('touchend', { target: el, points: [] });
    m.tick(60);
    assert.equal(m.events.length, 0, 'fixed 可交互浮层上不应产生合成鼠标事件');
  }
  {
    const { m, el } = mk({ position: 'fixed', pointerEvents: 'none', display: 'block' });
    m.fire('touchstart', { target: el, points: [p(1, 50, 50)] });
    m.tick(60);
    assert.ok(m.events.length > 0, 'pointer-events:none 的装饰层不应放行（应翻译成游戏点击）');
  }
});
// ---------- 契约 14：双指轻点 = 右键（滚动不算） ----------
test('⑭ 双指轻点应合成右键（button=2）；双指拖动应只发 wheel', () => {
  {
    const m = loadMachine();
    m.fire('touchstart', { target: m.canvas, points: [p(1, 100, 100), p(2, 140, 100)] });
    m.tick(60);
    m.fire('touchend', { target: m.canvas, points: [] });
    m.tick(60);
    const downs = m.events.filter((e) => e.type === 'mousedown' && e.button === 2);
    const ups = m.events.filter((e) => e.type === 'mouseup' && e.button === 2);
    assert.equal(downs.length, 1, '双指轻点应恰好一次右键 mousedown（实际: ' + JSON.stringify(m.events) + '）');
    assert.equal(ups.length, 1, '双指轻点应恰好一次右键 mouseup');
  }
  {
    const m = loadMachine();
    m.fire('touchstart', { target: m.canvas, points: [p(1, 100, 100), p(2, 140, 100)] });
    m.tick(60);
    m.fire('touchmove', { target: m.canvas, points: [p(1, 100, 160), p(2, 140, 160)] });
    m.tick(60);
    m.fire('touchend', { target: m.canvas, points: [] });
    m.tick(60);
    const rightDowns = m.events.filter((e) => e.type === 'mousedown' && e.button === 2);
    assert.equal(rightDowns.length, 0, '双指拖动（滚动）不应产生右键');
    assert.ok(m.events.some((e) => e.type === 'wheel'), '双指拖动应产生 wheel');
  }
});
// ---------- 契约 15~19：v2 触摸状态机 ----------
test('⑮ 多指升级必须收尾左键态（已发出→补 up；未发出→静默取消）', () => {
  // A：左键 down 已发出
  {
    const m = loadMachine();
    m.fire('touchstart', { target: m.canvas, points: [p(1, 40, 40)] });
    m.tick(50);
    assert.equal(m.events.filter((e) => e.type === 'mousedown' && e.button === 0).length, 1, '单指应先有左键 down');
    m.fire('touchstart', { target: m.canvas, points: [p(1, 40, 40), p(2, 90, 140)], changed: [p(2, 90, 140)] });
    m.tick(50);
    const leftUps = m.events.filter((e) => e.type === 'mouseup' && e.button === 0);
    assert.equal(leftUps.length, 1, '升级为多指应补一次左键 up');
    m.fire('touchend', { target: m.canvas, points: [] });
    m.tick(60);
    const rightDowns = m.events.filter((e) => e.type === 'mousedown' && e.button === 2);
    assert.equal(rightDowns.length, 1, '双指轻点仍应产生右键');
    const upIdx = m.events.findIndex((e) => e.type === 'mouseup' && e.button === 0);
    const rdIdx = m.events.findIndex((e) => e.type === 'mousedown' && e.button === 2);
    assert.ok(upIdx < rdIdx, '左键 up 必须早于右键 down');
  }
  // B：左键 down 尚未发出（16ms 内落第二指）
  {
    const m = loadMachine();
    m.fire('touchstart', { target: m.canvas, points: [p(1, 40, 40)] });
    m.fire('touchstart', { target: m.canvas, points: [p(1, 40, 40), p(2, 90, 140)], changed: [p(2, 90, 140)] });
    m.tick(60);
    m.fire('touchend', { target: m.canvas, points: [] });
    m.tick(60);
    assert.equal(m.events.filter((e) => (e.type === 'mousedown' || e.type === 'mouseup') && e.button === 0).length, 0, '未满 16ms 时不得补发左键 down/up');
    assert.equal(m.events.filter((e) => e.type === 'mousedown' && e.button === 2).length, 1, '仍应有右键');
  }
});

test('⑯ 松手前的最后一条 move 必须先派发（不能丢）', () => {
  const m = loadMachine();
  m.fire('touchstart', { target: m.canvas, points: [p(1, 40, 40)] });
  m.tick(50);
  m.fire('touchmove', { target: m.canvas, points: [p(1, 80, 80)] });   // 位移超过 3px
  m.fire('touchend', { target: m.canvas, points: [] });
  m.tick(60);
  const moves = m.events.filter((e) => e.type === 'mousemove');
  const lastUp = m.events.map((e) => e.type).lastIndexOf('mouseup');
  const lastMove = m.events.map((e) => e.type).lastIndexOf('mousemove');
  assert.ok(moves.length >= 2, '应至少两条 move（起点 + 松手前补发），实际 ' + moves.length);
  assert.ok(lastMove >= 0 && lastMove < lastUp, '最后一条 move 必须早于 mouseup');
});

test('⑰ 多指混合不得篡改手势归属', () => {
  // A：第一指在画布，第二指落在面板上 ⇒ 仍按画布处理
  {
    const m = loadMachine();
    m.fire('touchstart', { target: m.canvas, points: [p(1, 40, 40)] });
    m.tick(50);
    m.fire('touchstart', { target: m.panel, points: [p(1, 40, 40), p(2, 200, 200)], changed: [p(2, 200, 200)] });
    m.tick(60);
    m.fire('touchend', { target: m.panel, points: [] });
    m.tick(60);
    assert.ok(m.events.length > 0, '归属应保持为画布（仍有合成事件）');
  }
  // B：第一指在面板，第二指落在画布 ⇒ 整段放行（0 个合成事件）
  {
    const m = loadMachine();
    m.fire('touchstart', { target: m.panel, points: [p(1, 200, 200)] });
    m.tick(50);
    m.fire('touchstart', { target: m.canvas, points: [p(1, 200, 200), p(2, 40, 40)], changed: [p(2, 40, 40)] });
    m.tick(60);
    m.fire('touchend', { target: m.canvas, points: [] });
    m.tick(60);
    assert.equal(m.events.length, 0, '面板手势整段放行，不应有任何合成事件（实际: ' + JSON.stringify(m.events) + '）');
  }
});

test('⑱ 三指及以上：consume 但零合成事件', () => {
  const m = loadMachine();
  m.fire('touchstart', { target: m.canvas, points: [p(1, 40, 40), p(2, 120, 40), p(3, 200, 40)] });
  m.tick(60);
  m.fire('touchmove', { target: m.canvas, points: [p(1, 40, 90), p(2, 120, 90), p(3, 200, 90)] });
  m.tick(60);
  m.fire('touchend', { target: m.canvas, points: [] });
  m.tick(60);
  assert.equal(m.events.length, 0, '三指不得产生任何合成事件（实际: ' + JSON.stringify(m.events) + '）');
});

test('⑲ 快速连点：上一次的 mouseup 必须先于下一次 mousedown', () => {
  const m = loadMachine();
  m.fire('touchstart', { target: m.canvas, points: [p(1, 40, 40)] });
  m.tick(20);                                   // 第一跳 down 已发出
  m.fire('touchend', { target: m.canvas, points: [] });   // up 进入 16ms 延迟队列
  m.fire('touchstart', { target: m.canvas, points: [p(1, 41, 41)] });  // 立刻下一跳
  m.tick(80);
  m.fire('touchend', { target: m.canvas, points: [] });
  m.tick(80);
  const seq = m.events.map((e) => e.type + (e.button === 0 || e.button === undefined ? '' : ':b' + e.button));
  const downs = m.events.filter((e) => e.type === 'mousedown' && e.button === 0);
  const ups = m.events.filter((e) => e.type === 'mouseup' && e.button === 0);
  assert.equal(downs.length, 2, '两次点击应有两次左键 down（实际 ' + JSON.stringify(seq) + '）');
  assert.equal(ups.length, 2, '两次点击应有两次左键 up');
  const firstUp = m.events.findIndex((e) => e.type === 'mouseup' && e.button === 0);
  const secondDown = m.events.map((e) => e.type + (e.button || 0)).lastIndexOf('mousedown0');
  assert.ok(firstUp < secondDown, '第一次 up 必须早于第二次 down（实际 ' + JSON.stringify(seq) + '）');
});
// ---------- 契约 7：touch-action 兜底样式必须被注入（幂等由 getElementById 保证）----------
test('⑦ 必须给游戏容器注入 touch-action:none 兜底样式', () => {
  const m = loadMachine();
  assert.equal(m.styleTags.length, 1, '应恰好注入一个 style 标签（实际 ' + m.styleTags.length + '）');
  const css = String(m.styleTags[0].textContent || '');
  assert.ok(css.indexOf('touch-action:none') >= 0, '样式内容应含 touch-action:none，实际: ' + css);
  assert.ok(css.indexOf('#GameCanvas') >= 0, '样式应命中 #GameCanvas，实际: ' + css);
});

// ---------- 契约 8：window blur 必须释放按下态 ----------
test('⑧ window blur 时必须释放按下态（补 mouseup）', () => {
  const m = loadMachine();
  m.fire('touchstart', { target: m.canvas, points: [p(1, 80, 80)] });
  m.tick(50);
  assert.ok(typesOf(m.events).includes('mousedown'), '应先有 mousedown');
  m.fireWindow('blur');
  m.tick(50);
  assert.ok(typesOf(m.events).includes('mouseup'), 'blur 后必须补 mouseup');
});

// ---------- 契约 9：同一个键写相同值，不得重复镜像到原生（P0 去重）----------
test('⑨ 同一键写入相同值只镜像一次，值变化后必须再镜像', () => {
  const m = loadMachine();
  m.ls.setItem('PvZ2_Settings', 'A');
  m.ls.setItem('PvZ2_Settings', 'A');
  m.ls.setItem('PvZ2_Settings', 'A');
  m.tick(300);
  assert.equal(m.nativeSaveCount(), 1, '相同值重复写只应镜像一次（实际 ' + m.nativeSaveCount() + ' 次）');
  m.ls.setItem('PvZ2_Settings', 'B');
  m.tick(300);
  assert.equal(m.nativeSaveCount(), 2, '值变化后必须再镜像一次（实际 ' + m.nativeSaveCount() + ' 次）');
  // 非白名单键不该镜像
  m.ls.setItem('__not_persisted__', 'X');
  m.tick(300);
  assert.equal(m.nativeSaveCount(), 2, '非白名单键不得镜像');
});

// ---------- 契约 10：节流窗口内同键连写不同值 ⇒ 只镜像一次（最新值）----------
test('⑩ 节流窗口内同键连写不同值只镜像一次，且是最新值', () => {
  const m = loadMachine();
  m.ls.setItem('PvZ2_PlayerProperties', 'v1');
  m.tick(5);
  m.ls.setItem('PvZ2_PlayerProperties', 'v2');
  m.tick(5);
  m.ls.setItem('PvZ2_PlayerProperties', 'v3');
  assert.equal(m.nativeSaveCount(), 0, '节流窗口内不应立刻镜像');
  m.tick(300);
  assert.equal(m.nativeSaveCount(), 1, '一个窗口内只应镜像一次（实际 ' + m.nativeSaveCount() + '）');
  assert.equal(m.lastNativeValue('PvZ2_PlayerProperties'), 'v3', '镜像的必须是最新值');
});

// ---------- 契约 11：页面隐藏时必须把待发的刷出去 ----------
test('⑪ visibilitychange(hidden) 必须把待发镜像刷出去', () => {
  const m = loadMachine();
  m.ls.setItem('PvZ2_PlayerProperties', 'pending');
  assert.equal(m.nativeSaveCount(), 0, '此时还应在待发状态');
  m.doc.visibilityState = 'hidden';
  m.fireDoc('visibilitychange');
  assert.equal(m.nativeSaveCount(), 1, '隐藏时必须补发（实际 ' + m.nativeSaveCount() + '）');
  assert.equal(m.lastNativeValue('PvZ2_PlayerProperties'), 'pending', '补发的必须是待发值');
});

// ---------- 汇总 ----------
let failed = 0;
for (const r of results) {
  if (r.ok) console.log('  PASS  ' + r.name);
  else { failed++; console.log('  FAIL  ' + r.name + '\n        → ' + r.err); }
}
console.log(`\n  ${results.length - failed}/${results.length} 通过`);
process.exit(failed === 0 ? 0 : 1);
