# 模块说明

本文按当前源码目录说明模块职责与边界。架构原则见 [ARCHITECTURE.md](ARCHITECTURE.md)，构建与负载更新见 [BUILD.md](BUILD.md)。

主源码位于 `entry/src/main/ets/`，按职责分为页面组合根、展示组件、共享计算与服务域目录；`services/` 下不再平铺文件。

## 1. 应用入口与页面

| 文件 | 职责 |
|---|---|
| `entryability/EntryAbility.ets` | 应用入口 Ability：初始化 ArkWeb 引擎（多进程、整页绘制、Web 存储上限）、加载 `pages/Index`、按设备类型处理窗口/全屏/方向与内存回调。 |
| `entrybackupability/EntryBackupAbility.ets` | 备份恢复扩展 Ability，提供 `onBackup` / `onRestore` 生命周期钩子（当前为占位实现）。 |
| `pages/Index.ets` | 页面组合根：持有展示所需 `@State`，连接 `StartupCoordinator`、`ShellSettingsController`、`WebSession`、文件与设置控制器；组织 Web 容器、加载态、状态提示、JS 弹框、GP 按钮与设置面板。不直接承载桥或下载实现。 |

## 2. 展示组件

### 顶层组件 `components/`

| 文件 | 职责 |
|---|---|
| `GameWebView.ets` | 薄 ArkUI Web 适配层：挂载 `Web`、按比例布局、转发页面/拦截/弹框事件；控制器由 `WebSession` 持有。 |
| `GameLoadingView.ets` | 启动加载态。 |
| `StatusToast.ets` | 顶部状态文案、下载/导入提示与加载进度展示。 |
| `JsDialogOverlay.ets` | 壳层自绘的 `alert` / `confirm` / `prompt` 弹框界面，避免 ArkWeb 无默认弹框导致阻塞。 |
| `GpFloatingButton.ets` | GP-Next 悬浮入口按钮的外观、触摸区域与无操作贴边隐藏。 |

### 设置面板 `components/settings/`

`SettingsPanel.ets` 负责弹窗外壳、左侧导航、八个分区的切换、滚动与底部主操作；它只接收显示值与回调，不持有业务状态、不读写偏好。各分区为纯展示组件：

| 文件 | 职责 |
|---|---|
| `SettingsScreenSection.ets` | 画面模式：不处理 / 留边 / 强制拉伸。 |
| `SettingsControlSection.ets` | 操控方式：触摸为主 / 鼠标为主，切换即保存并重启当前游戏负载。 |
| `SettingsRefreshSection.ets` | 期望刷新率档位、系统支持情况与当前状态。 |
| `SettingsEngineSection.ets` | GP-Next 引擎帧率读数、重新读取、不限帧率、实验调度提示与关闭操作入口。 |
| `SettingsBackupSection.ets` | 全量存档导出 / 导入入口与 busy/结果提示。 |
| `SettingsDirectorySection.ets` | 只读浏览 gp-next 数据目录：进入目录、上一级、刷新。 |
| `SettingsStorageSection.ets` | 存储占用分类、可清理缓存说明、清理确认与结果提示。 |
| `SettingsAboutSection.ets` | 应用版本、包名、数据目录、游戏项目署名与许可文本展示。 |
| `SettingsStyle.ets` | 设置面板的尺寸、字号、间距与动画常量；颜色统一使用资源 `panel_*`。 |

## 3. 共享模块 `common/`

| 文件 | 职责 |
|---|---|
| `AspectRatio.ets` | 纯计算：`parseVp`、3:2–19:10 画面比例约束与居中布局计算。 |
| `ControlMode.ets` | 操控模式常量（`touch` / `mouse`）、归一化与中文标签。 |
| `GpNextShim.ets` | 导出 document-start 注入的页面兼容层脚本字符串（Tauri/Electron API 垫片）。 |

## 4. 服务域 `services/`

### 4.1 `services/files/` — 文件、下载与应用数据

| 文件 | 职责 |
|---|---|
| `FilePickerHelper.ets` | 系统文件选择器封装：保存路径、按后缀选文件、选目录、选数据包、选备份文件；把用户取消与权限/访问失败区分开。 |
| `FilePickerHost.ets` | 宿主文件选择适配：初始化选择器，统一取消/失败提示，向桥、下载、备份与设置控制器提供选择接口。 |
| `DownloadSaver.ets` | ArkWeb 下载委托实现：选择保存位置、临时文件写入/进度、完成复制与失败清理。 |
| `AppDirectoryService.ets` | 在 gp-next 数据根下生成只读目录列表与条目元数据。 |
| `AppDirectoryController.ets` | 目录浏览的路径/加载/错误视图状态与进入、上一级、刷新动作。 |
| `AppStorageService.ets` | 统计 gp-next 各分类占用，定义可清理缓存范围并生成结果报告。 |
| `AppStorageController.ets` | 存储页状态：扫描、待清理类型、二次确认、清理动作与消息。 |

### 4.2 `services/gpnext/` — GP-Next 原生桥与数据能力

| 文件 | 职责 |
|---|---|
| `GpNextBridge.ets` | 对外门面：`invoke` 命令入口、`importPackages`、`summarizeDataDir`、`getRootPath`；在构造时装配各领域服务。 |
| `GpNextDispatcher.ets` | 解析 JSON 请求并按命令分发到文件、包、导出、诊断等能力。 |
| `GpNextTypes.ets` | GP-Next 请求/响应、文件项、快照、回调与设置文件等类型定义。 |
| `GpNextPathGuard.ets` | 数据根与允许路径边界校验，拒绝越界/非法路径。 |
| `GpNextFsService.ets` | 受路径守卫约束的文件与目录读写、复制、删除等底层操作。 |
| `GpNextPackStore.ets` | 已安装数据包/补丁内容的存储、索引与本地来源记录。 |
| `GpNextPackageImporter.ets` | 导入用户的 ZIP 数据包、文件夹或单文件补丁，安装到 gp-next 目录。 |
| `GpNextExportService.ets` | 导出快照/数据文件、完成用户另存为路径与导出日志。 |
| `GpNextDiagnostics.ets` | GP-Next 桥日志、失败/未命中记录与数据目录摘要。 |

### 4.3 `services/performance/` — 刷新率与原生性能

| 文件 | 职责 |
|---|---|
| `RefreshVote.ets` | 读取当前屏幕刷新率/支持档位，并向系统声明期望绘制刷新率（可变帧率投票）。 |
| `NativePerf.ets` | 原生性能指标采集与采样结果模型。 |

### 4.4 `services/settings/` — 壳层设置与页面动作

| 文件 | 职责 |
|---|---|
| `ShellSettingsController.ets` | 壳层设置状态与动作编排：面板开关、画面模式、期望刷新率投票、引擎帧率读数刷新、实验调度告警/关闭、控制模式保存与切换；同时管理轮询定时器与期望刷新率投票生命周期。 |
| `PanelActions.ets` | 通过页面 JS 读取/操作 GP-Next 设置：帧率读数、关闭实验调度、强制不限帧率等。 |
| `RefreshVotePresentation.ets` | 刷新率相关纯函数：标签格式化、系统支持档位文本、投票状态描述。 |
| `AboutInfoService.ets` | 收集关于页显示所需的版本、包名、数据根目录与许可说明。 |

### 4.5 `services/storage/` — 偏好、存档与备份

| 文件 | 职责 |
|---|---|
| `PreferenceStore.ets` | 网页侧存档键的自动镜像与落盘：挂接 Preferences，按白名单/前缀策略延迟 flush，页面隐藏前强制刷出。 |
| `ShellPrefs.ets` | 壳层自己的偏好键与默认值：画面模式（不处理 / 留边 / 强制拉伸）、期望刷新率、操控方式、首次提示标记；并定义首次启动操控模式默认规则。 |
| `StorageBackup.ets` | A6 全量 localStorage 导出/导入的文件格式、校验、分片导入暂存与自动备份。 |
| `BackupActions.ets` | 导出/导入的交互编排：busy 状态、提示文案、结果通知与异常处理。 |

### 4.6 `services/web/` — Web 会话与启动编排

| 文件 | 职责 |
|---|---|
| `WebSession.ets` | 持有 ArkWeb `WebviewController` 与对页能力：JS 执行、整页刷新、NativeStorage / GP-Next 代理注册、下载委托、Cookie 保存、资源拦截和导航策略；同时保存当前操控模式并传给负载路由。 |
| `PayloadServer.ets` | 本地负载服务：`https://cocos.local/...` 到 rawfile 的路径映射、路径校验、MIME、CodeCache `ResponseDataID`；触摸模式把 `/assets/main/index.js` 路由到本地的 `assets/main/index.touch.js` 变体。不使用堆内文件缓存。 |
| `StartupCoordinator.ets` | 启动编排：同步准备 WebSession / JS 弹框控制器 / 设置控制器，并初始化文件选择器宿主与 GP 桥；异步读取暂存导入、恢复偏好（含操控模式）并同步给路由、拼接注入脚本、打开 Web 创建闸门、负载自检与首次提示。 |
| `StartupSupport.ets` | 拼接 document-start 注入脚本（shim → storage → perf → touch → 待应用导入数据），以及检查负载关键文件是否存在。 |
| `JsDialogController.ets` | alert / confirm / prompt 的页面侧状态、用户回复与超时处理。 |

## 5. 注入脚本与游戏负载

`entry/src/main/resources/rawfile/` 根目录保留壳层自己的注入脚本与许可文件：

| 文件 / 目录 | 职责 |
|---|---|
| `touchPatch.js` | 触摸手势转鼠标事件：定位移动、帧感知按钮节流、拖动采样、双指点击右键、双指滚动与面板手势放行。 |
| `storageBridge.js` | 页面侧 localStorage 镜像与全量导出/导入桥接。 |
| `perfHooks.js` | 页面性能/渲染相关注入钩子。 |
| `licenses/` | 随包分发的 GPL-3.0 与 Lucide 图标许可文本。 |
| `game/` | Cocos 构建产物的游戏负载整目录，不纳入 Git；更新时整体替换，壳层文件不要混入。 |

`touchPatch.js` 等壳层注入文件位于 rawfile 根，不随 `game/` 负载替换而丢失。

## 6. 测试与工具

- `entry/src/ohosTest/ets/test/`：设备侧测试，覆盖核心纯函数、GP-Next 服务、Web 策略与设置相关逻辑；入口由 `List.test.ets` 汇总。
- `entry/src/test/`：保留的本地测试模板。
- `tool/check_touch_patch.mjs`：`touchPatch.js` 契约检查。
- `tool/check_storage_bridge.mjs`：`storageBridge.js` 契约检查。

## 7. 主要依赖关系

```text
EntryAbility
  └─ pages/Index（页面组合根）
       ├─ components/                     # Web 容器、加载态、弹框、提示、GP 按钮
       │   └─ settings/                   # 设置面板与各分区（纯展示）
       ├─ common/                         # AspectRatio / ControlMode / GpNextShim
       ├─ services/web/StartupCoordinator
       │   ├─ WebSession ── PayloadServer ── rawfile/game/（含触摸模式脚本变体）
       │   ├─ JsDialogController
       │   └─ StartupSupport
       ├─ services/settings/ShellSettingsController
       │   ├─ ShellPrefs
       │   ├─ PanelActions
       │   └─ RefreshVote
       ├─ services/gpnext/GpNextBridge
       │   └─ Dispatcher / PathGuard / Fs / PackStore / Importer / Export / Diagnostics
       ├─ services/files/                 # FilePickerHost、目录与存储视图控制器
       └─ services/storage/               # PreferenceStore、StorageBackup、BackupActions
```

> 启动关键时序：`StartupCoordinator` 在构造阶段同步准备 WebSession、弹框控制器、设置控制器与 GP 桥，并初始化文件选择器宿主；`start()` 先恢复偏好与操控模式，再拼接注入脚本并打开 `injectedScriptReady` 闸门，最后才允许创建 Web 组件。
