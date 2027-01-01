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
      rec.events.push({
        type: ev.type, to: name, button: ev.button, buttons: ev.buttons, deltaY: ev.deltaY,
        clientX: ev.clientX, clientY: ev.clientY, at: rec && rec.now ? rec.now() : 0
      });
      return true;
    },
  };
  return el;
}

/** 每次 loadMachine() 重建的记录器与假时钟 */
let rec = null;

function loadMachine(opts = {}) {
  const events = [];
  const timers = [];
  let now = 0;
  let seq = 1;
  let frameMs = 16;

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

  rec = { events, canvas, outside, panel, f1hint, recovery, body, doc, styleTags, nativeCalls, ls: null, now: () => now };

  const nativeStorage = {
    saveToNative: (k, v) => { nativeCalls.push({ k, v }); return Promise.resolve(); },
    persistedKeys: () => Promise.resolve([]),
    loadFromNative: () => Promise.resolve(''),
    saveToNativeSync: () => 0,
  };

  const win = {
    NativeStorage: nativeStorage,
    __pvzGameClickCooldownDisabled: opts.cooldownDisabled === true,
    _handlers: {},
    addEventListener(type, fn) { (win._handlers[type] ||= []).push(fn); },
    getComputedStyle(node) { return (node && node._cs) || { position: "static", pointerEvents: "auto", display: "block" }; },
  };
  const sandbox = {
    document: doc,
    window: win,
    localStorage: { _m: new Map(), getItem(k) { return this._m.has(k) ? this._m.get(k) : null; }, setItem(k, v) { this._m.set(k, String(v)); }, removeItem(k) { this._m.delete(k); } },
    console: { log: () => {}, info: () => {}, warn: () => {}, error: () => {}, debug: () => {} },
    // 触摸层用 performance.now() 做实际时间下限；与假时钟 tick() 共用同一时间轴。
    performance: { now: () => now },
    setTimeout(fn, ms) { const id = seq++; timers.push({ id, at: now + (ms || 0), fn }); return id; },
    clearTimeout(id) { const i = timers.findIndex((t) => t.id === id); if (i >= 0) timers.splice(i, 1); },
    // 假 rAF：挂在假时钟上（16ms），这样 tick() 能驱动它
    requestAnimationFrame(fn) { const id = seq++; timers.push({ id, at: now + frameMs, fn }); return id; },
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
  function fire(type, { target, points, changed, path }) {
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
    if (path) ev.composedPath = () => path;
    handler(ev);
  }

  /** 触发 window 上的事件（如 blur） */
  function fireWindow(type) {
    for (const fn of (win._handlers[type] || [])) fn({ type });
  }

  return {
    tick, fire, fireWindow, events, canvas, outside, panel, f1hint, recovery, styleTags,
    setFrameMs(ms) { frameMs = ms; },
    now: () => now,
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
// ---------- 契约 33：open Shadow DOM 模组面板 ----------
// 实例：光源模组的 #pvz-natural-light-controls 是 fixed + pointer-events:none 的 open Shadow DOM 宿主，
// 真正可点的按钮/面板在 shadow 内；事件 target 被重定向到宿主，父链走不进 shadow 树。
test('㉝ 固定 open Shadow DOM 内的可交互控件必须放行（宿主 pointer-events:none 也可以）', () => {
  const mk = (deepCs) => {
    const m = loadMachine();
    const host = makeTarget('shadow-host', 'pvz-natural-light-controls');
    host.parentElement = m.body;
    host._cs = { position: 'fixed', pointerEvents: 'none', display: 'block' };
    host.shadowRoot = { mode: 'open' };
    const deep = makeTarget('nl-panel-control', 'nl-tab-common');
    deep.parentElement = null; // shadow root 直接宿主没有 light DOM parentElement
    deep._cs = deepCs;
    return { m, host, deep, path: [deep, host.shadowRoot, host, m.body] };
  };
  {
    const { m, host, path } = mk({ position: 'absolute', pointerEvents: 'auto', display: 'block' });
    m.fire('touchstart', { target: host, points: [p(1, 70, 70)], path });
    m.tick(60);
    m.fire('touchend', { target: host, points: [], path });
    m.tick(60);
    assert.equal(m.events.length, 0, 'Shadow DOM 内的真实控件应原样放行，不能合成到游戏画布');
  }
  {
    const { m, host, path } = mk({ position: 'absolute', pointerEvents: 'none', display: 'block' });
    m.fire('touchstart', { target: host, points: [p(1, 70, 70)], path });
    m.tick(60);
    assert.ok(m.events.length > 0, '深层目标 pointer-events:none 不是可交互控件，仍应翻译成游戏输入');
  }
});
// ---------- 契约 20：画布容器即使 position:fixed 也必须按游戏输入处理（配置表短路）----------
test('⑳ 画布容器 fixed 时仍翻译，不得被放行规则误伤', () => {
  const m = loadMachine();
  m.canvas._cs = { position: 'fixed', pointerEvents: 'auto', display: 'block' };
  m.fire('touchstart', { target: m.canvas, points: [p(1, 60, 60)] });
  m.tick(60);
  m.fire('touchend', { target: m.canvas, points: [] });
  m.tick(60);
  assert.ok(m.events.length > 0, '画布自身必须短路为游戏输入（实际 0 个合成事件）');
  assert.ok(m.events.some((e) => e.type === 'mousedown' && e.button === 0), '应产生左键 down');
});
test('㉑ 输入类元素放行；普通 static div 必须翻译', () => {
  {
    const m = loadMachine();
    const el = makeTarget('input-el', 'login-input');
    el.tagName = 'INPUT';
    el.parentElement = m.body;
    m.fire('touchstart', { target: el, points: [p(1, 30, 30)] });
    m.tick(60);
    m.fire('touchend', { target: el, points: [] });
    m.tick(60);
    assert.equal(m.events.length, 0, 'INPUT 上的触摸必须原样放行');
  }
  {
    const m = loadMachine();
    const el = makeTarget('plain-div', 'plain');
    el.parentElement = m.body;
    m.fire('touchstart', { target: el, points: [p(1, 30, 30)] });
    m.tick(60);
    m.fire('touchend', { target: el, points: [] });
    m.tick(60);
    assert.ok(m.events.length > 0, '普通 static div 应被翻译成游戏事件');
  }
});// ---------- 契约 14：双指轻点 = 右键（滚动不算） ----------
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

// ---------- 契约 22~27：游戏按帧冷却下的合成按钮节流（2026-12-18）----------
test('㉒ 快速轻点：down 后必须等满 3 个 rAF 且至少 40ms 才发 up', () => {
  const m = loadMachine();
  m.fire('touchstart', { target: m.canvas, points: [p(1, 30, 30)] });
  m.tick(5);                        // 早于 16ms 初始按下延迟
  m.fire('touchend', { target: m.canvas, points: [] });
  const downs = () => m.events.filter((e) => e.type === 'mousedown' && e.button === 0);
  const ups = () => m.events.filter((e) => e.type === 'mouseup' && e.button === 0);
  assert.equal(downs().length, 1, '应在松手时补发 down');
  assert.equal(ups().length, 0, '松手瞬间不得立即发 up');
  m.tick(15);                       // t=20，首个 rAF(21) 尚未到
  assert.equal(ups().length, 0, '未满 3 帧不得发 up');
  m.tick(16);                       // t=36，第 1 帧 21
  assert.equal(ups().length, 0, '第 1 帧后不得发 up');
  m.tick(16);                       // t=52，第 2 帧 37
  assert.equal(ups().length, 0, '第 2 帧后不得发 up');
  m.tick(2);                        // t=54，第 3 帧 53
  assert.equal(ups().length, 1, '第 3 帧且 >=40ms 后应发 up');
  assert.ok(ups()[0].at - downs()[0].at >= 48, 'down/up 间隔应至少 3 个 16ms rAF（实际 ' + (ups()[0].at - downs()[0].at) + 'ms）');
});

test('㉓ 低帧率：rAF 间隔拉长到 80ms 时，up 自动延后到 3 帧后', () => {
  const m = loadMachine();
  m.setFrameMs(80);
  m.fire('touchstart', { target: m.canvas, points: [p(1, 30, 30)] });
  m.tick(20);                       // down 在 16ms 发出，t=20
  const downs = () => m.events.filter((e) => e.type === 'mousedown' && e.button === 0);
  const ups = () => m.events.filter((e) => e.type === 'mouseup' && e.button === 0);
  assert.equal(downs().length, 1, '20ms 时应已有一次 down');
  m.fire('touchend', { target: m.canvas, points: [] });
  m.tick(100);                      // t=120，第 1 个 rAF 在 96
  assert.equal(ups().length, 0, '低帧率第 1 帧后不得发 up');
  m.tick(90);                       // t=210，第 2 个 rAF 在 176
  assert.equal(ups().length, 0, '低帧率第 2 帧后不得发 up');
  m.tick(60);                       // t=270，第 3 个 rAF 在 256
  assert.equal(ups().length, 1, '第 3 个慢帧后应发 up');
  assert.ok(ups()[0].at - downs()[0].at >= 240, '80ms 帧下应按 3 帧延后（实际 ' + (ups()[0].at - downs()[0].at) + 'ms）');
});

test('㉔ 快速连点：旧 up 未发时新手势排队，up 后重新等闸门且新起点 move 不抢在旧 up 前', () => {
  const m = loadMachine();
  m.fire('touchstart', { target: m.canvas, points: [p(1, 40, 40)] });
  m.tick(20);                       // 第 1 次 down 在 16ms 发出，t=20
  m.fire('touchend', { target: m.canvas, points: [] });       // 第 1 次 up 入队
  m.fire('touchstart', { target: m.canvas, points: [p(1, 41, 41)] });  // 立刻跳下一跳：新起点 move 应为屏障
  m.tick(80);                       // t=100：up1@64、屏障 move@64；down2 需等 up1 后的 3 帧(112)
  let downs = m.events.filter((e) => e.type === 'mousedown' && e.button === 0);
  const up1 = m.events.find((e) => e.type === 'mouseup' && e.button === 0);
  assert.equal(downs.length, 1, 't=100 时第 2 枚 down 不应提前发出');
  assert.ok(up1, '第 1 枚 up 应在 t=64 发出');
  m.tick(12);                       // t=112：up1 后第 3 帧
  downs = m.events.filter((e) => e.type === 'mousedown' && e.button === 0);
  assert.equal(downs.length, 2, 'up1 后等满闸门应发第 2 枚 down');
  assert.ok(downs[1].at - up1.at >= 48, 'up → 下一枚 down 也需至少 3 个 16ms rAF（实际 ' + (downs[1].at - up1.at) + 'ms）');
  const barrierMove = m.events.find((e) => e.type === 'mousemove' && e.at >= up1.at && e.at < downs[1].at);
  assert.ok(barrierMove, '新起点 move 必须排在旧 up 之后、新 down 之前');
});

test('㉕ 松手时已满足最短窗口：up 同步立即发出，不再额外等 16ms', () => {
  const m = loadMachine();
  m.fire('touchstart', { target: m.canvas, points: [p(1, 30, 30)] });
  m.tick(100);                      // down 在 16ms 发出，到 100ms 已过 3 帧 + 40ms
  m.fire('touchend', { target: m.canvas, points: [] });
  const up = m.events.find((e) => e.type === 'mouseup' && e.button === 0);
  assert.ok(up, '满足窗口后松手应已有 up，无需再 tick');
  assert.equal(up.at, 100, 'up 应在 touchend 当时(100ms)发出（实际 ' + up.at + 'ms）');
});

test('㉖ 双指滚动发出 wheel 后，紧接单指点击的 down 也要等按钮闸门', () => {
  const m = loadMachine();
  m.fire('touchstart', { target: m.canvas, points: [p(1, 100, 100), p(2, 140, 100)] });
  m.tick(10);
  m.fire('touchmove', { target: m.canvas, points: [p(1, 100, 160), p(2, 140, 160)] });
  const wheel = m.events.find((e) => e.type === 'wheel');
  assert.ok(wheel, '双指拖动应发出 wheel');
  m.fire('touchend', { target: m.canvas, points: [] });
  m.fire('touchstart', { target: m.canvas, points: [p(1, 30, 30)] });   // 同刻开始单指点击
  m.tick(20);                       // t=30，首个 rAF(26) 后 1 帧
  assert.equal(m.events.filter((e) => e.type === 'mousedown' && e.button === 0).length, 0, 'wheel 后未满闸门不得发 down');
  m.tick(20);                       // t=50，第 2 帧(42)
  assert.equal(m.events.filter((e) => e.type === 'mousedown' && e.button === 0).length, 0, 'wheel 后第 2 帧仍不得发 down');
  m.tick(15);                       // t=65，第 3 帧(58)
  const down = m.events.find((e) => e.type === 'mousedown' && e.button === 0);
  assert.ok(down, '第 3 帧且 >=40ms 后应发 down');
  assert.ok(down.at - wheel.at >= 48, 'wheel → down 间隔应至少 3 个 16ms rAF（实际 ' + (down.at - wheel.at) + 'ms）');
});

test('㉗ 16ms 内 touchcancel：down 尚未发出则静默取消，不补幽灵点击', () => {
  const m = loadMachine();
  m.fire('touchstart', { target: m.canvas, points: [p(1, 30, 30)] });
  m.tick(5);
  m.fire('touchcancel', { target: m.canvas, points: [] });
  m.tick(100);
  assert.equal(m.events.filter((e) => e.type === 'mousedown' || e.type === 'mouseup').length, 0,
    '取消发生在 down 发出前，不应补出按钮事件（实际: ' + JSON.stringify(m.events) + '）');
});

// ---------- 契约 28~31：双指互斥状态机与拖拽连续 move（2026-12-18）----------
test('㉘ 双指死区内小幅移动：不发 wheel，松手仍只发右键', () => {
  const m = loadMachine();
  m.fire('touchstart', { target: m.canvas, points: [p(1, 100, 100), p(2, 140, 100)] });
  m.tick(10);
  m.fire('touchmove', { target: m.canvas, points: [p(1, 100, 105), p(2, 140, 105)] });   // 中点仅 +5px
  assert.equal(m.events.filter((e) => e.type === 'wheel').length, 0, '死区内不得发 wheel');
  m.fire('touchend', { target: m.canvas, points: [] });
  m.tick(80);                      // 右键 up 也要等满帧闸门
  assert.equal(m.events.filter((e) => e.type === 'wheel').length, 0, '松手后仍不应有 wheel');
  assert.equal(m.events.filter((e) => e.type === 'mousedown' && e.button === 2).length, 1, '仍应发一次右键 down');
  assert.equal(m.events.filter((e) => e.type === 'mouseup' && e.button === 2).length, 1, '仍应发一次右键 up');
});

test('㉙ 双指越过死区：首枚 wheel 包含累计位移，滚动后松手不再发右键', () => {
  const m = loadMachine();
  m.fire('touchstart', { target: m.canvas, points: [p(1, 100, 100), p(2, 140, 100)] });
  m.tick(10);
  m.fire('touchmove', { target: m.canvas, points: [p(1, 100, 106), p(2, 140, 106)] });   // 累计 +6，仍在死区
  assert.equal(m.events.filter((e) => e.type === 'wheel').length, 0, '累计 6px 不得提前滚动');
  m.fire('touchmove', { target: m.canvas, points: [p(1, 100, 114), p(2, 140, 114)] });   // 累计 +14，越过 12px 死区
  let wheels = m.events.filter((e) => e.type === 'wheel');
  assert.equal(wheels.length, 1, '越过死区应发首枚 wheel');
  assert.equal(wheels[0].deltaY, -56, '首枚 wheel 应包含从起点累计的 14px（deltaY = 14 × -4）');
  m.fire('touchmove', { target: m.canvas, points: [p(1, 100, 108), p(2, 140, 108)] });   // 反向 -6
  wheels = m.events.filter((e) => e.type === 'wheel');
  assert.equal(wheels.length, 2, '激活后反向移动仍应发 wheel');
  assert.equal(wheels[1].deltaY, 24, '反向 6px 应发 deltaY = -6 × -4 = +24');
  m.fire('touchend', { target: m.canvas, points: [] });
  m.tick(10);
  assert.equal(m.events.filter((e) => e.type === 'mousedown' && e.button === 2).length, 0, '滚动后松手不得再发右键');
});

test('㉚ 双指横向大位移：越过死区后不发 0 位移 wheel，也不误发右键', () => {
  const m = loadMachine();
  m.fire('touchstart', { target: m.canvas, points: [p(1, 100, 100), p(2, 140, 100)] });
  m.tick(10);
  m.fire('touchmove', { target: m.canvas, points: [p(1, 122, 100), p(2, 162, 100)] });   // 中点横向 +22，纵向不变
  m.fire('touchend', { target: m.canvas, points: [] });
  m.tick(20);
  assert.equal(m.events.filter((e) => e.type === 'wheel').length, 0, '纵向无变化不应发 0 位移 wheel');
  assert.equal(m.events.filter((e) => e.type === 'mousedown' && e.button === 2).length, 0, '横向越过死区后不得误发右键');
});

test('㊱ 双指滚动先把当前中点同步成鼠标位置，再发 wheel', () => {
  const m = loadMachine();
  m.fire('touchstart', { target: m.canvas, points: [p(1, 100, 100), p(2, 140, 100)] });
  m.tick(10);
  m.fire('touchmove', { target: m.canvas, points: [p(1, 100, 114), p(2, 140, 114)] });
  const wheelIndex = m.events.findIndex((e) => e.type === 'wheel');
  assert.ok(wheelIndex >= 0, '越过死区应发出 wheel');
  const syncMove = m.events.slice(0, wheelIndex).reverse().find((e) => e.type === 'mousemove');
  assert.ok(syncMove, 'wheel 前必须先把双指中点同步给游戏鼠标');
  assert.equal(syncMove.clientX, 120, '同步 move 的 X 必须是双指中点');
  assert.equal(syncMove.clientY, 114, '同步 move 的 Y 必须是双指中点');
  const moveCount = m.events.filter((e) => e.type === 'mousemove').length;
  m.fire('touchmove', { target: m.canvas, points: [p(1, 100, 120), p(2, 140, 120)] });
  assert.equal(m.events.filter((e) => e.type === 'wheel').length, 2, '中点未漂移超出死区时仍应继续滚动');
  assert.equal(m.events.filter((e) => e.type === 'mousemove').length, moveCount,
    '中点漂移未超过 12px 时不应每帧重复补 move');
});

test('㉛ 左键发出后的拖拽：小于 3px 的连续移动仍逐帧派发 move', () => {
  const m = loadMachine();
  m.fire('touchstart', { target: m.canvas, points: [p(1, 30, 30)] });
  m.tick(20);                       // 左键 down 在 16ms 已发出，进入拖拽
  const moveCount = () => m.events.filter((e) => e.type === 'mousemove').length;
  const startMoves = moveCount();
  m.fire('touchmove', { target: m.canvas, points: [p(1, 31, 30)] });   // 仅 +1px
  m.tick(16);
  assert.equal(moveCount(), startMoves + 1, '拖拽中 1px 位移应派发一条 move（旧 3px 阈值会吞掉）');
  m.fire('touchmove', { target: m.canvas, points: [p(1, 32, 31)] });   // 再 +1px
  m.tick(16);
  assert.equal(moveCount(), startMoves + 2, '连续小步拖动应逐帧继续派发 move');
  m.fire('touchend', { target: m.canvas, points: [] });
  m.tick(60);
});

test('㉜ 双指右键：定位 move 先于右键 down，右键 up 按帧闸门延后发送', () => {
  const m = loadMachine();
  m.fire('touchstart', { target: m.canvas, points: [p(1, 120, 100), p(2, 160, 100)] });
  m.tick(10);
  m.fire('touchend', { target: m.canvas, points: [] });
  const rightDowns = () => m.events.filter((e) => e.type === 'mousedown' && e.button === 2);
  const rightUps = () => m.events.filter((e) => e.type === 'mouseup' && e.button === 2);
  assert.equal(rightDowns().length, 1, '右键 down 应正常发出');
  assert.equal(rightUps().length, 0, '右键 up 不得与 down 同步连发');
  const moveIdx = m.events.findIndex((e) => e.type === 'mousemove');
  const rightDownIdx = m.events.findIndex((e) => e.type === 'mousedown' && e.button === 2);
  assert.ok(moveIdx >= 0 && moveIdx < rightDownIdx, '定位 move 必须先于右键 down');
  assert.equal(rightDowns()[0].at, 10, '右键 down 应在双击松手时立即发出');
  m.tick(20);                      // t=30，第 1 个 rAF(26)
  assert.equal(rightUps().length, 0, '右键 up 在第 1 帧后不得发出');
  m.tick(16);                      // t=46，第 2 个 rAF(42)
  assert.equal(rightUps().length, 0, '右键 up 在第 2 帧后不得发出');
  m.tick(16);                      // t=62，第 3 个 rAF(58)
  assert.equal(rightUps().length, 1, '右键 up 应在 3 帧且 >=40ms 后发出');
  assert.ok(rightUps()[0].at - rightDowns()[0].at >= 48,
    '右键 down→up 间隔应至少 3 个 16ms rAF（实际 ' + (rightUps()[0].at - rightDowns()[0].at) + 'ms）');
});



// ---------- 契约 34~35：触摸模式（游戏点击冷却已清零）不再走 3 帧闸门 ----------
test('㉞ 触摸模式：快速轻点不强制等 3 帧，松手当下立即补 down+up', () => {
  const m = loadMachine({ cooldownDisabled: true });
  m.fire('touchstart', { target: m.canvas, points: [p(1, 30, 30)] });
  m.tick(5);
  m.fire('touchend', { target: m.canvas, points: [] });
  const downs = m.events.filter((e) => e.type === 'mousedown' && e.button === 0);
  const ups = m.events.filter((e) => e.type === 'mouseup' && e.button === 0);
  assert.equal(downs.length, 1, '松手时应补发 down');
  assert.equal(ups.length, 1, '触摸模式松手应立即发 up（不得等 3 帧）');
  assert.equal(ups[0].at, downs[0].at, 'down/up 应在同一时刻派发（实际 ' + downs[0].at + '→' + ups[0].at + 'ms）');
});

test('㉟ 触摸模式：低帧率连续轻点立即全部派发，不积压到触摸结束后', () => {
  const m = loadMachine({ cooldownDisabled: true });
  m.setFrameMs(80);
  for (let i = 1; i <= 5; i++) {
    m.fire('touchstart', { target: m.canvas, points: [p(1, 30 + i, 30)] });
    m.tick(20);
    m.fire('touchend', { target: m.canvas, points: [] });
    const downs = m.events.filter((e) => e.type === 'mousedown' && e.button === 0).length;
    const ups = m.events.filter((e) => e.type === 'mouseup' && e.button === 0).length;
    assert.equal(downs, i, '第 ' + i + ' 次轻点的 down 应立即发出');
    assert.equal(ups, i, '第 ' + i + ' 次轻点的 up 应立即发出（不积压）');
  }
  const seq = typesOf(m.events).filter((t) => t === 'mousedown' || t === 'mouseup');
  for (let i = 0; i < seq.length; i += 2) {
    assert.equal(seq[i], 'mousedown', '事件必须成对且 down 在前');
    assert.equal(seq[i + 1], 'mouseup');
  }
});

// ---------- 汇总 ----------
let failed = 0;
for (const r of results) {
  if (r.ok) console.log('  PASS  ' + r.name);
  else { failed++; console.log('  FAIL  ' + r.name + '\n        → ' + r.err); }
}
console.log(`\n  ${results.length - failed}/${results.length} 通过`);
process.exit(failed === 0 ? 0 : 1);
