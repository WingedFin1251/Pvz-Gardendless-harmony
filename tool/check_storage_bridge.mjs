// storageBridge.js 的可执行契约测试（node:vm 载入真实文件 + 假时钟）
// 用法：node tool/check_touch_patch.mjs
// 目的：把 2026-10-06 修掉的四个回归固化成断言，防止改输入状态机时再次自己引入。
import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const here = path.dirname(fileURLToPath(import.meta.url));
const SRC = path.resolve(here, '../entry/src/main/resources/rawfile/storageBridge.js');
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

function loadMachine(opts = {}) {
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
    persistedKeys: () => Promise.resolve(JSON.stringify(Object.keys(opts.nativeValues || {}))),
    loadFromNative: (k) => Promise.resolve((opts.nativeValues || {})[k] || ''),
    saveToNativeSync: () => 0,
  };

  const win = {
    NativeStorage: nativeStorage,
    __gpLegacyScrollMigration: opts.legacyScrollMigration === true,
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

// ---------- 契约 9~11：localStorage → Preferences 镜像 ----------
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

async function asyncTest(name, fn) {
  try {
    await fn();
    results.push({ name, ok: true });
  } catch (e) {
    results.push({ name, ok: false, err: e.message });
  }
}
const delay = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

await asyncTest('⑫ 触摸模式恢复时，仅将旧实验值 2.9/360 迁移为 1/0 并写回', async () => {
  const legacy = {
    version: 2,
    locale: 'zh-CN',
    scrollSensitivity: { enabled: true, wheel: 2.9, discreteMinIntervalMs: 360 },
  };
  const m = loadMachine({
    nativeValues: { 'gp-next-settings': JSON.stringify(legacy) },
    legacyScrollMigration: true,
  });
  await delay(30);
  const restored = JSON.parse(m.ls.getItem('gp-next-settings'));
  assert.equal(restored.scrollSensitivity.wheel, 1, '旧 wheel 2.9 应迁回 1');
  assert.equal(restored.scrollSensitivity.discreteMinIntervalMs, 0, '旧 360ms 间隔应迁回 0');
  assert.equal(restored.locale, 'zh-CN', '其它设置必须保留');
  m.tick(300);
  const mirrored = JSON.parse(m.lastNativeValue('gp-next-settings'));
  assert.equal(mirrored.scrollSensitivity.wheel, 1, '迁移结果应镜像回原生 Preferences');
  assert.equal(mirrored.scrollSensitivity.discreteMinIntervalMs, 0);
});

await asyncTest('⑬ 鼠标模式或用户自定义值不得被滚动迁移改写', async () => {
  const legacy = {
    version: 2,
    scrollSensitivity: { enabled: true, wheel: 2.9, discreteMinIntervalMs: 360 },
  };
  const mouseMode = loadMachine({
    nativeValues: { 'gp-next-settings': JSON.stringify(legacy) },
    legacyScrollMigration: false,
  });
  await delay(30);
  let restored = JSON.parse(mouseMode.ls.getItem('gp-next-settings'));
  assert.equal(restored.scrollSensitivity.wheel, 2.9, '鼠标模式不应触碰滚动设置');
  assert.equal(restored.scrollSensitivity.discreteMinIntervalMs, 360);

  const custom = {
    version: 2,
    scrollSensitivity: { enabled: true, wheel: 2.9, discreteMinIntervalMs: 300 },
  };
  const touchCustom = loadMachine({
    nativeValues: { 'gp-next-settings': JSON.stringify(custom) },
    legacyScrollMigration: true,
  });
  await delay(30);
  restored = JSON.parse(touchCustom.ls.getItem('gp-next-settings'));
  assert.equal(restored.scrollSensitivity.wheel, 2.9, '非精确旧实验值不得迁移');
  assert.equal(restored.scrollSensitivity.discreteMinIntervalMs, 300);
});

// ---------- 汇总 ----------
let failed = 0;
for (const r of results) {
  if (r.ok) console.log('  PASS  ' + r.name);
  else { failed++; console.log('  FAIL  ' + r.name + '\n        → ' + r.err); }
}
console.log(`\n  ${results.length - failed}/${results.length} 通过`);
process.exit(failed === 0 ? 0 : 1);
