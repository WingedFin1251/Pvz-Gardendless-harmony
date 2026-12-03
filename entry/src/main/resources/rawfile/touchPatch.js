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
    allowFixedInteractive: true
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

function isGpPanelElement(target) {
    var rules = PASS_THROUGH_RULES;
    // A8：负载用 <dialog>.showModal() 弹的窗口（更新说明 / 音乐包 / Github 关卡）必须交给 DOM，
    // 否则框里的关闭按钮点不动。
    if (rules.modalSelector && typeof document.querySelector === 'function' &&
        document.querySelector(rules.modalSelector)) {
        return true;
    }
    var el = target;
    while (el && el !== document.body) {
        var elId = typeof el.id === 'string' ? el.id : '';
        // ① 画布/容器：永远按游戏输入处理（先于一切放行规则）
        if (rules.gameInputIds[elId] || el === getGameCanvas()) {
            return false;
        }
        // ② id / 前缀
        if (elId && (rules.allowIds[elId] || hasAnyPrefix(elId, rules.allowIdPrefixes))) {
            return true;
        }
        // ③ class 契约
        if (el.classList && hasAnyClass(el.classList, rules.allowClasses)) {
            return true;
        }
        // ④ 属性契约（模组显式标记，推荐方式）
        if (typeof el.hasAttribute === 'function' && hasAnyAttr(el, rules.allowAttrs)) {
            return true;
        }
        // ⑤ 固定定位且可交互（通用兜底）
        if (rules.allowFixedInteractive && typeof window.getComputedStyle === 'function') {
            try {
                var cs = window.getComputedStyle(el, null);
                if (cs && cs.position === 'fixed' && cs.pointerEvents !== 'none' && cs.display !== 'none') {
                    return true;
                }
            } catch (styleErr) { }
        }
        // ⑥ 输入类元素
        if (rules.allowTags[el.tagName] ||
            (rules.allowEditable && el.isContentEditable === true)) {
            return true;
        }
        el = el.parentElement;
    }
    return false;
}
// ==================== 触摸转鼠标事件（优化版） ====================
var DELAY_TIME = 16;
var MOVE_THRESHOLD = 3; // 像素移动阈值：参考Android版 moveThreshold=20f/density≈7物理px，折半为3CSSpx
var _lastX = 0, _lastY = 0, _lastYScroll = null;

// ==================== 按下态看门狗（修"游戏中途触摸失效"） ====================
// 症状：游戏一开始正常，中途突然点不动植物（种植失效），重启后恢复。
// 根因：本层把触摸翻译成合成鼠标事件，但 mousedown 与 mouseup **不对称**：
//   · 浏览器可以用 touchcancel 结束一次触摸（滚动/手势被系统接管等），原实现**没监听**它
//     ⇒ mousedown 发出去了、mouseup 永远不来 ⇒ 页面停在"鼠标按住"态，Cocos 以为一直在拖拽；
//   · mousedown 是延迟 16ms 派发的，极短点击会让 mouseup 先于 mousedown；
//   · touchend 里若命中 GP 面板会提前 return ⇒ 从游戏区拖到 GP 按钮上松手也不发 mouseup。
// 这里维护一个"当前按下的目标"，任何结束路径都走 releasePress 补发 mouseup；
// 并且**下一次 touchstart 时若发现残留按下态，先补发一次**（自愈，用户无需重启）。
var _pressedTarget = null;   // 已按下（或即将按下）的目标
var _pressTimer = -1;        // 尚未执行的 mousedown 定时器
var _lastTouch = null;       // 最近一次触摸对象（用于补发 mouseup 时的坐标）
// 本次手势的"归属"：touchstart 时判定一次，之后 move/end 都只看它，不再逐事件判 target。
//   · 命中 GP 面板 ⇒ 置 null（整段手势原样放行，不翻译、不拦截）
//   · 否则 ⇒ 解析成 canvas（见 eventTarget），本次手势所有合成事件都打到它
var _gestureTarget = null;

// 双指轻点 → 右键（三指在手机上常被系统手势抢走，且很难同步按下）
var _twoFingerTap = null;
var TWO_TAP_MAX_MOVE = 12;   // 双指中点位移超过它就算滚动，不算轻点
var _firstTouchAt = 0;       // 第一根手指落下的时间戳（判定“双指是否同时按下”）
var TWO_TAP_MAX_STAGGER = 160;   // 两指落下间隔超过它就当“先后两次单指”，不判右键

/** 上一次释放还在 16ms 延迟队列里时，让它的 mouseup 先落地（保证 up 先于本次 down） */
var _releaseTimer = -1;
var _pendingReleaseFire = null;

function flushPendingRelease() {
    if (_releaseTimer !== -1) {
        clearTimeout(_releaseTimer);
        _releaseTimer = -1;
        var fn = _pendingReleaseFire;
        _pendingReleaseFire = null;
        if (fn) {
            try { fn(); } catch (e) { /* ignore */ }
        }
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

/** 多指手势开始：左键还没发出 ⇒ 静默取消；已经发出 ⇒ 补 up 结束左键态（保留手势归属） */
function cancelOrReleaseLeftPress(reason) {
    // 先丢弃待发 move：双指语义由中点决定，把单指残留位移冲刷出去只会让光标抖一下
    _pendingMove = null;
    _moveScheduled = false;
    if (_pressTimer !== -1) {
        clearTimeout(_pressTimer);
        _pressTimer = -1;
        _pressedTarget = null;
        return;
    }
    if (_pressedTarget) {
        var saved = _gestureTarget;
        releasePress(reason, 0);
        _gestureTarget = saved;
    }
}

/** 结束一次按下：必要时**补发 mousedown**（保证轻点也算点击），再发 mouseup */
function releasePress(reason, delayMs) {
    // 1) 上一跳还在延迟队列里的 mouseup 先落地（up 必须先于新的 down）
    flushPendingRelease();
    // 2) 松手前补上同帧内尚未派发的最后一条 move
    flushPendingMove();
    // 本次手势到此为止：归属复位（up 用的是已经复制走的 _pressedTarget，不受影响）
    _gestureTarget = null;
    if (_pressTimer !== -1) {
        // ⚠️ 这里**不能只 clearTimeout**：mousedown 是延迟 DELAY_TIME(16ms) 派发的，
        // 若轻点比 16ms 还短，clearTimeout 就等于"这次触摸从未按下" ⇒ 游戏收不到点击
        // ⇒ 表现就是"轻轻一按种不下去、要稍微停留一下才行"。
        // 正解：补发一个 mousedown（合成一次完整点击），后续照常发 mouseup。
        clearTimeout(_pressTimer);
        _pressTimer = -1;
        if (_pressedTarget) {
            try {
                _pressedTarget.dispatchEvent(createMouseEvent("mousedown", _lastTouch, 0));
            } catch (e) {
                console.error('[TouchPatch] 补发 mousedown 失败: ' + (e && e.message ? e.message : String(e)));
            }
        }
    }
    if (!_pressedTarget) {
        return;
    }
    var target = _pressedTarget;
    _pressedTarget = null;
    var touch = _lastTouch;
    var fire = function() {
        _releaseTimer = -1;
        _pendingReleaseFire = null;
        try {
            target.dispatchEvent(createMouseEvent("mouseup", touch, 0));
        } catch (e) {
            console.error('[TouchPatch] 补发 mouseup 失败: ' + (e && e.message ? e.message : String(e)));
        }
    };
    if (delayMs && delayMs > 0) {
        _pendingReleaseFire = fire;
        _releaseTimer = setTimeout(fire, delayMs);
    } else {
        fire();
    }
    if (reason) {
        // 用 warn 级：页面的 console.log/info 不进 hilog，warn 才进 —— 便于真机排查
        console.warn('[TouchPatch] 已释放残留按下态（' + reason + '）');
    }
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
        // 自愈：上一次按下若没正常抬起（touchcancel / 拖到 GP 面板松手 / 极短点击），先补一次 up
        releasePress('新的 touchstart 到来时仍有残留按下态', 0);
        if (isGpPanelElement(event.target)) {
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
        gestureTarget.dispatchEvent(createMouseEvent("mousemove", touch1, 0));
        _lastX = touch1.clientX;
        _lastY = touch1.clientY;
        var downTouch = touch1;
        _pressedTarget = gestureTarget;
        _pressTimer = setTimeout(function() {
            _pressTimer = -1;
            try {
                gestureTarget.dispatchEvent(createMouseEvent("mousedown", downTouch, 0));
            } catch (e) {
                console.error('[TouchPatch] 派发 mousedown 失败: ' + (e && e.message ? e.message : String(e)));
                _pressedTarget = null;
            }
        }, DELAY_TIME);
        event.preventDefault();
        event.stopPropagation();
        return;
    }

    // ② 多指升级：先丢弃待发 move（必须早于 releasePress），再收尾左键态
    cancelOrReleaseLeftPress('升级为多指手势');

    // ③ 三指及以上：consume，但不合成任何事件（把三指留给系统，避免"半放行"）
    if (fingerCount >= 3) {
        _twoFingerTap = null;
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
    _lastYScroll = (t1.clientY + t2.clientY) / 2;
    var _now2 = (typeof Date !== "undefined" && Date.now) ? Date.now() : 0;
    var _sameTime = (!_now2 || !_firstTouchAt) ? true : (_now2 - _firstTouchAt <= TWO_TAP_MAX_STAGGER);
    _twoFingerTap = _sameTime ? {
        x: (t1.clientX + t2.clientX) / 2,
        y: (t1.clientY + t2.clientY) / 2,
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
        event.preventDefault();
        event.stopPropagation();
        return;
    }
    var touch = event.changedTouches[0];
    if (touch) { _lastTouch = touch; }   // 记住最新坐标：中断复位时用它补 up 比用陈旧坐标安全

    if (event.touches.length === 2) {
        var t1 = event.touches[0], t2 = event.touches[1];
        var currentY = (t1.clientY + t2.clientY) / 2;

        if (_lastYScroll !== null) {
            var deltaY = currentY - _lastYScroll;
            if (Math.abs(deltaY) > 2) { // 去抖动：微小滚动不创建WheelEvent
                var canvas = getGameCanvas();
                if (canvas) {
                    canvas.dispatchEvent(new WheelEvent('wheel', {
                        deltaY: deltaY * -3,
                        deltaMode: 0,
                        bubbles: true,
                        screenX: (t1.screenX + t2.screenX) / 2,
                        screenY: (t1.screenY + t2.screenY) / 2,
                        clientX: (t1.clientX + t2.clientX) / 2,
                        clientY: currentY,
                        relatedTarget: null
                    }));
                }
            }
        }
        _lastYScroll = currentY;
    }

    // 双指轻点判定：中点位移超过阈值就算滚动（后续发 wheel），不再算右键
    if (_twoFingerTap && event.touches.length === 2) {
        var m1 = event.touches[0], m2 = event.touches[1];
        var mx = (m1.clientX + m2.clientX) / 2;
        var my = (m1.clientY + m2.clientY) / 2;
        var ddx = mx - _twoFingerTap.x, ddy = my - _twoFingerTap.y;
        if (ddx * ddx + ddy * ddy > TWO_TAP_MAX_MOVE * TWO_TAP_MAX_MOVE) {
            _twoFingerTap.moved = true;
        }
    }
    // MOVE：阈值过滤（少发）＋ 按帧合并（同帧只发最后一个点）
    var dx = touch.clientX - _lastX;
    var dy = touch.clientY - _lastY;
    if (event.touches.length === 1 && dx * dx + dy * dy >= MOVE_THRESHOLD * MOVE_THRESHOLD) {
        _lastX = touch.clientX;
        _lastY = touch.clientY;
        scheduleMove(touch);
    }
    event.preventDefault();
    event.stopPropagation();
}, { capture: true, passive: false });

// ==================== touchend / touchcancel ====================
// ⚠️ 顺序很关键：**先**释放按下态（releasePress），**再**放行 GP 面板。
//    · 以前把"命中面板就 return"放在最前面 ⇒ 从游戏区拖到 GP 按钮上松手时永远不发 mouseup
//      （按下态卡死 ⇒ 中途点不动植物）；
//    · 但完全不 return 也不行 ⇒ 这里是 capture 阶段，preventDefault/stopPropagation 会让
//      面板自己的触摸处理收不到事件（症状：整个 GP-Next 面板点不动）。
document.addEventListener("touchend", function(event) {
    var gestureOwned = (_gestureTarget !== null);   // 先记下归属：releasePress 会把它复位
    var touch = event.changedTouches[0];
    if (touch) { _lastTouch = touch; }
    // 多指手势里"抬起一根"不等于结束按下：等所有手指都离开再释放，
    // 否则一次双指手势会中途丢掉 mouseup（上一版的另一个回归）。
    if (event.touches.length === 0) {
        // 双指轻点（未滚动）→ 合成右键：先 move 定位，再 down/up（button=2）
        if (_twoFingerTap && !_twoFingerTap.moved && _gestureTarget) {
            _pendingMove = null;
            _moveScheduled = false;
            var rf = { clientX: _twoFingerTap.x, clientY: _twoFingerTap.y, screenX: _twoFingerTap.x, screenY: _twoFingerTap.y };
            try {
                _gestureTarget.dispatchEvent(createMouseEvent("mousemove", rf, 0));
                _gestureTarget.dispatchEvent(createMouseEvent("mousedown", rf, 2));
                _gestureTarget.dispatchEvent(createMouseEvent("mouseup", rf, 2));
            } catch (e) {
                console.error('[TouchPatch] 双指右键派发失败: ' + (e && e.message ? e.message : String(e)));
            }
        }
        _twoFingerTap = null;
        _lastYScroll = null;
        releasePress(null, DELAY_TIME);   // 保持原有的 16ms 延迟，行为与改动前一致
    }
    // ⚠️ 是否 consume 也按**手势归属**判（不再看 event.target）：
    //    · 面板手势（归属为 null）⇒ 原样放行 —— 这里是 capture 阶段，一旦 preventDefault/stopPropagation，
    //      面板自己的触摸处理就再也收不到事件（症状：GP-Next 面板整个点不动）；
    //    · 游戏手势 ⇒ consume。即使松手时手指移到了面板元素上，也仍然要 consume 并补 mouseup
    //      （旧实现按 target 提前 return ⇒ 这条路径漏发 up ⇒ 按下态卡死）。
    //    顺序：释放已在上面做完（releasePress 会把 _gestureTarget 复位，所以先用局部变量记住）。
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
    if (touch) { _lastTouch = touch; }
    releasePress('touchcancel', 0);   // cancel 说明这次触摸已经作废 ⇒ 立即释放
    if (!gestureOwned) return;        // 面板手势放行（同上：释放已做，这里只管不拦）
    event.stopPropagation();
}, { capture: true, passive: false });

// ==================== 中断复位：失焦 / 切后台 / 画布消失 ====================
// 这三条路径都不会有 touchend/touchcancel，若停在"按下"态就会表现成"点不动"。
window.addEventListener('blur', function() {
    releasePress('window blur', 0);
});
document.addEventListener('visibilitychange', function() {
    if (document.visibilityState === 'hidden') {
        releasePress('page hidden', 0);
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

console.log('[TouchPatch] 触摸转鼠标事件已启用（优化版：MOVE阈值过滤+Wheel去抖），GP面板自动放行');

})();
