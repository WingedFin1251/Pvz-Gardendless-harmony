# 负载与本地资源加载

> 状态：2026-12-19 按当前壳层结构更新。回答：本地游戏资源、注入脚本、沙箱与存档分别走哪条通道。
> 相关文档：[架构概览](ARCHITECTURE.md)、[模块说明](MODULES.md)、[构建与负载](BUILD.md)。

## 1. 三套体系

| 体系 | 读/写对象 | 通道 | 当前落点 |
| :--- | :--- | :--- | :--- |
| **① 只读游戏负载** | `rawfile/game/**` | `https://cocos.local/...` URL 拦截 | `services/web/WebSession.ets` → `services/web/PayloadServer.ets` |
| **② 可写 GP-Next 沙箱** | `filesDir/gp-next/**` | `__gpNextNative.invoke` JS 代理 | `services/gpnext/GpNextBridge.ets` 及 `services/gpnext/` 各服务 |
| **③ 持久化偏好** | Preferences 库 `game_save` | `NativeStorage` 代理 / 壳层 `Preferences` | `services/storage/PreferenceStore.ets`、`ShellPrefs.ets`；页面侧 `rawfile/storageBridge.js` |

② 不经过 URL 拦截器，而是由原生桥受路径守卫约束地读写真实目录；③ 与资源加载无关。本页主要说明 ① 与注入脚本。

## 2. 请求链路

```text
Cocos 请求 https://cocos.local/assets/...
  → GameWebView.onInterceptRequest
  → WebSession.servePayload(url)
  → PayloadServer.serve(url, $rawfile, controlMode)
  → rawfile/<路径> 的 Resource 句柄
  → WebResourceResponse(200, MIME, 文本编码)
```

`PayloadServer` 的处理顺序：

1. 仅处理 `https://cocos.local/`，其余 URL 返回 `null` 交给系统。
2. **先切掉 query，再 `decodeURIComponent`**。
3. 解码后拒绝含 `..`、反斜杠或 NUL 的路径，返回 403；畸形转义按未找到处理。
4. `PAYLOAD_DIR = 'game/'`。请求路径不以 `game/` 开头、且不属于壳层 rawfile 根文件时，补 `game/` 前缀。
   - 不补前缀的壳层根文件：`touchPatch.js`、`storageBridge.js`、`perfHooks.js`。
   - 负载自带的 `index.html` 用 `/assets/...` 根绝对路径引用自身模块，因此需要补前缀。
5. 按扩展名给出 MIME：`html` / `js` / `wasm` / `json` / `css`、常见图片、音频、视频、字体、`txt`、`xml`、`csv`、`svg` 等；未知类型一律 `application/octet-stream`。
6. 把 `$rawfile(path)` 返回的 `Resource` 直接交给 ArkWeb，由内核读取。**不在 ArkTS 堆里同步读整文件或做 LRU 缓存**；历史上加入的整文件 LRU 实测命中率 0–1%，却额外占用约 140MB native 堆，已移除。

`onInterceptRequest` 必须同步返回响应，不能 `await`；直接传入 `Resource` 句柄是当前的做法。

## 3. 编码与 CodeCache

- 文本类 MIME（`text/*`、`application/javascript`、`application/json`、`application/xml`）才设置响应编码 `utf-8`；图片、音频、WASM、字体等二进制不设置编码，避免内核按文本解码字节。
- JS 响应可带 `ResponseDataID` 让 ArkWeb 生成 CodeCache；该值由 `PayloadServer.buildResponse` 计算：取**实际读取的路径**（有字节长度时再附长度）做哈希。
- `ResponseDataID` 使用实际 `servedPath` 而不是原始请求 URL，因此同一 URL 在不同操控模式下返回不同脚本时不会共用编译缓存。

## 4. 操控模式与主脚本路由

`PayloadServer.serve` 会拿到 `WebSession` 当前的 `controlMode`：

- `mouse`（鼠标为主）：`/assets/main/index.js` 读取 `game/assets/main/index.js`（原版桌面脚本）。
- `touch`（触摸为主）：将 `/assets/main/index.js` 路由到 `game/assets/main/index.touch.js`（本地维护的最小触摸改造版）。

`WebSession.setControlMode` 与 `servePayload` 同步更新；`ShellSettingsController.setControlMode` 先落盘偏好、修改模式，再触发整页刷新。实际负载目录不纳入 Git，换负载时要保留触摸变体，详见 [BUILD.md](BUILD.md) 与本地维护记录。

## 5. 注入脚本与启动

`services/web/StartupSupport.ets` 从 rawfile 根读取三个壳层脚本，拼成一条 document-start 注入内容：

```text
GPNEXT_SHIM → storageBridge.js → perfHooks.js → touchPatch.js → 待应用导入数据
```

- 顺序按依赖：storage 的 `setItem` 钩子先就位；perf 早于引擎创建 canvas；touch 最后安装触摸翻译；导入数据放在最末尾。
- 启动协调器确认注入脚本已拼好后才打开 `injectedScriptReady` 闸门、创建 `GameWebView`。
- `StartupSupport.findMissingPayloadFiles` 启动时自检 `game/index.html` 与 `game/src/settings.json`；缺失时页面顶部提示「负载缺失」。因为 `$rawfile` 对不存在文件可能不会抛出可区分错误，这项自检用于避免静默白屏。

## 6. 读写边界

- 游戏只读资源都在 `rawfile/game/`；壳层注入脚本、许可文件留在 rawfile 根，不随负载整体替换丢失。
- GP-Next 的模组、数据包、配置、日志由 `GpNextBridge` / `GpNextDispatcher` 路由到 `filesDir/gp-next/`，所有路径先经过 `GpNextPathGuard` 校验。
- 存档与设置使用 Preferences；网页侧白名单键由 `PreferenceStore` 自动镜像，全量导出/导入由 `StorageBackup` 处理，二者不等同于负载加载。
