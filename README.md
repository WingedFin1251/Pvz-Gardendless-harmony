# PvZ2 Gardendless for HarmonyOS

本项目基于 [pvzge.com](https://pvzge.com/) 原版 **PvZ2 Gardendless（植物大战僵尸 2 无花园重制版，
原版仓库 [Gzh0821/pvzge_web](https://github.com/Gzh0821/pvzge_web)）**，迁移适配 **HarmonyOS / OpenHarmony**：
ArkTS 原生壳层 + ArkWeb 承载 Cocos 构建产物，保留原版核心玩法与工具链。

- 非 EA / PopCap 官方产品，为爱好者社群开源移植项目
- 一次开发、多端部署：支持鸿蒙手机、平板与 2in1（PC）形态
- 原生壳层：沉浸式全屏（手机/平板）／普通最大化（`2in1` 鸿蒙电脑，保留任务栏）、横屏适配、画面比例约束、资源拦截与存档桥接
- 内置 **GP-Next 面板**与原生桥：数据包/模组导入、另存为、原生指标、GitHub 关卡

| | |
|:---|:---|
| 应用名 | **Gardendless** |
| 包名 | `com.Gardendless.game` |
| 版本 | `0.16.31`（versionCode `1000012`） |
| 设备类型 | `phone`、`tablet`、`2in1` |
| SDK | `compatibleSdkVersion` 6.0.0(20) ／ `targetSdkVersion` 6.0.2(22) |

> 应用名统一为 **Gardendless**；包名自 `com.gardendless.gpnext` 改为 `com.Gardendless.game`。
> 新旧包名是两个独立应用，**不能覆盖安装**，旧版的应用数据（存档、设置）不会自动继承，
> 可用 GP-Next 面板的存档导出/导入迁移。桌面图标与名称以安装包为准
> （较早的安装包显示为 `Gardendless GP-Next`）。

---

## 安装方法

您可以使用[小白调试助手 Auto-installer](https://github.com/likuai2010/auto-installer)进行安装。

> [!NOTE]
> 在 HarmonyOS NEXT 中，通过自签名方式侧载的 App 默认有效期为 **14 天**，进行
> [开发者实名认证](https://developer.huawei.com/consumer/cn/verified/enrollment)后，
> 可将有效期延长至 **180 天**。

前往 [Release](https://github.com/WingedFin1251/Pvz-Gardendless-harmony/releases) 页面下载 hap 包。

---

## ⚠️ 游戏负载不在本仓库中

游戏负载（Cocos 构建产物，**含它自带的 `index.html`**）整体放在 `entry/src/main/resources/rawfile/game/` 下，
**不纳入版本管理**；`rawfile/` 根目录只保留壳层自己提供的注入脚本：

| 位置 | 纳入 Git | 说明 |
|:---|:---|:---|
| `rawfile/touchPatch.js` | ✅ | 触摸事件 → 合成鼠标事件；GP 面板/模组浮层放行 |
| `rawfile/storageBridge.js` | ✅ | `localStorage` → Preferences 镜像；导入/导出 |
| `rawfile/perfHooks.js` | ✅ | 渲染档位与性能钩子（默认全关） |
| `rawfile/game/` | ❌ | **游戏负载整目录**（约 1.25 GB）：`index.html`、`assets/`、`cocos-js/`、`src/` 等 |

三个壳层脚本由 `Index.ets` 读入后按 **shim → storage → perf → touch** 顺序拼成**同一条**脚本，
在 document-start 注入页面。

**更新负载 = 替换 `rawfile/game/` 目录**，不需要改 `index.html`，也不需要重新注入脚本
（目录名由 `Index.ets` 的 `PAYLOAD_DIR` 常量定义）。

**获取方式**：从 [Release](https://github.com/WingedFin1251/Pvz-Gardendless-harmony/releases) 下载 HAP
（解压后取其中的 `rawfile/game/`），或从 [pvzge.com](https://pvzge.com/) 获取游戏资源，
整体放入 `entry/src/main/resources/rawfile/game/` 即可。缺少该目录时工程**可以编译通过，但运行会白屏**
——壳层会在启动时自检并在顶部提示「负载缺失」。

> 细节见 [docs/BUILD.md](docs/BUILD.md) 的「负载目录约定与更新流程」。

---

## 架构

```
ArkTS 壳层 (entry)
 ├─ EntryAbility        初始化窗口（按 deviceType 分流）、Web 引擎、文件访问
 ├─ Index 页面          Web 组件、请求拦截（负载/存档/游戏资源）、下载、文件选择
 ├─ services            GP-Next 桥、存档与导入导出、负载服务、更新检查
 └─ rawfile             注入脚本（touchPatch/storageBridge/perfHooks）+ game/（负载，不入库）
        │
        ▼
   ArkWeb 内核  ──►  Cocos 构建产物（原版 index.html + assets + cocos-js + src）
```

| 文件 | 内容 |
|:---|:---|
| `entry/src/main/ets/pages/Index.ets` | Web 组件与请求拦截；注入脚本拼接；画面比例约束；文件选择与下载 |
| `entry/src/main/ets/entryability/EntryAbility.ets` | 先 `loadContent` 再配置窗口；手机/平板沉浸式全屏、`2in1` 普通最大化并跳过方向设置 |
| `entry/src/main/ets/services/GpNextBridge.ets` | GP-Next 面板的原生桥：数据包/模组、本地存储、GitHub 关卡、原生指标 |
| `entry/src/main/ets/services/PreferenceStore.ets` | 存档持久化（Preferences）、待应用导入数据、键枚举 |

---

## GP-Next 面板

游戏内悬浮球打开，提供：模组与数据包管理（导入 ZIP/文件夹、启用/停用、本地 mod 目录）、
存档备份与导入导出、GitHub 关卡、原生指标（帧率/内存）、快捷退出等。

面板与模组自建的浮层（`position:fixed`、`data-gp-ui` 标记等）由触摸层整段放行，
不会被翻译成游戏点击——细节见 [docs/MODULES.md](docs/MODULES.md)。

---

## 目录结构

```
Pvz-Gardendless-harmony/
├── AppScope/                     # 应用级配置：包名、版本、图标
├── entry/
│   └── src/main/
│       ├── ets/
│       │   ├── entryability/
│       │   ├── pages/            # Index 页面
│       │   ├── services/         # 桥、存档、负载、更新
│       │   └── common/           # Shim、常量、工具
│       ├── module.json5
│       └── resources/
│           ├── base/             # 图标、颜色、字符串
│           └── rawfile/          # 三个注入脚本（纳入 Git）+ game/（负载，不纳入 Git）
├── docs/                         # 架构、构建、模块、发行说明
├── tool/                         # 契约测试
├── build-profile.json5           # SDK 版本与产物（签名由本机配置）
└── oh-package.json5
```

---

## 环境要求

- [DevEco Studio](https://developer.harmonyos.com/cn/develop/deveco-studio)（工程声明 `compatibleSdkVersion` 6.0.0(20)、`targetSdkVersion` 6.0.2(22)）
- 鸿蒙设备或模拟器（phone / tablet / 2in1）

## 快速开始

1. 克隆仓库并放入游戏负载（见上文）
2. 在 `File → Project Structure → Signing Configs` 配置本机签名——仓库中的
   `build-profile.json5` **不含 `signingConfigs`**（避免提交本机路径与签名材料），未配置时 `SignHap` 会失败
3. 用 DevEco Studio 打开工程，连接设备后点击「运行」

命令行构建（未配置签名时产物为 unsigned HAP）：

```bash
export DEVECO_SDK_HOME="<DevEco 安装目录>/sdk"
"<DevEco 安装目录>/tools/hvigor/bin/hvigorw" \
  --mode module -p product=default -p module=entry@default assembleHap --no-daemon
```

> `DEVECO_SDK_HOME` 必须指向 **sdk 根目录**；指向 `sdk/default/openharmony` 子目录会报
> `00303312 Cannot find the corresponding SDK version`。

### 契约测试

```bash
node tool/check_touch_patch.mjs        # 触摸层（18 条）
node tool/check_storage_bridge.mjs     # 存档镜像（3 条）
```

---

## 文档

| 文档 | 内容 |
|:---|:---|
| [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) | 架构概览、数据流、组件层级 |
| [docs/MODULES.md](docs/MODULES.md) | 各模块详细说明 |
| [docs/BUILD.md](docs/BUILD.md) | 构建配置、签名、部署、常见问题 |
| [docs/RESOURCE_LOADING.md](docs/RESOURCE_LOADING.md) | 负载与资源加载链路 |
| [docs/REPOS.md](docs/REPOS.md) | 仓库与文件组织 |
| [docs/releases/](docs/releases/) | 各版本发行说明 |

---

## 已知限制

- 游戏负载不随仓库分发，自行获取（见上文）
- 侧载安装有效期受签名策略限制（14 天 / 实名后 180 天）
- 带 `gp-extension.` 前缀的扩展包暂不支持（签名校验未实现，导入时会明确提示）
- 云端存档不支持（无云端后端）；本地存档通过 Preferences 持久化

---

## 贡献指南

欢迎提交 Issue、PR 参与共建：

1. Fork 本仓库
2. 创建功能分支（`feature/xxx` 或 `fix/xxx`）
3. 遵循 ArkTS 代码规范与鸿蒙工程规范
4. 提交 PR 并附清晰说明

---

## 许可证

- **本移植项目**：**GPL-3.0 license**，完整许可文本见 [`LICENSE`](LICENSE)。
  作为 GPL-3.0 的衍生作品对外分发时，须同时提供完整对应源码（本仓库包含全部壳层源码；
  游戏负载为第三方内容、不随仓库分发）。
- **原版 PvZ2 Gardendless**：遵循 [pvzge.com](https://pvzge.com/) 社群授权协议，
  原版仓库 [Gzh0821/pvzge_web](https://github.com/Gzh0821/pvzge_web)。
- **游戏素材**：版权归原作者所有，本项目仅用于学习与交流。

## 免责声明

本项目为非官方开源移植作品，仅供学习与技术交流使用，严禁用于商业用途。使用本项目需遵守当地法律法规
与原版社群协议，因使用产生的任何风险由使用者自行承担。

---

🌟 如果本项目对你有帮助，欢迎 Star、Fork、分享！
📧 联系与反馈：GitHub Issues 或项目讨论区
