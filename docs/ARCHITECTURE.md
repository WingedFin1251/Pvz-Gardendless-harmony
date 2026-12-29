# 架构概览

> 状态：2026-12-19 按当前拆分后的壳层结构更新。模块文件职责见 [MODULES.md](MODULES.md)，资源与注入链路见 [RESOURCE_LOADING.md](RESOURCE_LOADING.md)。

## 整体分层

```text
EntryAbility（应用入口、ArkWeb 初始化、窗口/设备适配）
  └─ pages/Index（ArkUI 页面组合根：@State、渲染、事件回调接线）
       ├─ components/
       │    ├─ GameWebView（薄 ArkUI Web 适配层，不持有全局 controller）
       │    ├─ GameLoadingView / StatusToast / JsDialogOverlay / GpFloatingButton
       │    └─ settings/（SettingsPanel 容器 + 八个分区 + SettingsStyle）
       ├─ common/（AspectRatio、ControlMode、GpNextShim）
       └─ services/
            ├─ web/（WebSession、PayloadServer、StartupCoordinator、StartupSupport、JsDialogController）
            ├─ settings/（ShellSettingsController、PanelActions、RefreshVotePresentation、AboutInfoService）
            ├─ storage/（PreferenceStore、ShellPrefs、StorageBackup、BackupActions）
            ├─ files/（FilePickerHost/Helper、DownloadSaver、应用目录与存储管理）
            ├─ gpnext/（GpNextBridge 门面 + Dispatcher/Fs/PackStore/Import/Export/Diagnostics/Types/PathGuard）
            └─ performance/（RefreshVote、NativePerf）
```

`pages/Index.ets` 是组合根，不承担桥、下载或设置的领域实现；`GameWebView` 只负责 ArkUI 挂载和事件转发；设置分区组件只画界面并通过回调交回动作。

## 启动与所有权

1. `EntryAbility` 初始化 ArkWeb 引擎，加载 `pages/Index`，并按设备类型处理窗口和方向（2in1 使用普通最大化，手机/平板使用沉浸式全屏）。
2. `Index` 持有 `StartupCoordinator`，它在构造阶段同步准备 `WebSession`、`JsDialogController`、`ShellSettingsController`、`GpNextBridge`，并初始化文件选择器宿主。
3. `Index.aboutToAppear` 调用 `coordinator.start()`：
   - 读取待应用的存档导入暂存；
   - 恢复壳层偏好与**操控模式**，并把模式同步给 `WebSession`（必须早于页面加载）；
   - 拼接注入脚本；
   - 打开 `injectedScriptReady` 闸门；此前不创建 Web 组件；
   - 自检负载关键文件、显示首次启动提示。
4. 闸门打开后渲染 `GameWebView`，由 `WebSession` 提供唯一的 `WebviewController`；`onControllerAttached` 中注册 `NativeStorage` 与 `__gpNextNative` 代理，随后加载游戏页面。

因此启动时序约束为：**桥与代理的同步创建早于首次 await；偏好/操控模式恢复早于 Web 创建；代理注册早于页面脚本执行**。

## 数据与能力流

```text
游戏资源请求
  GameWebView.onInterceptRequest
    → WebSession.servePayload
    → PayloadServer（路径校验、前缀规则、MIME、CodeCache、操控模式路由）
    → rawfile Resource 直传 ArkWeb

页面存储
  localStorage 白名单键
    → storageBridge / NativeStorage 代理
    → PreferenceStore → Preferences（game_save）
  全量备份
    → StorageBackup + BackupActions（导出文件 / 暂存导入后整页重载）

GP-Next 桥
  页面 __gpNextNative.invoke(JSON)
    → GpNextBridge.invoke
    → GpNextDispatcher → services/gpnext/*
    → 路径守卫约束下的 filesDir/gp-next/

文件下载
  ArkWeb 下载事件 → DownloadSaver
    → FilePickerHost 选择目标位置 → 临时文件 → 用户选定目录

壳层设置
  长按 GP 按钮 → Index 打开 SettingsPanel
    → 用户动作回调 → ShellSettingsController
    → ShellPrefs 持久化 / PanelActions 调页面 JS / WebSession.refresh()
```

## 核心设计决策

- **虚拟域名 + 本地负载**：游戏代码访问 `https://cocos.local/...`，由 `WebSession` 把请求交给 `PayloadServer` 映射到 rawfile；`rawfile/game/` 是可整体替换的本地游戏负载，壳层注入脚本留在 rawfile 根。
- **不在堆内缓存整份负载**：`$rawfile` 的 `Resource` 直接交给内核；旧 LRU 缓存带来内存负担却没有命中收益，已移除。
- **双操控模式**：`touch` 使用本地 `index.touch.js` 变体（支持卡槽拖到格子松手自动种植、游戏内设置单指滚动等），`mouse` 使用原版 `index.js`；切换模式会保存偏好并整页刷新当前负载。
- **控制器归属单一**：`WebSession` 持有 ArkWeb controller 和页面能力；`GameWebView`、业务组件和设置展示组件都不持有 controller 或 `@State` 业务逻辑。
- **设置逻辑与展示分离**：`ShellSettingsController` 负责状态、定时器、刷新率投票与控制模式切换；`SettingsPanel` 与各分区只接收 Props、转发回调。
- **GP-Next 路径安全**：所有外部桥命令先经 `GpNextDispatcher` 分发，文件访问统一经过 `GpNextPathGuard` 的数据根校验；GP-Next 数据不写入游戏只读负载目录。
- **持久化分工**：`PreferenceStore` 负责页面白名单键的自动镜像与退出前刷出；`ShellPrefs` 只负责壳层偏好（画面模式、期望刷新率、操控方式、提示标记）；`StorageBackup` 负责全量导出/导入。
- **页面安全与原生弹框**：ArkWeb 无默认 alert/confirm/prompt 弹框，由 `JsDialogController` 与 `JsDialogOverlay` 全量接管，避免未回调 `JsResult` 阻塞渲染进程。
