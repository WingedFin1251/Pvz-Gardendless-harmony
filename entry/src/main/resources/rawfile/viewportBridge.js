/**
 * 单点视口 / 输入坐标适配（GP-Next 1.7.3 + 0.16.44）。
 *
 * 壳层负责决定游戏看到的 WebView 画幅：raw 给全容器，fit 给 3:2–19:10 限幅视口，
 * stretch 给 16:10 视口后再由 ArkUI 整体拉伸。游戏默认用 1024×640 + SHOW_ALL 的
 * 关卡会在非 16:10 的 WebView 里再次留边（16:10 内容），所以本适配器只做两件事：
 *
 *   1. 场景原本请求 SHOW_ALL 时，把视口策略改成 FIXED_HEIGHT（保持 640 设计高度，
 *      可见宽度随 WebView 比例展开；窄视口则左右裁切）。场景自己请求
 *      FIXED_HEIGHT/FIXED_WIDTH 的（主界面、世界地图等）保持原样。这样 fit 在宽屏手机
 *      上真正使用 19:10 的中间视口，而不是再缩成 16:10；raw/fit/stretch 无需各自分支。
 *   2. 对被改成铺满的 SHOW_ALL 场景，把游戏手算输入映射回它原本的 1024×640 居中坐标系：
 *      offsetX = (1024 - 可见宽度) / 2。映射放在 EventMouse 的 getUILocation* 出口，
 *      所以 Mouse.position、手动 UI 命中、moveLine、手持植物、Beghouled 等游戏手算链路
 *      一次性覆盖，不再逐个功能补坐标。Cocos 内置按钮/ScrollView 使用的 Touch 坐标
 *      保持原样，避免把本来按可见宽度对齐的引擎 UI 命中一起平移。
 *
 * 由启动注入在 document-start 暴露 window.__gpViewport，再由小体积启动模块覆盖在
 * engine 配置阶段调用 install(cc)。不修改 3.9 MB 的 index.js / index.touch.js。
 */
(function () {
  'use strict';
  if (window.__gpViewport && window.__gpViewport.version === 1) return;

  var DESIGN_W = 1024;
  var DESIGN_H = 640;

  var state = {
    cc: null,
    installed: false,
    internal: false,
    requestedW: DESIGN_W,
    requestedH: DESIGN_H,
    requestedKind: 'showAll',
    requestedPolicy: undefined,
    currentW: DESIGN_W,
    currentH: DESIGN_H,
    visibleWidth: DESIGN_W,
    originalSetDesign: null,
    originalGetPolicy: null,
    originalUpdateAdapt: null,
    logTimer: null,
    lastLogKey: ''
  };

  function currentView() {
    return state.cc && state.cc.view;
  }

  function policyKind(policy) {
    var rp = state.cc && state.cc.ResolutionPolicy;
    if (policy && rp) {
      if (policy === rp.SHOW_ALL) return 'showAll';
      if (policy === rp.FIXED_HEIGHT) return 'fixedHeight';
      if (policy === rp.FIXED_WIDTH) return 'fixedWidth';
      if (policy === rp.EXACT_FIT) return 'exactFit';
      if (policy === rp.NO_BORDER) return 'noBorder';
    }
    // Cocos 的 ResolutionPolicy 对象外层 name 恒为 "ResolutionPolicy"，
    // 真正的 ShowAll/FixedHeight 在 _contentStrategy.name 里。
    var content = policy && (policy._contentStrategy || policy.contentStrategy);
    var name = content && content.name;
    if (typeof name !== 'string') {
      // 兼容测试桩/其它实现：直接把策略名放在 policy.name 上（排除外层固定名）。
      name = policy && policy.name && policy.name !== 'ResolutionPolicy' ? policy.name : '';
    }
    if (typeof name === 'string') {
      name = name.toLowerCase();
      if (name === 'showall') return 'showAll';
      if (name === 'fixedheight') return 'fixedHeight';
      if (name === 'fixedwidth') return 'fixedWidth';
      if (name === 'exactfit') return 'exactFit';
      if (name === 'noborder') return 'noBorder';
    }
    if (typeof policy === 'number') {
      if (policy === 2) return 'showAll';
      if (policy === 3) return 'fixedHeight';
      if (policy === 4) return 'fixedWidth';
      if (policy === 0) return 'exactFit';
      if (policy === 1) return 'noBorder';
    }
    return 'other';
  }

  function policyForKind(kind, fallback) {
    var rp = state.cc && state.cc.ResolutionPolicy;
    if (!rp) return fallback;
    if (kind === 'showAll') return rp.SHOW_ALL;
    if (kind === 'fixedHeight') return rp.FIXED_HEIGHT;
    if (kind === 'fixedWidth') return rp.FIXED_WIDTH;
    if (kind === 'exactFit') return rp.EXACT_FIT;
    if (kind === 'noBorder') return rp.NO_BORDER;
    return fallback;
  }

  function policyObjectForKind(kind, fallback) {
    var view = currentView();
    var prop = kind === 'showAll' ? '_rpShowAll'
      : (kind === 'fixedHeight' ? '_rpFixedHeight'
        : (kind === 'fixedWidth' ? '_rpFixedWidth'
          : (kind === 'exactFit' ? '_rpExactFit'
            : (kind === 'noBorder' ? '_rpNoBorder' : ''))));
    if (view && prop && view[prop]) return view[prop];
    return policyForKind(kind, fallback);
  }

  /**
   * 当前应真正应用的策略：场景原本请求 SHOW_ALL 时统一升级成 FIXED_HEIGHT，
   * 让游戏始终填满壳层交给它的 WebView；其它场景保持自己的策略。
   */
  function effectivePolicy() {
    var kind = state.requestedKind;
    if (kind === 'showAll') {
      return policyForKind('fixedHeight', state.requestedPolicy);
    }
    if (kind === 'other') return state.requestedPolicy;
    return policyForKind(kind, state.requestedPolicy);
  }

  function snapshot() {
    var view = currentView();
    var policyName = '';
    try {
      // 必须读真实策略（原方法）；经过包装的 getResolutionPolicy 会返回「场景请求值」。
      var p = view && (state.originalGetPolicy
        ? state.originalGetPolicy.call(view)
        : view.getResolutionPolicy());
      var content = p && (p._contentStrategy || p.contentStrategy);
      policyName = content && content.name ? String(content.name)
        : (p && p.name ? String(p.name) : '');
    } catch (err) { }
    return {
      version: 1,
      requestedPolicy: state.requestedKind,
      appliedPolicy: policyName,
      designWidth: state.currentW,
      designHeight: state.currentH,
      visibleWidth: state.visibleWidth,
      offsetX: Number(window.__gpInputOffsetX) || 0,
      offsetY: 0
    };
  }

  function logState() {
    state.logTimer = null;
    var s = snapshot();
    var key = [s.requestedPolicy, s.appliedPolicy, s.visibleWidth.toFixed(1),
      s.offsetX.toFixed(1)].join('|');
    if (key === state.lastLogKey) return;
    state.lastLogKey = key;
    try {
      console.warn('[gp-viewport] requested=' + s.requestedPolicy +
        ' applied=' + s.appliedPolicy + ' visibleW=' + s.visibleWidth.toFixed(1) +
        ' offsetX=' + s.offsetX.toFixed(1));
    } catch (err) { }
  }

  function scheduleLog() {
    if (state.logTimer || typeof setTimeout !== 'function') return;
    state.logTimer = setTimeout(logState, 150);
  }

  /** 刷新输入偏移；只有原本 SHOW_ALL 的场景才需要映射回 1024 居中坐标。 */
  function updateOffset() {
    var width = state.currentW;
    var view = currentView();
    if (view) {
      try {
        var visible = view.getVisibleSize();
        if (visible && typeof visible.width === 'number' && visible.width > 0) {
          width = visible.width;
        }
      } catch (err) { }
    }
    state.visibleWidth = width;
    var offset = 0;
    if (state.requestedKind === 'showAll') {
      offset = (state.currentW - width) / 2;
    }
    window.__gpInputOffsetX = offset;
    window.__gpInputOffsetY = 0;
    scheduleLog();
  }

  function addOffsetX(value) {
    if (typeof value !== 'number') return value;
    return value + (Number(window.__gpInputOffsetX) || 0);
  }

  function addOffsetToVector(vec) {
    if (vec && typeof vec.x === 'number') {
      vec.x = addOffsetX(vec.x);
    }
    return vec;
  }

  function wrapPointMethod(proto, name) {
    if (!proto || proto.__gpPointWrapped && proto.__gpPointWrapped[name]) return;
    var original = proto[name];
    if (typeof original !== 'function') return;
    var wrapped = function () {
      return addOffsetToVector(original.apply(this, arguments));
    };
    wrapped.__gpViewportWrapped = true;
    proto[name] = wrapped;
    if (!proto.__gpPointWrapped) proto.__gpPointWrapped = {};
    proto.__gpPointWrapped[name] = true;
  }

  function wrapNumberMethod(proto, name) {
    if (!proto || proto.__gpNumberWrapped && proto.__gpNumberWrapped[name]) return;
    var original = proto[name];
    if (typeof original !== 'function') return;
    var wrapped = function () {
      return addOffsetX(original.apply(this, arguments));
    };
    wrapped.__gpViewportWrapped = true;
    proto[name] = wrapped;
    if (!proto.__gpNumberWrapped) proto.__gpNumberWrapped = {};
    proto.__gpNumberWrapped[name] = true;
  }

  function installInputOffsets(cc) {
    // 只改游戏手算链路使用的 EventMouse（Mouse.onMouseMove / Beghouled 的直接读取）。
    // Cocos 内置按钮、ScrollView 走 Touch/EventTouch 坐标，必须保持原始值；
    // 否则在 SHOW_ALL 场景里会把本来对齐的引擎 UI 命中一起平移。
    var mouse = cc.EventMouse && cc.EventMouse.prototype;
    wrapPointMethod(mouse, 'getUILocation');
    wrapNumberMethod(mouse, 'getUILocationX');
    wrapPointMethod(mouse, 'getUIPreviousLocation');
  }

  function install(cc) {
    if (state.installed) return true;
    if (!cc || !cc.view || typeof cc.view.setDesignResolutionSize !== 'function') {
      try { console.warn('[gp-viewport] install skipped: cc.view unavailable'); } catch (err) { }
      return false;
    }
    try {
      state.cc = cc;
      var view = cc.view;
      state.originalSetDesign = view.setDesignResolutionSize;
      state.originalGetPolicy = view.getResolutionPolicy;

      // raw 下被我们改成 FIXED_HEIGHT 的场景，向游戏仍报告它原本请求的策略。
      // 否则 mainScene 等 applyFitPolicy/restoreFitPolicy 会把 FIXED_HEIGHT 当成原始策略
      // 存进 savedPolicy，之后再也回不到 SHOW_ALL，后续关卡会丢失输入居中映射。
      if (typeof state.originalGetPolicy === 'function') {
        view.getResolutionPolicy = function () {
          if (state.requestedKind === 'showAll' && state.requestedPolicy !== undefined) {
            return policyObjectForKind('showAll', state.requestedPolicy);
          }
          return state.originalGetPolicy.apply(this, arguments);
        };
      }

      view.setDesignResolutionSize = function (width, height, policy) {
        if (!state.internal) {
          var effective = (policy === undefined || policy === null)
            ? view.getResolutionPolicy() : policy;
          state.requestedW = width;
          state.requestedH = height;
          state.requestedPolicy = effective;
          state.requestedKind = policyKind(effective);
        }
        var actualPolicy = state.internal
          ? effectivePolicy()
          : (state.requestedKind === 'showAll'
            ? policyForKind('fixedHeight', policy)
            : policy);
        state.currentW = width;
        state.currentH = height;
        var result = state.originalSetDesign.call(this, width, height, actualPolicy);
        updateOffset();
        return result;
      };

      // 引擎窗口大小变化时会用「当前策略」再调一次 setDesignResolutionSize；
      // 包住这个私有入口，避免把内部重算误判为场景主动改策略。
      if (typeof view._updateAdaptResult === 'function') {
        state.originalUpdateAdapt = view._updateAdaptResult;
        view._updateAdaptResult = function () {
          state.internal = true;
          try {
            return state.originalUpdateAdapt.apply(this, arguments);
          } finally {
            state.internal = false;
            updateOffset();
          }
        };
      }

      installInputOffsets(cc);
      state.installed = true;
      updateOffset();
      return true;
    } catch (err) {
      try { console.warn('[gp-viewport] install failed: ' + (err && err.message ? err.message : String(err))); } catch (e) { }
      return false;
    }
  }

  window.__gpInputOffsetX = 0;
  window.__gpInputOffsetY = 0;
  window.__gpViewport = {
    version: 1,
    install: install,
    snapshot: snapshot
  };
})();
