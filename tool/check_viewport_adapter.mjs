// viewportBridge.js 的可执行契约测试（node:vm + 假 cc.view / EventMouse）
// 用法：node tool/check_viewport_adapter.mjs
// 目标：raw 下 SHOW_ALL 场景升级为按高度铺满，并把输入坐标映射回原来的 1024 居中空间；
// fit/stretch、场景自己请求 FIXED_HEIGHT 的情况保持原策略且不加偏移。
import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const here = path.dirname(fileURLToPath(import.meta.url));
const source = fs.readFileSync(path.resolve(here, '../entry/src/main/resources/rawfile/viewportBridge.js'), 'utf8');

const RP = {
  EXACT_FIT: 0,
  NO_BORDER: 1,
  SHOW_ALL: 2,
  FIXED_HEIGHT: 3,
  FIXED_WIDTH: 4,
};

function policyId(policy) {
  if (typeof policy === 'number') return policy;
  if (policy && policy._contentStrategy && typeof policy._contentStrategy.name === 'string') {
    const name = policy._contentStrategy.name.toLowerCase();
    if (name === 'showall') return RP.SHOW_ALL;
    if (name === 'fixedheight') return RP.FIXED_HEIGHT;
    if (name === 'fixedwidth') return RP.FIXED_WIDTH;
    if (name === 'exactfit') return RP.EXACT_FIT;
    if (name === 'noborder') return RP.NO_BORDER;
  }
  if (policy && policy.name) {
    const name = policy.name.toLowerCase();
    if (name === 'showall') return RP.SHOW_ALL;
    if (name === 'fixedheight') return RP.FIXED_HEIGHT;
    if (name === 'fixedwidth') return RP.FIXED_WIDTH;
    if (name === 'exactfit') return RP.EXACT_FIT;
    if (name === 'noborder') return RP.NO_BORDER;
  }
  return -1;
}

function policyName(policy) {
  const id = policyId(policy);
  return { [RP.SHOW_ALL]: 'ShowAll', [RP.FIXED_HEIGHT]: 'FixedHeight', [RP.FIXED_WIDTH]: 'FixedWidth' }[id] || 'Other';
}

function makePolicy(name) {
  return { name: 'ResolutionPolicy', _contentStrategy: { name } };
}
const POLICY_OBJECTS = {
  [RP.EXACT_FIT]: makePolicy('ExactFit'),
  [RP.NO_BORDER]: makePolicy('NoBorder'),
  [RP.SHOW_ALL]: makePolicy('ShowAll'),
  [RP.FIXED_HEIGHT]: makePolicy('FixedHeight'),
  [RP.FIXED_WIDTH]: makePolicy('FixedWidth'),
};

function loadAdapter() {
  const win = { __gpViewport: undefined };
  const warnings = [];
  const sandbox = {
    window: win,
    setTimeout: () => 0,
    clearTimeout: () => {},
    console: { warn: (...args) => warnings.push(args.join(' ')), log() {}, error() {} },
  };
  sandbox.globalThis = sandbox;
  const context = vm.createContext(sandbox);
  vm.runInContext(source, context);

  class FakeEventMouse {
    constructor(x, y) { this.rawX = x; this.rawY = y; }
    getUILocation(out) { out = out || { x: 0, y: 0 }; out.x = this.rawX; out.y = this.rawY; return out; }
    getUILocationX() { return this.rawX; }
    getUILocationY() { return this.rawY; }
    getUIPreviousLocation(out) { return this.getUILocation(out); }
  }
  class FakeTouch {
    constructor(x, y) { this.rawX = x; this.rawY = y; }
    getUILocation(out) { out = out || { x: 0, y: 0 }; out.x = this.rawX; out.y = this.rawY; return out; }
    getUILocationX() { return this.rawX; }
    getUILocationY() { return this.rawY; }
    getUIPreviousLocation(out) { return this.getUILocation(out); }
  }
  class FakeEventTouch {
    constructor(touch) { this.touch = touch; }
    getUILocation(out) { return this.touch.getUILocation(out); }
    getUILocationX() { return this.touch.getUILocationX(); }
  }

  const view = {
    frameAspect: 2.2,
    designW: 1024,
    designH: 640,
    visibleW: 1024,
    visibleH: 640,
    policyArg: RP.SHOW_ALL,
    _rpShowAll: POLICY_OBJECTS[RP.SHOW_ALL],
    _rpFixedHeight: POLICY_OBJECTS[RP.FIXED_HEIGHT],
    _rpFixedWidth: POLICY_OBJECTS[RP.FIXED_WIDTH],
    _rpExactFit: POLICY_OBJECTS[RP.EXACT_FIT],
    _rpNoBorder: POLICY_OBJECTS[RP.NO_BORDER],
    setDesignResolutionSize(w, h, policy) {
      const id = policyId(policy);
      this.designW = w;
      this.designH = h;
      this.policyArg = policy;
      if (id === RP.FIXED_HEIGHT) {
        this.visibleW = this.frameAspect * h;
        this.visibleH = h;
      } else if (id === RP.FIXED_WIDTH) {
        this.visibleW = w;
        this.visibleH = w / this.frameAspect;
      } else if (id === RP.SHOW_ALL) {
        // 测试窗口都按宽于 16:10 建模：SHOW_ALL 完整显示 1024×640，窗口多出的部分留黑边。
        this.visibleW = w;
        this.visibleH = h;
      } else {
        this.visibleW = this.frameAspect * h;
        this.visibleH = h;
      }
    },
    getVisibleSize() { return { width: this.visibleW, height: this.visibleH }; },
    getResolutionPolicy() {
      return POLICY_OBJECTS[policyId(this.policyArg)] || POLICY_OBJECTS[RP.SHOW_ALL];
    },
    _updateAdaptResult() {
      // 模拟引擎在窗口尺寸变化后，用「当前设计尺寸 + 当前策略」重新调用 setDesignResolutionSize。
      this.setDesignResolutionSize(this.designW, this.designH, this.policyArg);
    },
  };

  const cc = {
    view, ResolutionPolicy: RP, EventMouse: FakeEventMouse, Touch: FakeTouch, EventTouch: FakeEventTouch
  };
  const ok = win.__gpViewport.install(cc);
  return { win, view, cc, warnings, FakeEventMouse, FakeTouch, FakeEventTouch, ok };
}

const results = [];
function test(name, fn) {
  try { fn(); results.push({ name, ok: true }); }
  catch (err) { results.push({ name, ok: false, err: err.message }); }
}

test('① raw 下 SHOW_ALL 场景升级为 FIXED_HEIGHT，输入按 1024 居中坐标映射', () => {
  const m = loadAdapter();
  assert.equal(m.ok, true);
  m.view.setDesignResolutionSize(1024, 640, RP.SHOW_ALL); // 场景原本请求 SHOW_ALL
  assert.equal(policyId(m.view.policyArg), RP.FIXED_HEIGHT, 'raw 下应真正用 FIXED_HEIGHT 填满');
  assert.equal(m.view.visibleW, 1408, '2.2:1 窗口的可见设计宽度应为 2.2 × 640');
  assert.equal(m.win.__gpInputOffsetX, -192, 'offsetX = (1024 - 1408) / 2');
  const mouse = new m.FakeEventMouse(700, 300);
  assert.equal(mouse.getUILocationX(), 508, '输入 X 应减半幅扩展量');
  assert.equal(mouse.getUILocationY(), 300, '没有纵向扩展时 Y 不变');
  const out = mouse.getUILocation();
  assert.equal(out.x, 508);
});

test('② raw 窗口 resize 后的内部重算不得把 SHOW_ALL 场景误判为自适应场景', () => {
  const m = loadAdapter();
  m.view.setDesignResolutionSize(1024, 640, RP.SHOW_ALL);
  m.view.frameAspect = 2.0;
  m.view._updateAdaptResult(); // 内部调用 currentPolicyArg=FixedHeight
  assert.equal(policyId(m.view.policyArg), RP.FIXED_HEIGHT, '内部 resize 后仍应保持铺满');
  assert.equal(m.view.visibleW, 1280);
  assert.equal(m.win.__gpInputOffsetX, -128, '偏移应随新可见宽度重算');
});

test('③ fit 的 19:10 中间视口也必须由游戏内容填满（不再缩成 16:10）', () => {
  const m = loadAdapter();
  m.view.frameAspect = 1.9; // 壳层 fit 在 20:9 手机上把 WebView 限到 19:10
  m.view.setDesignResolutionSize(1024, 640, RP.SHOW_ALL);
  assert.equal(policyId(m.view.policyArg), RP.FIXED_HEIGHT, 'fit 的 19:10 视口内也要铺满');
  assert.equal(m.view.visibleW, 1216, '19:10 视口可见宽度 = 1.9 × 640');
  assert.equal(m.win.__gpInputOffsetX, -96, 'offsetX = (1024 - 1216) / 2');
  assert.equal(new m.FakeEventMouse(700, 300).getUILocationX(), 604,
    'fit 19:10 下同样把游戏手算输入映射回 1024 居中坐标');
});

test('④ 场景自己请求 FIXED_HEIGHT 时保持原策略与零偏移（主界面/世界地图路径）', () => {
  const m = loadAdapter();
  m.view.setDesignResolutionSize(1024, 640, RP.FIXED_HEIGHT);
  assert.equal(policyId(m.view.policyArg), RP.FIXED_HEIGHT);
  assert.equal(m.win.__gpInputOffsetX, 0, '已经自适应铺满的场景不得再减偏移');
  assert.equal(new m.FakeEventMouse(700, 300).getUILocationX(), 700);
});

test('⑤ 窄于 16:10 的 raw 窗口仍按高度裁边：偏移为正并映射到同一居中坐标系', () => {
  const m = loadAdapter();
  m.view.frameAspect = 1.5;
  m.view.setDesignResolutionSize(1024, 640, RP.SHOW_ALL);
  assert.equal(m.view.visibleW, 960, '3:2 窗口可见设计宽度为 960，左右各裁 32');
  assert.equal(m.win.__gpInputOffsetX, 32, 'offsetX = (1024 - 960) / 2');
  assert.equal(new m.FakeEventMouse(100, 300).getUILocationX(), 132,
    '屏幕左缘输入应映射回被裁掉 32 后的 1024 居中空间');
});

test('⑥ EventMouse 只加一次偏移；Touch/EventTouch 保持原始坐标', () => {
  const m = loadAdapter();
  m.view.setDesignResolutionSize(1024, 640, RP.SHOW_ALL);
  const touch = new m.FakeTouch(700, 300);
  assert.equal(touch.getUILocationX(), 700, 'Cocos 内置 UI 使用的 Touch 坐标不得被平移');
  assert.equal(touch.getUILocation().x, 700);
  assert.equal(new m.FakeEventTouch(touch).getUILocationX(), 700, 'EventTouch 必须保持原始坐标');
  assert.equal(m.FakeEventMouse.prototype.getUILocation.__gpViewportWrapped, true);
  assert.equal(m.FakeTouch.prototype.getUILocation.__gpViewportWrapped, undefined);
});

test('⑦ 强制铺满时，场景 save/restore 读到的仍是原 SHOW_ALL', () => {
  const m = loadAdapter();
  m.view.setDesignResolutionSize(1024, 640, RP.SHOW_ALL);
  const saved = m.view.getResolutionPolicy();
  assert.equal(policyId(saved), RP.SHOW_ALL, 'applyFitPolicy 不得把被壳层改写的 FIXED_HEIGHT 存成原始策略');
  // 模拟 mainScene.applyFitPolicy：保存后显式切到 FIXED_HEIGHT（自适应场景）
  m.view.setDesignResolutionSize(1024, 640, RP.FIXED_HEIGHT);
  assert.equal(m.win.__gpInputOffsetX, 0, '自适应场景保持零偏移');
  // 模拟 mainScene.restoreFitPolicy：恢复 SHOW_ALL 后必须重新进入 raw 居中映射
  m.view.setDesignResolutionSize(1024, 640, saved);
  assert.equal(policyId(m.view.policyArg), RP.FIXED_HEIGHT, '恢复后 raw 仍由壳层铺满');
  assert.equal(m.win.__gpInputOffsetX, -192, '恢复 SHOW_ALL 后输入偏移必须回来');
});

const failed = results.filter((r) => !r.ok);
for (const r of results) {
  if (r.ok) console.log('  PASS  ' + r.name);
  else console.log('  FAIL  ' + r.name + ' :: ' + r.err);
}
console.log(`\n  ${results.length - failed.length}/${results.length} 通过`);
process.exit(failed.length ? 1 : 0);
