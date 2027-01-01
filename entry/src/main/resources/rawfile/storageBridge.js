(function () {
    'use strict';
// ==================== localStorage 持久化桥接 ====================
(function() {
    // 需要持久化到 Preferences 的 localStorage 键。
    //   · PvZ2_PlayerProperties / PvZ2_Settings：游戏存档与游戏设置（payload 自己读写）
    //   · gp-next-settings：GP-Next 面板自己的设置（帧率上限 / 实验开关 / overlayHotkey），
    //     由壳层的 GpNextShim 在 document-start 写入 jsModding 开关，PanelActions 也会改写它。
    // 原生侧不设第二个白名单（PreferenceStore.save/load 直接存取），所以只要这里加上即可。
    var PERSIST_KEYS = ['PvZ2_PlayerProperties', 'PvZ2_Settings', 'gp-next-settings'];

    // A1：除固定键外，**前缀匹配**的键也要持久化。
    // 原因：第三方模组的键名由它自己定义、而且是动态的（例如「植物等级扩展」全部落在 gpn_ 下：
    //   gpn_killlevel_plantkills_v3 / gpn_killlevel_plantproduces_v3 / gpn_level_log_db …），
    // 固定白名单永远列不全 —— 结果是"清一次系统缓存，模组的游玩数据就归零"。
    var PERSIST_PREFIXES = ['gpn_'];
    // 护栏：避免异常键名/超大值把 Preferences 撑坏。
    // 注意 gpn_killlevel_pvbackup_v1 是"玩家档备份"，实测可能到约 175KB，故单值上限取 256KB。
    var PERSIST_MAX_VALUE_BYTES = 256 * 1024;
    var PERSIST_MAX_KEYS = 64;
    var PERSIST_MAX_KEY_LEN = 128;
    // 取证用：每个键只上报一次（键名 + 长度），便于确认"模组到底写了哪些键、有多大"
    var reportedKeys = {};

    function shouldPersist(key) {
        if (typeof key !== 'string' || key.length === 0 || key.length > PERSIST_MAX_KEY_LEN) { return false; }
        if (PERSIST_KEYS.indexOf(key) !== -1) { return true; }
        for (var i = 0; i < PERSIST_PREFIXES.length; i++) {
            if (key.indexOf(PERSIST_PREFIXES[i]) === 0) { return true; }
        }
        return false;
    }

    /**
     * 旧版手机调参留下的 GP-Next 滚动实验值：wheel=2.9 / discreteMinIntervalMs=360。
     * 前者把普通滚轮放大 2.9 倍，后者让卡槽/离散滚动最快 360ms 才走一步，实际手感是
     * “普通滚动飞快、卡槽滚动发黏跳步”。只在触摸模式、且两个值精确等于这组实验值时
     * 迁回默认 1/0；用户其它自定义值一律保留。
     */
    function migrateLegacyScrollSettings(key, value) {
        if (key !== 'gp-next-settings' || window.__gpLegacyScrollMigration !== true ||
            typeof value !== 'string') {
            return value;
        }
        try {
            var settings = JSON.parse(value);
            var scroll = settings && settings.scrollSensitivity;
            if (scroll && scroll.enabled !== false &&
                Math.abs(Number(scroll.wheel) - 2.9) < 0.000001 &&
                Number(scroll.discreteMinIntervalMs) === 360) {
                scroll.wheel = 1;
                scroll.discreteMinIntervalMs = 0;
                console.warn('[localStorage] 迁移旧版 GP-Next 滚动实验值: wheel 2.9→1, discreteMinIntervalMs 360→0');
                return JSON.stringify(settings);
            }
        } catch (err) {
            // 损坏的 JSON 保持原样，交给原流程处理
        }
        return value;
    }

    function reportKeyOnce(key, value) {
        if (reportedKeys[key]) { return; }
        reportedKeys[key] = true;
        var bytes = (typeof value === 'string') ? value.length : -1;
        console.info('[localStorage][persist] ' + key + ' (' + bytes + ' 字符)');
    }

    function waitForNativeStorage(callback, maxAttempts) {
        maxAttempts = maxAttempts || 50;
        var attempts = 0;
        var check = function() {
            if (window.NativeStorage && typeof window.NativeStorage.saveToNative === 'function') {
                callback();
            } else if (++attempts < maxAttempts) {
                setTimeout(check, 100);
            } else {
                console.warn('[localStorage] NativeStorage 未就绪，存档将不会持久化');
            }
        };
        check();
    }

    var originalSetItem = localStorage.setItem;
    var originalGetItem = localStorage.getItem;

    // ⭐ 值未变则跳过（性能审查报告附录 A 认定的掉帧主因）。
    //   花园格子 / 骆驼关的 update() 会**逐帧**写同一个键 ⇒ 旧实现每帧都：
    //     ① 把整个 value 跨进程 JSB 搬一遍（存档实测可达 175KB），
    //     ② 在 JS 侧新建一个 Promise + catch 闭包（喂 GC）。
    //   这里记下"上次真正镜像出去的值"，相同就直接返回。
    //   注意：ArkTS 侧本来就有 flush 去抖（400ms/1500ms），真正贵的是这次**跨进程搬运**，
    //   所以去重必须做在 JS 侧、且必须在调用 saveToNative 之前。
    //   ⚠️ 用 === 比较字符串是正确的：JS 按内容比较，长度不同会立刻短路；
    //      比"每帧算一次哈希"便宜得多（后者要遍历整个 175KB）。
    var lastMirrored = {};



    // ⭐ 按 key 节流合并（真机实测：真正的花园里 ~18.6 次/秒、每次约 107KB ⇒ ≈2.0 MB/s 跨进程搬运，
    //   而且**每次都写新值**（grownTime / waterCD 这类浮点在变）⇒ "值未变则跳过"在那里挡不掉任何一次）。
    //   但跨进程发这么密是**可证明的浪费**：ArkTS 侧的磁盘写本来就按 400ms/1500ms 去抖
    //   ⇒ 200ms 内发两次，第二次必然只是覆盖同一个待写值。
    //   ⇒ 这里每个键最多每 MIRROR_MIN_INTERVAL_MS 镜像一次，期间只保留**最新值**。
    //   游戏的真状态在 localStorage 里已同步写好（镜像只为跨重启持久化），读路径不受影响
    //   ⇒ 只丢"最后 200ms 的中间态"，而磁盘写本来也要等 400ms+。
    var MIRROR_MIN_INTERVAL_MS = 200;
    var mirrorPending = {};   // key -> { value, timer }

    function sendMirror(key, value) {
        if (lastMirrored[key] === value) { return; }
        lastMirrored[key] = value;
        reportKeyOnce(key, value);
        window.NativeStorage.saveToNative(key, value).catch(function(e) {
            console.error('[localStorage] 保存 ' + key + ' 失败', e);
        });
    }

    function flushMirrorAll() {
        for (var k in mirrorPending) {
            if (mirrorPending.hasOwnProperty(k)) {
                var slot = mirrorPending[k];
                if (slot.timer) { clearTimeout(slot.timer); }
                delete mirrorPending[k];
                sendMirror(k, slot.value);
            }
        }
    }

    localStorage.setItem = function(key, value) {
        originalSetItem.call(localStorage, key, value);
        if (shouldPersist(key) && window.NativeStorage) {
            if (typeof value === 'string' && value.length > PERSIST_MAX_VALUE_BYTES) {
                console.warn('[localStorage] 跳过持久化（值过大）: ' + key + ' ' + value.length + ' 字符');
                return;
            }
            var existing = mirrorPending[key];
            if (existing) {
                existing.value = value;   // 只覆盖值、不新建定时器 ⇒ 一个窗口只发一次
                return;
            }
            var slot = { value: value, timer: 0 };
            mirrorPending[key] = slot;
            slot.timer = setTimeout(function() {
                delete mirrorPending[key];
                sendMirror(key, slot.value);
            }, MIRROR_MIN_INTERVAL_MS);
        }
    };

    // ⚠️ 页面要走了必须把待发的刷出去，否则丢最后一次。
    //   （ArkTS 侧 onPageHide 的 flushNow 只刷"已 put 的"，管不了 JS 侧还在待发的。）
    window.addEventListener('pagehide', flushMirrorAll);
    document.addEventListener('visibilitychange', function() {
        if (document.visibilityState === 'hidden') { flushMirrorAll(); }
    });

    waitForNativeStorage(function() {
        console.log('[localStorage] 开始恢复存档');
        // A1 关键：清缓存后页面侧一个键都不知道，**必须由原生侧枚举**出"曾被持久化的键"。
        // 原生侧未实现该接口时退回固定白名单（保证兼容）。
        var keyListPromise;
        if (typeof window.NativeStorage.persistedKeys === 'function') {
            // ⚠️ 必须先用 Promise.resolve() 归一：JavaScriptProxy 返回的是**原生 JSPromise**，
            // 它的 .then() 不是标准 Promise 链 —— **回调的返回值会被直接丢弃**（恒定解析成 null）。
            // 少了这一层，下面的 keys.map(...) 就会拿到 null 而抛
            // "Cannot read properties of null (reading 'map')"（真机实测的正是这个错）。
            // 这与 shim 里 invoke() 的处理是同一个坑，别再踩第三遍。
            keyListPromise = Promise.resolve(window.NativeStorage.persistedKeys()).then(function(text) {
                var list = JSON.parse(text);
                if (Object.prototype.toString.call(list) !== '[object Array]' || list.length === 0) {
                    return PERSIST_KEYS;
                }
                // 与固定白名单合并去重
                var merged = PERSIST_KEYS.slice();
                for (var i = 0; i < list.length; i++) {
                    if (merged.indexOf(list[i]) === -1) { merged.push(list[i]); }
                    if (merged.length >= PERSIST_MAX_KEYS) { break; }
                }
                console.info('[localStorage] 原生侧已持久化 ' + list.length + ' 个键（含模组键）');
                return merged;
            }).catch(function(e) {
                console.warn('[localStorage] 取键列表失败，退回固定白名单', e);
                return PERSIST_KEYS;
            });
        } else {
            keyListPromise = Promise.resolve(PERSIST_KEYS);
        }
        keyListPromise.then(function(keys) {
        Promise.all(keys.map(function(key) {
            return window.NativeStorage.loadFromNative(key).then(function(nativeValue) {
                // 只要原生侧有值就覆盖：原生副本是「最后一次写入」的权威版本。
                // 原来这里还要求 !originalGetItem(key)（页面侧没有值才恢复）—— 但 gp-next-settings
                // 会被 GpNextShim 在 document-start 写入 jsModding 开关，于是它永远恢复不了；
                // 去掉该条件后，jsModding 也会随之进入持久化副本（shim 的写入同样走 setItem 覆写）。
                if (nativeValue) {
                    // ⭐ A6 修复：本次页面加载如果刚刚导入过数据，**不能**再拿原生旧值覆盖。
                    //   回填是异步的（persistedKeys/loadFromNative 都是 Promise），而导入是在注入脚本
                    //   末尾同步执行的 ⇒ 不加这道判断时，回填晚一步到达就会把导入结果整键盖回旧值
                    //   （症状：导出→导入后"没有用 / 数据像失效了"）。
                    if (window.__pvzImportedKeys && window.__pvzImportedKeys[key]) {
                        console.warn('[localStorage] 跳过回填（本次已导入）: ' + key);
                        return;
                    }
                    var restoredValue = migrateLegacyScrollSettings(key, nativeValue);
                    originalSetItem.call(localStorage, key, restoredValue);
                    if (restoredValue !== nativeValue) {
                        // 走打过钩子的 setItem：把迁移后的值镜像回原生 Preferences，避免每次启动重迁。
                        localStorage.setItem(key, restoredValue);
                    }
                    console.log('[localStorage] 恢复 ' + key + ' 成功');
                }
            }).catch(function(e) { console.error('恢复 ' + key + ' 失败', e); });
        })).then(function() {
            console.log('[localStorage] 存档恢复完成');
            // ⭐ A6 修复（第二道保险）：回填过程中可能已经把某些导入键写回来了（比如回填先于导入
            //   的 Promise 结算、或者回填只覆盖了部分键）。这里在回填**全部结束后**把导入值再写一遍：
            //   · 写 localStorage 用的是**打过钩子的** setItem ⇒ 同时镜像进原生副本，
            //     下一次启动回填读到的就是导入后的值；
            //   · 因为 __pvzImportedKeys 已在前一步挡住覆盖，这里通常是空操作，只在竞态下有用。
            var imported = window.__pvzImportedEntries;
            if (imported && typeof imported === 'object') {
                var reapplied = 0;
                for (var ik in imported) {
                    if (Object.prototype.hasOwnProperty.call(imported, ik)
                        && typeof imported[ik] === 'string'
                        && localStorage.getItem(ik) !== imported[ik]) {
                        localStorage.setItem(ik, imported[ik]);
                        reapplied++;
                    }
                }
                console.warn('[A6] 回填结束后复核导入数据: ' + (reapplied === 0
                    ? '全部一致，无需重写'
                    : '重写 ' + reapplied + ' 个键'));
                delete window.__pvzImportedEntries;
                delete window.__pvzImportedKeys;
            }
        });
        });
    });
})();


// ==================== A6：手动导出 / 导入（供原生侧经 runJavaScript 调用）====================
// 与上面的 A1 自动镜像**互不干扰**：A1 是 setItem 钩子被动触发，这里是原生主动调用。
// 手动导出按"求全"设计：全收，一个不落（含模组日志键）。
window.__pvzStorageExport = function () {
    try {
        var out = {};
        for (var i = 0; i < localStorage.length; i++) {
            var k = localStorage.key(i);
            out[k] = localStorage.getItem(k);
        }
        return JSON.stringify(out);
    } catch (e) {
        return '__PVZ_ERR__' + (e && e.message ? e.message : String(e));
    }
};

// 导入的**同步**应用（A6.2）：
//   · 由原生侧把待应用 JSON **内联进 document-start 的注入脚本**后调用，
//     因此这一步发生在**负载任何代码之前** → 游戏启动时读到的就是导入后的数据。
//   · 之所以必须同步：若在游戏运行中写 localStorage，游戏内存里的旧存档会被定期/退出时写回，
//     把导入结果覆盖掉（实测游戏会周期性回写存档）。
window.__pvzApplyImportSync = function (jsonText) {
    try {
        var obj = JSON.parse(jsonText);
        if (!obj || typeof obj !== 'object') { return -1; }
        var n = 0;
        // ⭐ A6 修复：登记"本次导入涉及哪些键"。A1 的启动回填是异步的，会晚于这里发生，
        //   必须让它知道这些键已经是"用户导入的新值"，不许再拿原生旧值盖回去。
        window.__pvzImportedEntries = obj;
        window.__pvzImportedKeys = {};
        for (var k in obj) {
            if (Object.prototype.hasOwnProperty.call(obj, k) && typeof obj[k] === 'string') {
                // 只覆盖、从不删除：文件里没有的键一律保留
                localStorage.setItem(k, obj[k]);
                window.__pvzImportedKeys[k] = true;
                n++;
            }
        }
        console.warn('[A6] 已在文档开头同步应用导入数据: ' + n + ' 个键');
        // 应用成功即清掉暂存位（写空串；读取侧把空串视为"没有待应用数据"），保证只应用一次。
        // 复用既有的 saveToNative：PreferenceStore.save 不做键名白名单校验，只限值大小。
        if (window.NativeStorage && typeof window.NativeStorage.saveToNative === 'function') {
            Promise.resolve(window.NativeStorage.saveToNative('__a6_pending_import', '')).catch(function () {});
        }
        return n;
    } catch (e) {
        console.error('[A6] 同步应用导入数据失败: ' + (e && e.message ? e.message : String(e)));
        return -1;
    }
};
})();
