# Gardendless GP-Next

基于 [PvZ2 Gardendless](https://pvzge.com/)（植物大战僵尸 2 无花园重制版）的 **HarmonyOS / OpenHarmony 移植工程**，
与主仓库 [WingedFin1251/Pvz-Gardendless-harmony](https://github.com/WingedFin1251/Pvz-Gardendless-harmony)
同源（同一作者维护），共用同一套壳层代码。

| | |
|:---|:---|
| 应用名 | **Gardendless GP-Next** |
| 包名 | `com.gardendless.gpnext` |
| 版本 | `0.15.0`（versionCode `1000008`） |
| 设备类型 | `phone`、`tablet`、`2in1` |
| SDK | `compatibleSdkVersion` 6.0.0(20) ／ `targetSdkVersion` 6.0.2(22) |
| 本分支 | `gpnext` |

> **非 EA / PopCap 官方产品**，为爱好者社群的开源移植项目。
>
> 三个产物以**同一仓库的三个分支**发布，包名各不相同、**可共存安装**：
>
> | 分支 | 产物 | 包名 | 游戏负载 |
> |:---|:---|:---|:---|
> | `main` | Gardendless（基础版，无 GP-Next） | `com.Pvz2.gardendless` | 约 1.27 GB |
> | `lite` | Gardendless Lite | `com.gardendless.lite` | 约 576 MB |
> | `gpnext` | **Gardendless GP-Next（本分支）** | `com.gardendless.gpnext` | 约 1.39 GB |
>
> 三条分支共享全部壳层源码，逐文件比对只有 5 个文件属于应用身份或说明
> （`AppScope/app.json5`、`AppScope/resources/base/element/string.json`、
> `entry/src/main/resources/base/element/string.json`、`README.md`、`docs/BUILD.md`）。
> 划分与同步方式见 **[docs/REPOS.md](docs/REPOS.md)**。
>
> **选哪个？** 三条分支的壳层源码完全相同，**帧率没有差别**，区别只在游戏负载的体积与内存占用。
> 真机实测（MatePad 11.5"S / 8 GB RAM，冷启动后 **28 s 同时刻**取样，主进程 + 全部子进程）：
> `gpnext` 整组 PSS **1552.8 MB**（其中显存 530.5 MB），`lite` 为 **927.0 MB**（其中显存 156.0 MB）——
> **`lite` 省下约 626 MB**；而每 draw 提交成本两者相同（0.0894 ms vs 0.0895 ms），**`lite` 并不更快**。
> 8 GB 及以下内存的设备在后台驻留较多时有被系统 `LowMemoryKill` / `SwapFull` 回收的记录，
> **这类设备以及以长时挂机为目标的场景，建议直接使用 `lite`**；`gpnext` 面向需要 GP-Next 面板
> 与原生桥（数据包导入、另存为、原生指标）的场景。
> 完整数据、口径与复核方式见 **[docs/perf/SHELL_PERF_2026-09-19.md](docs/perf/SHELL_PERF_2026-09-19.md)**。

---

## 安装（面向使用者）

| 方式 | 说明 |
|:---|:---|
| 本仓库 Release | 从 [Release](https://github.com/WingedFin1251/Pvz-Gardendless-harmony/releases) 下载对应 HAP；三个产物同处一个 Release，附校验值与安装指引 |
| 小白调试助手 Auto-installer | 使用 [likuai2010/auto-installer](https://github.com/likuai2010/auto-installer) 侧载 HAP，无需 DevEco Studio |

> [!NOTE]
> 三个产物均为**未签名包**，安装前需自行签名。HarmonyOS NEXT 中通过自签名侧载的应用默认有效期为
> **14 天**，完成[开发者实名认证](https://developer.huawei.com/consumer/cn/verified/enrollment)
> 后可延长至 **180 天**。三者包名不同，可共存安装、无法互相覆盖。

---

## ⚠️ 重要：游戏资源不在仓库中

游戏负载（Cocos 构建产物，**含它自带的 `index.html`**）整体放在 `entry/src/main/resources/rawfile/game/` 下，
**不纳入版本管理**；`rawfile/` 根目录只保留壳层自己提供的文件：

| 位置 | 纳入 Git | 说明 |
|:---|:---|:---|
| `rawfile/touchPatch.js` | ✅ | 触摸翻译 + GP-Next/模组浮层放行（与 `storageBridge.js`、`perfHooks.js` 拼成同一条注入脚本）|
| `rawfile/game/` | ❌ | **游戏负载整目录**（本分支约 1.25 GB）：`index.html`、`assets/`、`cocos-js/`、`src/`、`application.js`、`index.js`、`style.css` |

**更新负载 = 替换 `rawfile/game/` 目录**，不需要改 `index.html`，也不需要重新注入 `touchPatch.js`
（目录名由 `Index.ets` 的 `PAYLOAD_DIR` 常量定义）。

**获取方式**：从本仓库 [Release](https://github.com/WingedFin1251/Pvz-Gardendless-harmony/releases)
下载对应 HAP（解压后取其中的 `rawfile/game/`），或从 [pvzge.com](https://pvzge.com/) 获取游戏资源，
整体放入 `entry/src/main/resources/rawfile/game/` 即可。缺少该目录时工程**可以编译通过，但运行会白屏**
—— 壳层会在启动时自检并在顶部提示「负载缺失」。

> 细节见 [docs/BUILD.md](docs/BUILD.md) 的「负载目录约定与更新流程」（含两个易踩的坑：
> 负载的 `index.html` 用根绝对路径引用模块，以及缺失文件被拦截器返回成 **200 + 空体** 而不是 404）。

---

## 架构

采用 **ArkTS 原生壳层 + ArkWeb 承载 Cocos 构建产物**：游戏本体运行在 Web 容器内（虚拟域 `https://cocos.local/`），
ArkTS 侧负责窗口、资源、存档与文件能力。

| 模块 | 职责 |
|:---|:---|
| `entryability/EntryAbility.ets` | 主 Ability。手机/平板走沉浸式全屏 + 隐藏系统栏；`2in1`（鸿蒙电脑）上改为**普通最大化**（`maximize(EXIT_IMMERSIVE)`，保留任务栏与标题栏）——**不要默认进沉浸式全屏**，否则会吞显示边缘；初始化 Web 多进程渲染、响应内存压力回收 |
| `entrybackupability/EntryBackupAbility.ets` | 备份扩展（配合 `backup_config.json`） |
| `pages/Index.ets` | 页面主体。Web 组件（`ASYNC_RENDER` 异步渲染）、`cocos.local` 请求拦截、外链转系统浏览器、下载委托与文件保存、`NativeStorage` 存档代理；GP-Next 相关：`javaScriptOnDocumentStart` 注入兼容层、`registerJavaScriptProxy` 注册原生桥、自绘 JS 对话框（`onAlert/onConfirm/onPrompt`）、`multiWindowAccess` + `onWindowNew` |
| `pages/FilePickerHelper.ets` | 文件选择与公共目录保存；数据包导入（`fileSuffixFilters` 限定 `.zip` / `.json` / `.json5`，最多 20 个） |
| `utils/GpNextShim.ets` | **GP-Next 兼容层**（注入到页面 document-start）：抢先定义 `window.__TAURI_INTERNALS__`，使 payload 自带的 localStorage 假文件系统在 `if (!window.__TAURI_INTERNALS__)` 处自动让位；负责 `read_file` / `read_text_file` 的字节还原（base64 → `Uint8Array`）、`write_text_file` 的三参 `headers.path` 语义、以及 `plugin:window\|*` 的页面真值（视口 / DPR / 焦点 / 可见性） |
| `utils/GpNextBridge.ets` | **GP-Next 原生桥**：把 `plugin:fs\|*`、`plugin:dialog\|save`、`plugin:opener\|*` 落到 `filesDir/gp-next/{packs,patches,__gpn_edits}`；含数据包 zip 导入（解压 → 校验 `pack.json` → 改名入库）、另存为、性能页原生快照；路径限定在应用私有目录，未兼容命令**刻意抛错**而非静默成功 |
| `utils/ResourceManager.ets` | rawfile 资源 LRU 缓存：80 MB / 300 项上限、10 秒超时、连续失败 3 次跳过、音频不入缓存 |
| `utils/PerformanceMonitor.ets` | 性能埋点：帧率采样，以及渲染 / 资源加载 / 缓存命中 / 错误 / 内存告警事件 |

关键实现要点：

- **资源链路**：`onInterceptRequest` 拦截 `https://cocos.local/*` 请求 → 命中 `ResourceManager` 缓存则直接返回 →
  未命中则读取 `$rawfile` 并回填缓存；网络请求与 `data:` / `blob:` 等协议放行。
- **存档持久化**：通过 `registerJavaScriptProxy` 向页面暴露 `NativeStorage.saveToNative` / `loadFromNative`，
  底层使用 `preferences`（`game_save`）落盘。
- **多设备适配**：`2in1` 上窗口走"最大化但不进沉浸式全屏"（`setWindowLayoutFullScreen(false)` + `maximize(EXIT_IMMERSIVE)`）；`setWindowSystemBarEnable`、`setPreferredOrientation`、`overviewModeAccess` 在 `2in1`
  上按官方文档属「不生效也不报错」，已在调用点用 `// @SuppressWarnings syscap` 抑制相应多设备告警。

---

## GP-Next 面板

面板前端来自官方客户端版内置的 **GP-Next v1.5.0-pre.1**（原本是跑在 Tauri 桌面容器里的 Web 应用，
所有文件 / 对话框 / 外链能力都经 `window.__TAURI_INTERNALS__.invoke()` 打到 Rust 后端）。
本分支把它整体搬到 ArkWeb：注入兼容层 + ArkTS 原生桥，使面板**全部功能**可用，而不只是修改器。

面板入口是壳层右下角的浮动 GP 按钮（也可用面板热键切换，默认 F9，需外接键盘）。左上角那个热键提示徽标（payload 的 `.gp-f1-hint`）已由壳层注入 CSS 隐藏，开关见 `GpNextShim.ets` 的 `GPNEXT_HIDE_HOTKEY_HINT`。数据根目录为
`<filesDir>/gp-next/`（`packs/` 数据包、`patches/` 单文件补丁、`__gpn_edits/` 手动编辑、`settings.json`）。

**已在真机验证**（平板 HUAWEI DMG-W00 / OpenHarmony 6.1.1；手机 HUAWEI BRA-AL00 / OpenHarmony 7.0 + ArkWeb 7.0）：

| 能力 | 状态 |
|:---|:---|
| 面板初始化（phase 1–4 全通）与 10 个页签 | ✅ |
| 数据包：系统选择器导入 `.zip` / 单文件 `.json` → 扫描 → 应用 | ✅ 含应用后回读游戏内存资产的数值核对（`aliases` 匹配、默认 merge） |
| 面板内"重新加载所有补丁"重扫 | ✅ |
| 设置项与游戏存档跨重启持久化 | ✅ |
| 写 / 读 / 列目录 / 递归删除 / 存在性判断（fs 全能力） | ✅ |
| 修改器、内置语言包、植物注册表、商店扩展、滚动接管 | ✅（GP-Next 自身 JS，壳层无需介入） |
| 更新检查、外链跳转 | ✅ |
| JS 模组（实验性 → jsModding） | ✅ 第三方 `scripts/main.js` 真机执行成功：`setup(ctx)` 被调用，模组页显示 `Active API v2` |
| 剪贴板 | ✅ `navigator.clipboard.writeText` 实测可用（指南页「复制 UUID」等按钮） |
| 性能页「原生指标」 | ✅ 原生桥提供 OS / 架构 / 应用版本 / PID；进程 CPU 与系统内存 HarmonyOS 未向三方应用开放 → 显示「预热中 / 不可用」 |

**尚未验证 / 已知缺口：**

| 项 | 说明 |
|:---|:---|
| 手动编辑（数据页逐项编辑） | ⚠️ 落盘链路（写 `__gpn_edits/`）已验，面板内逐项编辑未逐步点过 |
| 另存为导出 | ⚠️ 原生侧就绪（系统保存对话框 + 写完后复制到用户位置），未实测 |
| 数据包封面 `thumbnail.png` | ⚠️ 桥按字节读取（≤128×128 才会显示），未实测 |
| 云存档 | ⚠️ `isSecureContext` / `crypto.subtle` 实测可用、`window.open`（OAuth 弹窗）链路已具备，端到端未实测 |
| 每日挑战 | ⚠️ 走 `daily-level-api.pvzge.com`，未实测 |
| 桌面独占能力 | ➖ Discord RPC、macOS 菜单、窗口最大化 / 置顶 / 光标等 50+ 命令在移动端为安全默认值或静默桩 |

### 调试与「本地 mod 目录」

- **JS 模组不需要开控制台**：桌面版 GP-Next 把 JS Modding 锁成「只能在开发者控制台里打开」，
  本移植版由兼容层在页面 document-start 阶段直接写入
  `localStorage['gp-next-settings'].experimental.jsModding = true`，因此「实验性 → jsModding」恒为开，
  导入 `scripts/main.js` 模组即可生效（格式要求见下）。
- **打开 WebView 开发者工具**：移动端没有 F12。本工程默认开启 `setWebDebuggingAccess(true)`，调试时用
  ```bash
  hdc shell "cat /proc/net/unix | grep devtools"        # 取 socket 名，形如 @webview_devtools_remote_<pid>
  hdc fport tcp:9333 localabstract:webview_devtools_remote_<pid>
  ```
  然后在桌面 Chrome 打开 `chrome://inspect` 即可接管页面。
- **导入外部 Mod / 数据包**：HarmonyOS 对三方应用不开放用户可见的 Download 目录
  （`ohos.permission.READ_WRITE_DOWNLOAD_DIRECTORY` 官方标注「仅对 2in1 设备应用开放」），
  手机 / 平板上不存在「把文件丢进某个文件夹就自动加载」的位置。请用「补丁」页 →
  **打开目录** → 系统文件选择器导入 `.zip` / `.json` / `.json5`（可多选，单次最多 20 个）；
  数据根目录为应用私有 `<filesDir>/gp-next/`，面板「补丁」页底部会显示实际路径。
  ZIP 会被解压为文件夹形式入库，包内必须有 `pack.json`（可在根目录或唯一的一层子目录里）。

---

**写一个 JS 模组**（最小可用示例，已在本机验证）：

```
gp-next/packs/MyMod/
├── pack.json          # 必须声明 "apiVersion": 2
└── scripts/main.js    # 必须导出 setup(ctx)
```

```json
{
  "packFormatVersion": 1,
  "apiVersion": 2,
  "uuid": "<全局唯一 uuid>",
  "name": "我的模组",
  "version": "1.0.0",
  "author": "you",
  "js": { "entry": "scripts/main.js" }
}
```

```js
export function setup(ctx) {
  // ctx 提供 40+ 命名空间：ui / settings / events / data / game / board / entities /
  // plants / zombies / projectiles / levels / levelModules / worldMap / shop / upgrades / …
  console.info('mod loaded');
  return () => {};   // 可选：返回清理函数，重载或卸载时调用
}
```

> 两条硬性要求（不满足时「模组」页显示 `Failed`，日志会给出原因）：
> `pack.json` 的 `apiVersion` 必须为 `2`（否则 `JS mods must declare apiVersion 2`）；
> `main.js` 必须导出 `setup(ctx)` 或含 `setup` 的默认对象（否则 `JS mod must export setup(ctx)`）。
> 加载器实现为 `URL.createObjectURL(Blob)` + 动态 `import(blob:)`，在 ArkWeb 7.0（Chromium 144）实测可用。

---

> **改代码前必读的一个坑**：ArkWeb 的 `registerJavaScriptProxy` 返回的是**原生 JSPromise**，
> 它的 `.then()` **不是标准 Promise 链**——回调返回值会被丢弃并恒定解析成 `null`。
> 必须先 `Promise.resolve(...)` 归一后挂 `.then()`；否则 `read_dir` 会变成 `null`，
> GP-Next 的 `discoverPacks` 立刻抛 `TypeError: n is not iterable`，初始化卡在 phase-3
> （补丁 / 数据 / 模组页全部不可用）。

---

## 目录结构

```
Gardendless-gpnext/
├── AppScope/                       # 应用级配置与图标
│   ├── app.json5                   # 包名、版本、应用名
│   └── resources/base/             # 分层图标、字符串资源
├── entry/                          # 主模块（entry HAP）
│   ├── src/main/
│   │   ├── ets/
│   │   │   ├── entryability/       # EntryAbility：全屏 / 横屏 / Web 引擎
│   │   │   ├── entrybackupability/ # EntryBackupAbility：备份扩展
│   │   │   ├── pages/              # Index 页面、文件选择助手
│   │   │   └── utils/              # 资源缓存、性能监控、GP-Next 兼容层与原生桥
│   │   ├── module.json5            # 设备类型、Ability、页面配置（含 INTERNET 权限）
│   │   └── resources/
│   │       ├── base/               # 图标、颜色、字符串、profile
│   │       ├── dark/               # 深色模式资源
│   │       └── rawfile/            # 三个注入脚本（壳层，纳入 Git）+ game/（负载，不纳入 Git）
│   ├── src/ohosTest/               # 仪器化测试
│   ├── src/test/                   # 本地单元测试
│   └── build-profile.json5         # 模块构建配置（含发布混淆开关）
├── docs/                           # 项目文档
├── hvigor/                         # hvigor 构建配置
├── build-profile.json5             # 工程配置：签名、SDK 版本、产物
├── code-linter.json5               # 代码检查规则
├── hvigorfile.ts                   # 构建脚本入口
└── oh-package.json5                # 依赖声明
```

---

## 环境要求

| 项 | 要求 |
|:---|:---|
| DevEco Studio | 需安装 HarmonyOS SDK。工程 `compatibleSdkVersion` 为 `6.0.0(20)`、`targetSdkVersion` 为 `6.0.2(22)`；实测 API 26 SDK 亦可正常构建 |
| 运行时 | `runtimeOS: HarmonyOS`，Stage 模型 |
| 依赖 | 无第三方运行时依赖；测试依赖 `@ohos/hypium`、`@ohos/hamock`（devDependencies） |

---

## 快速开始

1. 克隆本分支：`git clone -b gpnext https://github.com/WingedFin1251/Pvz-Gardendless-harmony.git`
2. **放入游戏资源**（见上文「游戏资源不在仓库中」）
3. 使用 DevEco Studio 打开工程
4. 在 `File → Project Structure → Signing Configs` **重新生成签名**——包名为 `com.gardendless.gpnext`，
   需与 AppGallery Connect 中的应用条目一致，直接沿用其它分支的签名会因包名不匹配而失败
5. 连接设备或启动模拟器，点击运行

### 命令行构建

```bash
export DEVECO_SDK_HOME="<DevEco 安装目录>/sdk"

"<DevEco 安装目录>/tools/hvigor/bin/hvigorw" \
  --mode module -p product=default -p module=entry@default assembleHap --no-daemon
```

未配置签名时产物为 `dist/pvzge-gpnext-<版本>.hap`（unsigned）；配置后会额外输出 `…-signed.hap`。

> `DEVECO_SDK_HOME` 必须指向 **sdk 根目录**；若指向 `sdk/default/openharmony` 子目录，
> 会报错 `00303312 Cannot find the corresponding SDK version`。

---

## 文档

| 文档 | 内容 |
|:---|:---|
| [docs/REPOS.md](docs/REPOS.md) | 产物关系：定位、共享 / 身份文件划分、同步方式 |
| [docs/BUILD.md](docs/BUILD.md) | 构建配置、签名、部署、游戏资源说明、常见问题 |
| [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) | 架构说明 |
| [docs/MODULES.md](docs/MODULES.md) | 模块划分与职责 |
| [docs/ASPECT_RATIO.md](docs/ASPECT_RATIO.md) | 画面比例方案记录 |
| [docs/perf/WEBVIEW_PERF.md](docs/perf/WEBVIEW_PERF.md) | **ArkWeb 性能**：内核版本对应、负载实测、壳层问题清单与优化优先级 |
| [docs/releases/v0.15.0.md](docs/releases/v0.15.0.md) | v0.15.0 更新说明 |
| [docs/releases/v0.14.0.md](docs/releases/v0.14.0.md) | v0.14.0 更新说明 |
| [docs/archive/PERFORMANCE_OPTIMIZATION.md](docs/archive/PERFORMANCE_OPTIMIZATION.md) | 性能优化方案 |
| [docs/archive/PERFORMANCE_OPTIMIZATION_SUMMARY.md](docs/archive/PERFORMANCE_OPTIMIZATION_SUMMARY.md) | 性能优化总结 |

---

## 已知限制

- **游戏资源需自行放置**：克隆后直接构建运行会白屏。
- **`2in1` 形态的能力差异**：系统栏隐藏与窗口方向锁定在该形态下不适用（已改用最大化 + 全屏）；
  `overviewModeAccess` 无效果。
- **GP-Next 面板为桌面版 UI**：触屏可用，但布局按桌面窗口设计；无物理键盘时热键不可用，
  请用壳层浮动按钮打开面板。
- **移动端拿不到的系统指标**：进程 CPU 与系统内存没有面向三方应用的公开接口，
  性能页这两项恒为「预热中 / 不可用」；进程内存尝试读 `/proc/self/statm`，沙箱通常禁止。

---

## 许可与致谢

- **原作**：[PvZ2 Gardendless](https://pvzge.com/)（植物大战僵尸 2 无花园重制版），
  原版 Gardendless 仓库 [Gzh0821/pvzge_web](https://github.com/Gzh0821/pvzge_web)，
  遵循 pvzge.com 社群授权协议。**非 EA / PopCap 官方产品**。
- **GP-Next**：面板前端由 GP-Next 项目提供（v1.4.6），版权归其作者所有；本分支只做运行环境适配，未修改其前端逻辑。
- **主仓库**：本分支与 [WingedFin1251/Pvz-Gardendless-harmony](https://github.com/WingedFin1251/Pvz-Gardendless-harmony)
  同源（同一作者维护）。
- **许可证**：本仓库以 **GPL-3.0** 授权，完整许可文本见 [`LICENSE`](LICENSE)。
  作为 GPL-3.0 的衍生作品对外分发时，须同时提供完整对应源码；本仓库已包含全部壳层源码，
  游戏负载为第三方内容、不随仓库分发（见上文说明）。
- **游戏素材**：版权归原作者所有，仅用于学习与技术交流。
- **贡献**：欢迎 Issue / PR。Fork 后新建分支（`feature/xxx`、`fix/xxx`），
  遵循 ArkTS 与鸿蒙工程规范，提交 PR 时附清晰说明。
- **免责声明**：本项目为非官方开源移植作品，仅供学习与技术交流，**严禁用于商业用途**；
  使用需遵守当地法律法规与原版社群协议，因使用产生的风险由使用者自行承担。
