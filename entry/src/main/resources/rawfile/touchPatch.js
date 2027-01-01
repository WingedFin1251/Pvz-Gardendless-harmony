(function () {
    'use strict';
// ==================== 缓存 DOM 引用 ====================
// 说明：本文件里的 touchstart / touchmove / touchend 监听必须显式声明
// `{ capture: true, passive: false }`。Chrome（含 ArkWeb）对 window/document/body 上的
// touch 监听默认按 passive 处理，此时内部调用的 preventDefault() 会被忽略，并在每次触摸时
// 打一条 Error 级日志（真机实测 1 分钟内 143 条，且每条都要跨 ArkWeb↔ArkTS 回传）。
var _gameCanvas = null;
function getGameCanvas() {
    // 负载重载 / 画布重建后，旧引用会指向游离节点 ⇒ 校验 isConnected，失效就重查
    if (_gameCanvas && _gameCanvas.isConnected === false) {
        _gameCanvas = null;
    }
    if (!_gameCanvas) _gameCanvas = document.getElementById("GameCanvas");
    return _gameCanvas;
}

/**
 * 合成鼠标事件的**目标**。
 *
 * ⚠️ 引擎（cocos-js）的注册方式是：
 *     window.addEventListener("mousedown", …只置 _isPressed=true…)
 *     canvas.addEventListener("mousedown" / "mousemove" / "mouseup" / "wheel", …真正的处理…)
 *     window.addEventListener("mouseup", …)   // up 从任何元素都能冒泡到 window
 *   ⇒ **down / move / wheel 只有派发在 #GameCanvas 上才收得到**，而 up 打在哪儿都能到。
 *   如果按 touch.target 派发，一旦落点不是 canvas（负载里有 gp-f1-hint / gp-recovery-screen /
 *   toast 等覆盖元素），引擎就会收到"孤立的 mouseup"⇒ 游戏侧 UI.onMouseUp 把
 *   MouseClickCoolingDown 置 2 ⇒ **把紧随其后的点击吃掉**（实测症状：暂停键要点好几下）。
 *   所以这里一律解析到 canvas；取不到 canvas 时才退回命中元素。
 */
function eventTarget(hitTarget) {
    var canvas = getGameCanvas();
    if (canvas && canvas.isConnected !== false) {
        return canvas;
    }
    return hitTarget;
}

// ==================== 检测 GP-Next 面板 ====================
/**
 * 这次触摸是否应该**原样放行**（不翻译成鼠标事件、不 consume）。
 *
 * ⚠️ 名单必须覆盖负载自己画在页面上的所有可交互覆盖元素，否则它们的触摸会被我们吃掉：
 *   · gp-overlay / gp-open —— GP-Next 面板本体；
 *   · .gp-f1-hint          —— fixed 定位、pointer-events:auto 且**带 click 监听**的提示条；
 *   · .gp-recovery-screen  —— 启动失败恢复界面（position:fixed;inset:0;z-index:2147483647，**全屏**）；
 *   · #ge-toast-wrap       —— 提示容器（当前是 pointer-events:none，防御性加入）；
 *   · 表单控件（INPUT/TEXTAREA/SELECT/contenteditable）—— 需要系统原生软键盘与选择行为。
 * 判定沿祖先链向上找，命中任一即放行。
 */
// ==================== 放行规则（声明式） ====================
// 命中任一条 ⇒ 本次手势整段交给 DOM；否则翻译成游戏鼠标事件。
// ⚠️ 以后兼容新模组**只改这张表**，不要动下面的遍历逻辑。
var PASS_THROUGH_RULES = {
    // 模态对话框（页面最上层）：页面里出现任意 <dialog open> 就整页放行
    modalSelector: 'dialog[open]',
    // 画布/容器自身永远算"游戏输入"（即使被设成 position:fixed，也绝不能放行）
    gameInputIds: { 'GameCanvas': true, 'GameDiv': true, 'Cocos3dGameContainer': true },
    // 明确放行的 id（壳层自己的面板）
    allowIds: { 'gp-overlay': true, 'ge-toast-wrap': true },
    // 兼容命名：GE Plus 系列自建浮层（推荐模组改用 data-gp-ui 属性）
    allowIdPrefixes: ['ge-plus-', 'gep-'],
    // class 契约（壳层面板状态类）
    allowClasses: ['gp-open', 'gp-f1-hint', 'gp-recovery-screen'],
    // 属性契约（第三方模组的显式标记）
    allowAttrs: ['data-gp-ui', 'data-gep-ui'],
    // 输入类元素（需要系统键盘/输入法）
    allowTags: { 'INPUT': true, 'TEXTAREA': true, 'SELECT': true },
    allowEditable: true,
    // 通用规则：固定定位且可交互（模组自建 HUD/胶囊/面板基本都是 position:fixed）
    allowFixedInteractive: true,
    // open Shadow DOM 外壳：宿主常设为 fixed + pointer-events:none，内部控件单独 pointer-events:auto。
    // 事件 target 会被重定向到宿主，必须用 composedPath 的深层目标判断（如光源模组面板）。
    allowFixedShadowUi: true
};

function hasAnyPrefix(value, prefixes) {
    if (!value) { return false; }
    for (var i = 0; i < prefixes.length; i++) {
        if (value.indexOf(prefixes[i]) === 0) { return true; }
    }
    return false;
}

function hasAnyClass(classList, names) {
    for (var i = 0; i < names.length; i++) {
        if (classList.contains(names[i])) { return true; }
    }
    return false;
}

function hasAnyAttr(el, names) {
    for (var i = 0; i < names.length; i++) {
        if (el.hasAttribute(names[i])) { return true; }
    }
    return false;
}

function elementStyle(el) {
    if (typeof window.getComputedStyle !== 'function') { return null; }
    try { return window.getComputedStyle(el, null); } catch (styleErr) { return null; }
}

/** 兼容真实 Element 与单测里的轻量元素桩；Document/Window/ShadowRoot 没有 tagName。 */
function isElementNode(node) {
    return !!node && typeof node === 'object' && typeof node.tagName === 'string';
}

/**
 * 单个节点是否命中放行/游戏输入规则。
 * 返回 null 表示继续沿祖先/路径查找；'game' 优先短路；'panel' 命中放行。
 */
function classifyPassThroughNode(el, rules) {
    var elId = typeof el.id === 'string' ? el.id : '';
    // ① 画布/容器：永远按游戏输入处理（先于一切放行规则）
    if (rules.gameInputIds[elId] || el === getGameCanvas()) {
        return 'game';
    }
    // ② id / 前缀
    if (elId && (rules.allowIds[elId] || hasAnyPrefix(elId, rules.allowIdPrefixes))) {
        return 'panel';
    }
    // ③ class 契约
    if (el.classList && hasAnyClass(el.classList, rules.allowClasses)) {
        return 'panel';
    }
    // ④ 属性契约（模组显式标记，推荐方式）
    if (typeof el.hasAttribute === 'function' && hasAnyAttr(el, rules.allowAttrs)) {
        return 'panel';
    }
    // ⑤ 固定定位且可交互（通用兜底）
    if (rules.allowFixedInteractive) {
        var cs = elementStyle(el);
        if (cs && cs.position === 'fixed' && cs.pointerEvents !== 'none' && cs.display !== 'none') {
            return 'panel';
        }
    }
    // ⑥ 输入类元素
    if (rules.allowTags[el.tagName] ||
        (rules.allowEditable && el.isContentEditable === true)) {
        return 'panel';
    }
    return null;
}

function isGpPanelElement(target, event) {
    var rules = PASS_THROUGH_RULES;
    // A8：负载用 <dialog>.showModal() 弹的窗口（更新说明 / 音乐包 / Github 关卡）必须交给 DOM，
    // 否则框里的关闭按钮点不动。
    if (rules.modalSelector && typeof document.querySelector === 'function' &&
        document.querySelector(rules.modalSelector)) {
        return true;
    }
    // 现代 ArkWeb/Chromium：用事件路径穿透 open Shadow DOM。
    // 事件在 shadow 外被 retarget 到宿主；宿主若 pointer-events:none，普通父链完全看不到内部控件。
    var eventPath = null;
    if (event && typeof event.composedPath === 'function') {
        try { eventPath = event.composedPath(); } catch (pathErr) { eventPath = null; }
    }
    if (eventPath && eventPath.length > 0) {
        var deepTarget = null;
        for (var pathIndex = 0; pathIndex < eventPath.length; pathIndex++) {
            var pathNode = eventPath[pathIndex];
            if (!isElementNode(pathNode)) { continue; }
            if (deepTarget === null) { deepTarget = pathNode; }
            var verdict = classifyPassThroughNode(pathNode, rules);
            if (verdict === 'game') { return false; }
            if (verdict === 'panel') { return true; }
        }
        if (rules.allowFixedShadowUi && deepTarget !== null) {
            var deepCs = elementStyle(deepTarget);
            var deepInteractive = !!(deepCs && deepCs.display !== 'none' && deepCs.pointerEvents !== 'none');
            if (deepInteractive) {
                for (var hostIndex = 0; hostIndex < eventPath.length; hostIndex++) {
                    var candidate = eventPath[hostIndex];
                    if (!isElementNode(candidate) || !candidate.shadowRoot) { continue; }
                    var hostCs = elementStyle(candidate);
                    if (hostCs && hostCs.position === 'fixed' && hostCs.display !== 'none') {
                        return true;
                    }
                }
            }
        }
        return false;
    }
    // 没有 composedPath（旧内核/单测）时保留原来的 light DOM 祖先链遍历。
    var el = target;
    while (el && el !== document.body) {
        var fallbackVerdict = classifyPassThroughNode(el, rules);
        if (fallbackVerdict === 'game') { return false; }
        if (fallbackVerdict === 'panel') { return true; }
        el = el.parentElement;
    }
    return false;
}
// ==================== 触摸转鼠标事件（优化版） ====================
var DELAY_TIME = 16;
var MOVE_THRESHOLD = 3; // 像素移动阈值：参考Android版 moveThreshold=20f/density≈7物理px，折半为3CSSpx
var _lastX = 0, _lastY = 0, _lastYScroll = null;
// 双指滚动开始时先把当前中点同步给游戏鼠标；只在首次/中点漂移超过死区时补一次 move。
var _lastWheelX = null, _lastWheelY = null;

// ==================== 按下态看门狗 + 游戏帧感知按钮节流 ====================
// 游戏输入管理器（assets/main/index.js）对 mousedown / mouseup / mousewheel 做了
// MouseClickCoolingDown 节流：任一事件被接受时把冷却设为 2（滚轮为 1），
// 每个游戏 lateUpdate 只减 1；冷却期内的后续 down/up/scroll 会被直接忽略。
// 因此低帧率下按固定 16ms 延迟发 mouseup 会被吞掉：轻点卡槽即将松手时尤其明显，
// 表现为“卡顿/僵尸多的时候种不下去，必须按久一点”。
//
// 这里对左键 down/up 做 FIFO 队列 + 闸门，但闸门强度取决于所加载的主脚本：
//   · 鼠标模式（原版 index.js，冷却 2）——任意两个按钮事件之间至少经过
//     BUTTON_GAP_FRAMES 个 rAF 回调（保证跨过游戏两帧冷却）且不少于 BUTTON_GAP_MS 实际时间；
//   · 触摸模式（index.touch.js 把冷却清零，壳层注入 __pvzGameClickCooldownDisabled=true）
//     ——不再需要跨帧闸门，零帧/零毫秒立即派发。否则低帧率下连点会把按钮事件排队到触摸结束后
//     数秒（实测 30fps 时停止点击后仍继续发 mouseup 约 4s），既延迟输入又拉长低帧期。
//   · 条件满足时正常松手立即发 mouseup，不再无条件等 16ms；
//   · 极短点击（<16ms）在 touchend 补发 down，再按闸门等待 up；
//   · 下一跳 touchstart 到来时，上一枚 up 不提前冲刷；新 down 排在后面等待；
//   · mousemove 不参与冷却（游戏只注册它更新光标）：同手势内仍实时派发；
//     跨手势若队列里还有上一枚按钮事件，新起点 move 作为队列屏障排在旧事件之后，防止 up 前挪光标。
//   · 取消/失焦/切后台属于无效点击：down 尚未真正发出则静默作废；已发出则立即补 up 清理按下态。
//   · 双指滚轮（wheel）不排队，但发出后会重置按钮闸门起点（onMouseScroll 会把冷却设为 1）。
var CLICK_COOLDOWN_DISABLED = window.__pvzGameClickCooldownDisabled === true;
var BUTTON_GAP_FRAMES = CLICK_COOLDOWN_DISABLED ? 0 : 3;
var BUTTON_GAP_MS = CLICK_COOLDOWN_DISABLED ? 0 : 40;

var _lastTouch = null;       // 最近一次触摸对象（用于补发事件时的坐标）
// 本次手势的"归属"：touchstart 时判定一次，之后 move/end 都只看它，不再逐事件判 target。
//   · 命中 GP 面板 ⇒ 置 null（整段手势原样放行，不翻译、不拦截）
//   · 否则 ⇒ 解析成 canvas（见 eventTarget），本次手势所有合成事件都打到它
var _gestureTarget = null;

// 双指轻点 → 右键（三指在手机上常被系统手势抢走，且很难同步按下）
var _twoFingerTap = null;
var TWO_TAP_MAX_MOVE = 12;   // 双指中点 2D 位移超过它才算滚动；也是滚动启动死区
var WHEEL_POINTER_SYNC_DISTANCE = 12;   // 滚动中双指中点漂移超过它才再同步一次鼠标位置
var TWO_FINGER_SCROLL_GAIN = 4;     // 双指纵向 CSS px → 合成 wheel.deltaY 的增益（真机可调）
var _twoFingerStartX = 0;
var _twoFingerStartY = 0;
var _twoFingerScrollActive = false;
var _firstTouchAt = 0;       // 第一根手指落下的时间戳（判定“双指是否同时按下”）
var TWO_TAP_MAX_STAGGER = 160;   // 两指落下间隔超过它就当“先后两次单指”，不判右键

/** 当前左键按下生命周期（从单指 touchstart 到正常松手/取消）。 */
var _activePress = null;
/**
 * FIFO 合成输入队列：
 *   按钮项 { kind: "button", type, target, touch, button, press } 需过帧感知闸门；
 *   move 屏障 { kind: "move", target, touch } 不消耗/重置按钮闸门，紧随前一枚按钮之后发出。
 */
var _inputQueue = [];
var _buttonGateFrames = BUTTON_GAP_FRAMES;   // 距上一枚按钮事件已过的 rAF 回调数（封顶）
var _lastButtonAt = -1000000000;              // 上一枚按钮事件的派发时刻（ms）
var _buttonPumpRaf = -1;
var _buttonPumpTimer = -1;
var _gestureMoveBarrier = null;

function nowMs() {
    if (typeof performance !== 'undefined' && performance && typeof performance.now === 'function') {
        return performance.now();
    }
    return Date.now ? Date.now() : new Date().getTime();
}

function canEmitButtonNow() {
    return _buttonGateFrames >= BUTTON_GAP_FRAMES && (nowMs() - _lastButtonAt) >= BUTTON_GAP_MS;
}

function scheduleButtonPump() {
    if (_buttonPumpRaf !== -1 || _buttonPumpTimer !== -1) {
        return;
    }
    if (typeof requestAnimationFrame === 'function') {
        _buttonPumpRaf = requestAnimationFrame(onButtonPumpFrame);
    } else {
        _buttonPumpTimer = setTimeout(function() {
            _buttonPumpTimer = -1;
            onButtonPumpFrame();
        }, DELAY_TIME);
    }
}

function onButtonPumpFrame() {
    _buttonPumpRaf = -1;
    _buttonPumpTimer = -1;
    if (_buttonGateFrames < BUTTON_GAP_FRAMES) {
        _buttonGateFrames++;
    }
    pumpInputQueue();
    if (_inputQueue.length > 0 || _buttonGateFrames < BUTTON_GAP_FRAMES) {
        scheduleButtonPump();
    }
}

function pumpInputQueue() {
    while (_inputQueue.length > 0) {
        var item = _inputQueue[0];
        if (item.kind === 'move') {
            // move 不受按钮冷却限制，但必须严格排在前面的按钮事件之后（跨手势防乱序）。
            _inputQueue.shift();
            if (_gestureMoveBarrier === item) {
                _gestureMoveBarrier = null;
            }
            try {
                item.target.dispatchEvent(createMouseEvent("mousemove", item.touch, 0));
            } catch (e) {
                console.error('[TouchPatch] 派发屏障 mousemove 失败: ' + (e && e.message ? e.message : String(e)));
            }
            continue;
        }
        if (!canEmitButtonNow()) {
            scheduleButtonPump();
            return;
        }
        _inputQueue.shift();
        _buttonGateFrames = 0;
        _lastButtonAt = nowMs();
        if (item.press) {
            if (item.type === 'mousedown') {
                item.press.downQueued = false;
                item.press.downEmitted = true;
            } else if (item.type === 'mouseup') {
                item.press.upQueued = false;
            }
        }
        try {
            item.target.dispatchEvent(createMouseEvent(item.type, item.touch, item.button));
        } catch (e) {
            console.error('[TouchPatch] 派发 ' + item.type + ' 失败: ' + (e && e.message ? e.message : String(e)));
        }
// 从这一刻开始为下一枚按钮事件累计帧数；队列为空也继续计满闸门帧数再停。
        scheduleButtonPump();
    }
    if (_buttonGateFrames < BUTTON_GAP_FRAMES) {
        scheduleButtonPump();
    }
}

function resetButtonGate() {
    _buttonGateFrames = 0;
    _lastButtonAt = nowMs();
    scheduleButtonPump();
}

function pushButtonEvent(type, target, touch, button, press) {
    if (press) {
        if (type === 'mousedown') {
            press.downQueued = true;
        } else if (type === 'mouseup') {
            press.upQueued = true;
        }
    }
    _inputQueue.push({ kind: 'button', type: type, target: target, touch: touch, button: button, press: press });
    pumpInputQueue();
}

/** 跨手势起点 move 屏障：排在上一手势尚未发出的按钮事件之后，避免新 move 抢在旧 up 前。 */
function pushMoveBarrier(target, touch) {
    var item = { kind: 'move', target: target, touch: touch };
    _gestureMoveBarrier = item;
    _inputQueue.push(item);
    pumpInputQueue();
    return item;
}

/** 在队列尾部追加一枚不应越过按钮队列的定位 move（双指右键定位用）。 */
function pushMoveEvent(target, touch) {
    _inputQueue.push({ kind: 'move', target: target, touch: touch });
    pumpInputQueue();
}

function removeQueuedPressEvents(press) {
    if (!press) {
        return;
    }
    for (var i = _inputQueue.length - 1; i >= 0; i--) {
        if (_inputQueue[i].press === press) {
            _inputQueue.splice(i, 1);
        }
    }
}

function clearMoveBarrier() {
    var barrier = _gestureMoveBarrier;
    if (!barrier) {
        return;
    }
    _gestureMoveBarrier = null;
    for (var i = _inputQueue.length - 1; i >= 0; i--) {
        if (_inputQueue[i] === barrier) {
            _inputQueue.splice(i, 1);
        }
    }
}

/** 绕过按钮队列立即派发一枚按钮事件（仅用于取消清理 / 双指右键、wheel 后的闸门重置）。 */
function dispatchButtonImmediate(type, target, touch, button, reason) {
    try {
        target.dispatchEvent(createMouseEvent(type, touch, button));
    } catch (e) {
        console.error('[TouchPatch] 立即派发 ' + type + ' 失败: ' + (e && e.message ? e.message : String(e)));
    }
    resetButtonGate();
    if (reason) {
        // 用 warn 级：页面的 console.log/info 不进 hilog，warn 才进 —— 便于真机排查
        console.warn('[TouchPatch] 已释放残留按下态（' + reason + '）');
    }
}

/** 松手前把"同帧内还没来得及派发"的最后一条 move 补上（否则拖拽落点会停在上一帧） */
function flushPendingMove() {
    var pending = _pendingMove;
    _pendingMove = null;
    _moveScheduled = false;
    if (pending && _gestureTarget) {
        try {
            _gestureTarget.dispatchEvent(createMouseEvent("mousemove", pending, 0));
        } catch (e) { /* ignore */ }
    }
}

function createActivePress(target, touch) {
    var press = {
        target: target,
        downTouch: touch,
        upTouch: touch,
        timer: -1,
        downQueued: false,
        downEmitted: false,
        upQueued: false
    };
    press.timer = setTimeout(function() {
        press.timer = -1;
        if (_activePress !== press) {
            return;
        }
        pushButtonEvent('mousedown', press.target, press.downTouch, 0, press);
    }, DELAY_TIME);
    return press;
}

/** 多指升级：左键尚未真正发出 ⇒ 静默取消；已发出 ⇒ 立即补 up 收尾（保留手势归属）。 */
function cancelOrReleaseLeftPress(reason) {
    // 先丢弃待发 move：双指语义由中点决定，把单指残留位移冲刷出去只会让光标抖一下
    _pendingMove = null;
    _moveScheduled = false;
    clearMoveBarrier();
    var press = _activePress;
    if (!press) {
        return;
    }
    _activePress = null;
    if (press.timer !== -1) {
        clearTimeout(press.timer);
        press.timer = -1;
    }
    if (!press.downEmitted) {
        // 可能 down 已被 16ms 定时器放进队列但被闸门挡住：还没真正发出去就作废。
        removeQueuedPressEvents(press);
        return;
    }
    dispatchButtonImmediate('mouseup', press.target, press.upTouch, 0, reason);
}

/** 单指正常松手：等闸门放行 down/up（条件已满足时 up 会同步立即发出，不再固定等 16ms）。 */
function finishNormalPress(touch) {
    var press = _activePress;
    if (!press) {
        return;
    }
    _activePress = null;
    if (touch) {
        press.upTouch = touch;
    }
    // 保持与旧行为一致：同帧尚未派发的最后一条 move 必须先于 down/up 落地。
    flushPendingMove();
    if (press.timer !== -1) {
        // 轻点短于 DELAY_TIME 时定时器还没触发：先清掉定时器，再补一枚 down。
        clearTimeout(press.timer);
        press.timer = -1;
        pushButtonEvent('mousedown', press.target, press.downTouch, 0, press);
    }
    pushButtonEvent('mouseup', press.target, press.upTouch, 0, press);
}

/** 异常/取消清理：down 未真正发出 ⇒ 静默作废；已发出 ⇒ 立即补 up（不等待闸门）。 */
function forceCancelActivePress(reason) {
    var press = _activePress;
    if (!press) {
        return;
    }
    _activePress = null;
    if (press.timer !== -1) {
        clearTimeout(press.timer);
        press.timer = -1;
    }
    removeQueuedPressEvents(press);
    if (!press.downEmitted) {
        return;
    }
    dispatchButtonImmediate('mouseup', press.target, press.upTouch, 0, reason);
}

function createMouseEvent(type, touch, button) {
    var btn = button || 0;
    return new MouseEvent(type, {
        bubbles: true,
        cancelable: true,
        view: window,
        screenX: touch.screenX,
        screenY: touch.screenY,
        clientX: touch.clientX,
        clientY: touch.clientY,
        button: btn,
        // 补 buttons 位掩码：move 为 0，右键 2，其余按 1（部分引擎/插件会读这个字段）
        buttons: type === "mousemove" ? 0 : (btn === 2 ? 2 : 1),
        ctrlKey: false,
        altKey: false,
        shiftKey: false,
        metaKey: false,
        relatedTarget: null
    });
}

// ==================== touchstart ====================
document.addEventListener("touchstart", function(event) {
    var fingerCount = event.touches.length;
    var isFirstFinger = (fingerCount === 1);
    // "手势开始" = 当前所有手指都是这一批新按下的（同时按两指时 changedTouches.length === touches.length）
    var isGestureStart = !!(event.changedTouches && event.changedTouches.length === fingerCount);

    if (isGestureStart) {
        _firstTouchAt = (typeof Date !== "undefined" && Date.now) ? Date.now() : 0;
        _twoFingerScrollActive = false;
        _lastWheelX = null;
        _lastWheelY = null;
        // 自愈：上一次按下若没正常抬起，清理残留活动按下态；已完成松手、只是 up 还在队列里的事件不受影响。
        forceCancelActivePress('新的 touchstart 到来时仍有残留按下态');
        if (isGpPanelElement(event.target, event)) {
            _gestureTarget = null;   // 面板手势：整段放行，不翻译、不拦截
            return;
        }
        var firstTouch = event.changedTouches[0];
        _lastTouch = firstTouch;
        _gestureTarget = eventTarget(firstTouch.target);
    }

    // 面板手势（含随后落下的手指）：整段放行，不 consume
    if (_gestureTarget === null) {
        return;
    }

    // 单指：定位 + 延迟左键按下
    if (isFirstFinger) {
        var touch1 = event.changedTouches[0];
        _lastTouch = touch1;
        var gestureTarget = _gestureTarget;
        if (_inputQueue.length > 0) {
            // 上一手势按钮事件（通常是 up）还没发完：起点 move 排在它后面，避免新光标位置抢在旧 up 之前。
            pushMoveBarrier(gestureTarget, touch1);
        } else {
            try {
                gestureTarget.dispatchEvent(createMouseEvent("mousemove", touch1, 0));
            } catch (e) {
                console.error('[TouchPatch] 派发起点 mousemove 失败: ' + (e && e.message ? e.message : String(e)));
            }
        }
        _lastX = touch1.clientX;
        _lastY = touch1.clientY;
        _activePress = createActivePress(gestureTarget, touch1);
        event.preventDefault();
        event.stopPropagation();
        return;
    }

    // ② 多指升级：先丢弃待发 move（必须早于收尾左键态），再取消/收尾左键态
    cancelOrReleaseLeftPress('升级为多指手势');

    // ③ 三指及以上：consume，但不合成任何事件（把三指留给系统，避免"半放行"）
    if (fingerCount >= 3) {
        _twoFingerTap = null;
        _twoFingerScrollActive = false;
        _lastYScroll = null;
        _pendingMove = null;
        _moveScheduled = false;
        event.preventDefault();
        event.stopPropagation();
        return;
    }

    // ④ 双指：arm「双指轻点=右键」+ 记录滚动起点；不发首次 move
    var touch2 = event.changedTouches[0];
    if (touch2) { _lastTouch = touch2; }
    var t1 = event.touches[0], t2 = event.touches[1];
    _twoFingerStartX = (t1.clientX + t2.clientX) / 2;
    _twoFingerStartY = (t1.clientY + t2.clientY) / 2;
    _lastYScroll = _twoFingerStartY;
    _twoFingerScrollActive = false;
    var _now2 = (typeof Date !== "undefined" && Date.now) ? Date.now() : 0;
    var _sameTime = (!_now2 || !_firstTouchAt) ? true : (_now2 - _firstTouchAt <= TWO_TAP_MAX_STAGGER);
    _twoFingerTap = _sameTime ? {
        x: _twoFingerStartX,
        y: _twoFingerStartY,
        moved: false
    } : null;
    event.preventDefault();
    event.stopPropagation();
}, { capture: true, passive: false });
// ==================== touchmove ====================
// ==================== MOVE 按帧合并（报告 P2⑫）====================
// 一帧内可能收到多个 touchmove。以前每个都 setTimeout 派发一次 ⇒ 同一帧里重复的 mousemove
// 让引擎做无用的命中测试、也让页内 GC 更频繁。
// 这里只保留"该帧最后一个点"，用 requestAnimationFrame 合并成一次派发；
// 没有 rAF 时（后台/受限环境）退回 16ms 定时器。
// ⚠️ 只丢中间点、保留终点 ⇒ 拖拽的最终落点不受影响。
var _pendingMove = null;
var _moveScheduled = false;
function scheduleMove(touch) {
    // 跨手势尚有旧按钮事件未发完时，当前手势的 move 先更新到屏障项里，待旧 up 发出后统一派发。
    if (_gestureMoveBarrier) {
        _gestureMoveBarrier.touch = touch;
        return;
    }
    _pendingMove = touch;
    if (_moveScheduled) { return; }
    _moveScheduled = true;
    var flush = function() {
        _moveScheduled = false;
        var pending = _pendingMove;
        _pendingMove = null;
        if (pending && _gestureTarget) {
            _gestureTarget.dispatchEvent(createMouseEvent("mousemove", pending, 0));
        }
    };
    if (typeof requestAnimationFrame === 'function') {
        requestAnimationFrame(flush);
    } else {
        setTimeout(flush, DELAY_TIME);
    }
}

document.addEventListener("touchmove", function(event) {
    // ⚠️ 只看 touchstart 定下的归属（B3）：命中面板的手势整段放行；
    //    从游戏区拖到面板上方时**必须继续发 move**（旧实现按 event.target 提前 return ⇒ 光标/植物卡在边界）
    if (_gestureTarget === null) return;
    // 三指及以上：consume，但不合成任何事件（与 touchstart 的"三指零事件"一致）
    if (event.touches.length >= 3) {
        _pendingMove = null;
        _moveScheduled = false;
        _twoFingerTap = null;
        _twoFingerScrollActive = false;
        _lastYScroll = null;
        event.preventDefault();
        event.stopPropagation();
        return;
    }
    var touch = event.changedTouches[0];
    if (touch) {
        _lastTouch = touch;   // 记住最新坐标：中断复位时用它补 up 比用陈旧坐标安全
        if (_activePress) { _activePress.upTouch = touch; }
    }

    if (event.touches.length === 2) {
        var t1 = event.touches[0], t2 = event.touches[1];
        var currentX = (t1.clientX + t2.clientX) / 2;
        var currentY = (t1.clientY + t2.clientY) / 2;

        // 双指轻点与滚动互斥：死区内只累计、不发 wheel；越过死区后才激活滚动。
        if (!_twoFingerScrollActive) {
            var moveX = currentX - _twoFingerStartX;
            var moveY = currentY - _twoFingerStartY;
            if (moveX * moveX + moveY * moveY > TWO_TAP_MAX_MOVE * TWO_TAP_MAX_MOVE) {
                _twoFingerScrollActive = true;
                _lastWheelX = null;
                _lastWheelY = null;
                if (_twoFingerTap) { _twoFingerTap.moved = true; }
            }
        }

        if (_twoFingerScrollActive && _lastYScroll !== null) {
            var deltaY = currentY - _lastYScroll;
            _lastYScroll = currentY;
            // 越过死区的首帧 delta 已包含整个待定阶段的累计纵向位移；此后任何非零纵向变化都不丢弃。
            if (Math.abs(deltaY) > 0.01) {
                var canvas = getGameCanvas();
                if (canvas) {
                    // 双指滚动不会触发单指 mousemove：先同步当前中点，避免
                    // UI.onMouseScroll 的 judgeMouseIsIn() 仍使用上一次单指留下的 Mouse._position。
                    var wheelScreenX = (t1.screenX + t2.screenX) / 2;
                    var wheelScreenY = (t1.screenY + t2.screenY) / 2;
                    var wheelMovedX = _lastWheelX === null ? Infinity : currentX - _lastWheelX;
                    var wheelMovedY = _lastWheelY === null ? Infinity : currentY - _lastWheelY;
                    if (wheelMovedX * wheelMovedX + wheelMovedY * wheelMovedY >
                        WHEEL_POINTER_SYNC_DISTANCE * WHEEL_POINTER_SYNC_DISTANCE) {
                        canvas.dispatchEvent(createMouseEvent("mousemove", {
                            clientX: currentX,
                            clientY: currentY,
                            screenX: wheelScreenX,
                            screenY: wheelScreenY
                        }, 0));
                        _lastWheelX = currentX;
                        _lastWheelY = currentY;
                    }
                    canvas.dispatchEvent(new WheelEvent('wheel', {
                        deltaY: deltaY * -TWO_FINGER_SCROLL_GAIN,
                        deltaMode: 0,
                        bubbles: true,
                        screenX: wheelScreenX,
                        screenY: wheelScreenY,
                        clientX: currentX,
                        clientY: currentY,
                        relatedTarget: null
                    }));
                    // onMouseScroll 被接受时会把游戏冷却设为 1；保守地重置后续按钮事件的闸门起点。
                    resetButtonGate();
                }
            }
        }
    }
    // MOVE：按下尚未发出时用 3px 阈值防抖；左键真正发出后进入拖拽，每帧发送最新位置（不丢小位移）。
    var dx = touch.clientX - _lastX;
    var dy = touch.clientY - _lastY;
    if (event.touches.length === 1) {
        var dragging = (_activePress !== null && _activePress.downEmitted);
        if ((dragging && (dx !== 0 || dy !== 0)) || dx * dx + dy * dy >= MOVE_THRESHOLD * MOVE_THRESHOLD) {
            _lastX = touch.clientX;
            _lastY = touch.clientY;
            scheduleMove(touch);
        }
    }
    event.preventDefault();
    event.stopPropagation();
}, { capture: true, passive: false });

// ==================== touchend / touchcancel ====================
// ⚠️ 顺序很关键：**先**把按下态收尾/入队（finishNormalPress），**再**放行 GP 面板。
//    · 以前把"命中面板就 return"放在最前面 ⇒ 从游戏区拖到 GP 按钮上松手时永远不发 mouseup
//      （按下态卡死 ⇒ 中途点不动植物）；
//    · 但完全不 return 也不行 ⇒ 这里是 capture 阶段，preventDefault/stopPropagation 会让
//      面板自己的触摸处理收不到事件（症状：整个 GP-Next 面板点不动）。
document.addEventListener("touchend", function(event) {
    var gestureOwned = (_gestureTarget !== null);   // 先记下归属：末尾会把 _gestureTarget 复位
    var touch = event.changedTouches[0];
    if (touch) {
        _lastTouch = touch;
        if (_activePress) { _activePress.upTouch = touch; }
    }
    // 多指手势里"抬起一根"不等于结束按下：等所有手指都离开再释放，
    // 否则一次双指手势会中途丢掉 mouseup（上一版的另一个回归）。
    if (event.touches.length === 0) {
        // 双指轻点（未滚动）→ 合成右键：先 move 定位，再 down/up（button=2）
        if (_twoFingerTap && !_twoFingerTap.moved && _gestureTarget) {
            var rightTarget = _gestureTarget;
            _pendingMove = null;
            _moveScheduled = false;
            var rf = { clientX: _twoFingerTap.x, clientY: _twoFingerTap.y, screenX: _twoFingerTap.x, screenY: _twoFingerTap.y };
            // 右键同样受游戏 2 帧冷却约束：定位 move 与 down/up 统一入 FIFO，
            // 右键 down 立即定位/按下，右键 up 等按钮闸门满足后再发（不再同步连发被吞）。
            pushMoveEvent(rightTarget, rf);
            pushButtonEvent("mousedown", rightTarget, rf, 2, null);
            pushButtonEvent("mouseup", rightTarget, rf, 2, null);
        }
        _twoFingerTap = null;
        _twoFingerScrollActive = false;
        _lastYScroll = null;
        // 正常单指松手：down 尚未到 16ms 时补发 down；随后 up 按帧感知闸门排队，条件满足立即发。
        finishNormalPress(touch || _lastTouch);
        _gestureTarget = null;
    }
    // ⚠️ 是否 consume 也按**手势归属**判（不再看 event.target）：
    //    · 面板手势（归属为 null）⇒ 原样放行 —— 这里是 capture 阶段，一旦 preventDefault/stopPropagation，
    //      面板自己的触摸处理就再也收不到事件（症状：GP-Next 面板整个点不动）；
    //    · 游戏手势 ⇒ consume。即使松手时手指移到了面板元素上，也仍然要 consume 并补 mouseup
    //      （旧实现按 target 提前 return ⇒ 这条路径漏发 up ⇒ 按下态卡死）。
    //    顺序：释放已在上面做完（末尾会把 _gestureTarget 复位，所以先用局部变量记住）。
    if (gestureOwned) {
        if (event.cancelable) event.preventDefault();
        event.stopPropagation();
    }
}, { capture: true, passive: false });

// A7：touchcancel —— 浏览器/系统接管手势时用它结束触摸（不会有 touchend）。
// 原实现没监听它，导致 mousedown 之后永远没有 mouseup ⇒ 中途触摸失效、重启才恢复。
document.addEventListener("touchcancel", function(event) {
    var gestureOwned = (_gestureTarget !== null);
    _lastYScroll = null;
    var touch = event.changedTouches[0];
    if (touch) {
        _lastTouch = touch;
        if (_activePress) { _activePress.upTouch = touch; }
    }
    _twoFingerTap = null;
    _twoFingerScrollActive = false;
    clearMoveBarrier();
    forceCancelActivePress('touchcancel');   // cancel 说明这次触摸已经作废 ⇒ 立即清理
    _gestureTarget = null;
    if (!gestureOwned) return;        // 面板手势放行（同上：释放已做，这里只管不拦）
    event.stopPropagation();
}, { capture: true, passive: false });

// ==================== 中断复位：失焦 / 切后台 / 画布消失 ====================
// 这三条路径都不会有 touchend/touchcancel，若停在"按下"态就会表现成"点不动"。
window.addEventListener('blur', function() {
    _twoFingerTap = null;
    _twoFingerScrollActive = false;
    _lastYScroll = null;
    clearMoveBarrier();
    forceCancelActivePress('window blur');
    _gestureTarget = null;
});
document.addEventListener('visibilitychange', function() {
    if (document.visibilityState === 'hidden') {
        _twoFingerTap = null;
        _twoFingerScrollActive = false;
        _lastYScroll = null;
        clearMoveBarrier();
        forceCancelActivePress('page hidden');
        _gestureTarget = null;
    }
});

// ==================== touch-action 兜底 ====================
// 我们靠 {capture:true,passive:false} + preventDefault 拦触摸；再补一层 CSS 兜底，
// 防止某些路径漏拦时浏览器自己去滚动/缩放。幂等：重复注入不会叠加。
(function installTouchActionStyle() {
    try {
        if (document.getElementById('touchpatch-touch-action')) { return; }
        var style = document.createElement('style');
        style.id = 'touchpatch-touch-action';
        style.textContent = '#GameDiv,#Cocos3dGameContainer,#GameCanvas{touch-action:none !important;}';
        var host = document.head || document.body || document.documentElement;
        if (host && host.appendChild) { host.appendChild(style); }
    } catch (e) {
        console.warn('[TouchPatch] 注入 touch-action 失败: ' + (e && e.message ? e.message : String(e)));
    }
})();

console.log('[TouchPatch] 触摸转鼠标事件已启用（帧感知按钮节流 + MOVE阈值过滤 + Wheel去抖），GP面板自动放行');

})();
