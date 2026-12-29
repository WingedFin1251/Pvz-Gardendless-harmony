(function () {
    'use strict';
// ==================== 性能档位（可调常量） ====================
// 真机实测（MatePad 11.5"S / DMG-W00，ArkWeb 6.1.0.120）：逐帧成本的 73~85% 是页内 JS 执行
// （CDP Profiler + Performance 指标实测），其中组件 update 仅约 11%，其余在引擎内部的
// 渲染数据更新（约 24%）与 DragonBones 骨骼推进（约 16%）以及 GC（约 9~10%）。
// 因此下面这些开关对本工程的帧率都没有正向收益，默认全部关闭；保留它们是为了后续按机型实验。
//   FRAME_RATE_CAP : 0 = 不改（payload 自身会设成 999，即不限帧）；>0 = 上限该帧率。
//                    注意：实测在重载场景把上限设为 60 反而更慢（交替 A/B：999 三轮 16.44/16.10/17.04 fps
//                    vs 60 三轮 12.77/14.82/15.14 fps，每帧 JS 从 45.6 ms 升到 51.1 ms），故默认 0。
//   RENDER_SCALE   : 0 = 不改（原生后备缓冲为 2.0 倍像素比）；例如 1.25 = 降低渲染分辨率
//   DISABLE_MSAA   : true = 创建 WebGL 上下文时关闭 MSAA
// 详见 docs/SHELL_PERF_2026-09-19.md。
(function () {
    var FRAME_RATE_CAP = 0;
    var RENDER_SCALE = 0;
    var DISABLE_MSAA = false;
    // 由壳层设置注入（1 / 0.75 / 0.5）。
    // Cocos 会把 devicePixelRatio 钳到 2×。Loader 的做法是真实 DPR 直接乘档位：
    // 真实 DPR 3.25 时 100% 有效值 2×（被钳）、50% = 1.625×；若先钳到 2× 再乘 0.5
    // 只剩 1.0×，会比 Loader 糊很多。这里以 Loader 的 50% 为低档基准、100%（2×）为高档基准，
    // 75% 取两者中点，既对齐 Loader 又保证 75% 确实有效。
    var hostRenderScale = (typeof window.__pvzRenderScale === 'number' && window.__pvzRenderScale > 0)
        ? window.__pvzRenderScale : 1;

    // 1) 渲染分辨率 / MSAA：必须在引擎创建 canvas 与 WebGL 上下文之前生效
    try {
        if (hostRenderScale > 0 && hostRenderScale < 1) {
            var realDpr = Object.getOwnPropertyDescriptor(window, 'devicePixelRatio');
            var capturedDpr = Number(window.devicePixelRatio) || 1;
            var readRealDpr = function () {
                if (realDpr && typeof realDpr.get === 'function') {
                    return realDpr.get.call(window);
                }
                return capturedDpr;
            };
            var renderDpr = function () {
                var capped = Math.min(readRealDpr(), 2);
                if (hostRenderScale >= 1) { return capped; }
                var low = Math.min(readRealDpr() * 0.5, capped);
                var progress = (1 - hostRenderScale) / 0.5;
                return capped - (capped - low) * progress;
            };
            Object.defineProperty(window, 'devicePixelRatio', {
                configurable: true,
                enumerable: realDpr ? realDpr.enumerable : true,
                get: renderDpr
            });
        } else if (RENDER_SCALE > 0) {
            Object.defineProperty(window, 'devicePixelRatio', {
                configurable: true,
                get: function () { return RENDER_SCALE; }
            });
        }
        if (DISABLE_MSAA) {
            var origGetContext = HTMLCanvasElement.prototype.getContext;
            HTMLCanvasElement.prototype.getContext = function (type, attrs) {
                if (type === 'webgl2' || type === 'webgl' || type === 'experimental-webgl') {
                    attrs = Object.assign({}, attrs || {}, { antialias: false });
                }
                return origGetContext.call(this, type, attrs);
            };
        }
    } catch (e) {
        console.warn('[perf] 渲染档位注入失败', e);
    }

    // 2) 帧率上限：必须反复纠正，一次赋值会被 payload 覆盖
    //    实测：payload 在引擎就绪后会把 frameRate 设为 999，一次性赋值随即失效
    //    （发布版运行时读到的就是 999），因此在启动后 30 秒内持续纠正。
    if (FRAME_RATE_CAP > 0) {
        var tries = 0;
        var timer = setInterval(function () {
            tries++;
            try {
                if (window.cc && window.cc.game && window.cc.game.frameRate !== FRAME_RATE_CAP) {
                    window.cc.game.frameRate = FRAME_RATE_CAP;
                    console.log('[perf] 帧率上限设为 ' + FRAME_RATE_CAP);
                }
            } catch (e) { /* ignore */ }
            if (tries > 300) { clearInterval(timer); }   // 100ms × 300 = 30s
        }, 100);
    }
})();

// ==================== GP-Next 血条覆盖层降频（默认关闭） ====================
// 真机实测（MatePad 11.5"S / DMG-W00，inGameScene，2026-09-19）：
//   hp-overlay 用 setInterval 每 200 ms 跑一次，每次约 16 ms，占用主线程 81.4 ms/s（约 8% 墙钟）；
//   但其中只有约 1.7 ms/次 是 JS 执行，其余是 Label 文本重绘 + 纹理上传（原生侧，不计入 ScriptDuration）。
//   机制：它每次都对 primaryLabel.string / secondaryLabel.string 无条件赋值，触发 Cocos 重新栅格化文本。
//   实测把周期放宽到 1/3：81.4 → 26.4 ms/s，主线程「非脚本」占比 16.6% → 10.9%（−5.7 点）。
//   HP_OVERLAY_INTERVAL_MULTIPLIER = 0 关闭（默认，不安装任何钩子）；3 = 每 3 个周期执行一次。
// 注意：这是**缓解**，不是根因修复——
//   ① 根因上游修一行即可：赋值前比较字符串是否变化（并在 active 未变时不重复赋值）；
//   ② GP-Next 设置里把「血条显示」的植物/僵尸/墓碑三项全关，该定时器会自行空转，效果比降频更彻底；
//   ③ 识别方式是注册栈里匹配 'hp-overlay-'，负载更新后若模块改名会失效（失效时行为不变，安全）。
(function () {
    var HP_OVERLAY_INTERVAL_MULTIPLIER = 0;
    if (HP_OVERLAY_INTERVAL_MULTIPLIER <= 1) { return; }   // 关闭时不安装钩子，零行为变化
    try {
        var origSetInterval = window.setInterval;
        window.setInterval = function (fn, ms) {
            var args = Array.prototype.slice.call(arguments, 2);
            if (typeof fn !== 'function') { return origSetInterval.apply(window, arguments); }
            var stack = '';
            try { stack = new Error().stack || ''; } catch (e) { /* ignore */ }
            if (stack.indexOf('hp-overlay-') === -1) { return origSetInterval.apply(window, arguments); }
            var n = 0;
            var wrapped = function () {
                if ((n++ % HP_OVERLAY_INTERVAL_MULTIPLIER) !== 0) { return; }
                return fn.apply(this, arguments);
            };
            console.log('[perf] hp-overlay 定时器降频 x' + HP_OVERLAY_INTERVAL_MULTIPLIER + '（原周期 ' + ms + ' ms）');
            return origSetInterval.apply(window, [wrapped, ms].concat(args));
        };
    } catch (e) {
        console.warn('[perf] hp-overlay 降频注入失败', e);
    }
})();

})();
