# 仓库关系说明

本工程当前**只维护一个主开发仓库**：`Gardendless-gpnext`。
`Gardendless`（原仓库 / 基础版）与 `Gardendless-lite`（精简版）已**归档**，
只用于查看历史与对照，不再开发、不再跨仓同步、也不随新版本发布。

---

## 1. 仓库

### 主开发仓库（维护中）

| 仓库 | 定位 | 负载（`rawfile/`） | 壳层 | 包名 / 应用名 | 状态 |
|:---|:---|:---|:---|:---|:---|
| `Gardendless-gpnext` | **GP-Next 版**（当前唯一维护与发布的版本） | 含 GP-Next（wrapper + 50 个 Vite 分包） | 通用能力 + GP 按钮 | `com.Gardendless.game`（原 `com.gardendless.gpnext`）/ Gardendless GP-Next | **主开发仓库** |

### 归档仓库（只读参考）

| 仓库 | 定位 | 负载（`rawfile/`） | 壳层 | 包名 / 应用名 | 状态 |
|:---|:---|:---|:---|:---|:---|
| `Gardendless` | **原仓库 / 基础版** | 原版游戏，**无** GP-Next 前端 | 通用壳层改进（比例约束 3:2 ~ 19:10、2in1 适配、告警修复），**无** GP 按钮 | `com.Pvz2.gardendless` / Gardendless | **归档**：仅作问题对照基线，不移植修复 |
| `Gardendless-lite` | **精简版 = 仓库精简的 GP-Next 版** | 含 GP-Next（wrapper + 50 个 Vite 分包） | 通用能力 + GP 按钮 | `com.gardendless.lite` / Gardendless Lite | **归档**：2026-12-03 退役，远端分支与本地目录已清理 |

> **「精简」指仓库层面，不是功能层面。** 精简体现在：游戏负载（约 570 MB）不纳入版本管理、
> 丢弃原仓库的 30+ 提交与 13 个 tag、跟踪文件从 8492 降到 52、`.git` 从 1.6 GB 降到 0.7 MB。
> 归档时 lite 与 gpnext 的功能完全一致，区别只在应用身份。

---

## 2. 身份文件（归档时的历史对照）

归档时 lite 与 gpnext 逐文件比对后，**只有 6 个文件不同**，全部属于应用身份或签名：

| 文件 | 差异 |
|:---|:---|
| `AppScope/app.json5` | `bundleName` |
| `AppScope/resources/base/element/string.json` | `app_name`（桌面名称） |
| `entry/src/main/resources/base/element/string.json` | `EntryAbility_label`（桌面图标实际取此值） |
| `README.md` | 标题与事实表中的包名、应用名 |
| `docs/BUILD.md` | 包名引用 |
| `build-profile.json5` | 各自的签名 profile（按包名绑定） |

**除此之外的一切都应保持一致**：壳层源码（`entry/src/main/ets/**`）、其余文档、
`.gitignore`、以及 `rawfile/` 下的三个注入脚本（`touchPatch.js` / `storageBridge.js` / `perfHooks.js`）。
游戏负载 `rawfile/game/` 不纳入 Git，也不参与同步。

> 现在只有 `Gardendless-gpnext` 一个维护中的仓库，日常改动直接进本仓即可，不再需要与其他仓库对齐。

---

## 3. 跨仓同步（已停用）

`Gardendless-lite` 已退役、`Gardendless` 已归档，**不再做跨仓同步**。以下仅保留历史记录：

```bash
# 历史做法：以 lite 为源、按路径同步到 gpnext（刻意排除身份文件）
git -C <gpnext> remote add lite <lite 仓库路径>
git -C <gpnext> fetch lite

# 2026-12 起远端只保留 main 一条分支（lite 分支已移除）；不再需要跨仓同步
```

> ⚠️ 历史事故备忘：不要整体 `checkout` 仓库根目录或整个 `docs/`——那会覆盖 `README.md` 与
> `docs/BUILD.md` 中的身份信息，导致两个应用变成同一个包名（互相覆盖安装，且签名不匹配）。

---

## 4. 注意事项

1. **`index.html` 是 GP-Next 专用资产，必须重点保护。**
   原版游戏每次发版都会用**标准 Cocos 版**覆盖它，从而抹掉 wrapper 入口与内联 Tauri 垫片
   （`touchPatch.js` 的引用曾被同样抹掉，见 `RELEASE_v0.14.0.md`）。
   同步游戏资源后若 GP-Next 面板呼不出（按钮与键盘都不行），**第一件事就是对比这个文件**。
   GP-Next 原配版本的特征：`<script type="module" ... src="./assets/index-<hash>.js">`、
   内联的 `window.__TAURI_INTERNALS__` 垫片、**没有** `System.import('./index.js')`、**没有** `tmpPatch.js`。

2. **改包名必须重新签名。** 签名 profile 按包名绑定，需在 DevEco 的
   `Project Structure → Signing Configs` 重新生成，否则 `SignHap` 会因包名不匹配失败。

3. **远端配置。** 发布线只有 `Gardendless-gpnext`，其 remote 为 `origin`
   （`WingedFin1251/Pvz-Gardendless-harmony`）。归档仓库只保留历史，不再推送、不再新建仓库。

4. **基础版（`Gardendless`）归档前已合并壳层的通用改进**（提交 `97c84fd`）：画面比例约束 3:2 ~ 19:10、
   `onAreaChange` 实测容器尺寸、2in1 窗口分流、`loadContent` 竞态修复、`getRawFileContent` 替换废弃接口。
   与 GP-Next 有关的部分（GP 按钮、铺满开关、`preferences` 键 `webview_fullscreen`）**不进入基础版**。
   此外基础版删除了一处早期版本遗留的 30×30 透明 GP-Next 调试按钮（基础版 payload 中没有任何 `gpNext`
   挂载点，该按钮恒为死代码，且会吞掉画面左上角的游戏点击）；
   若后续游戏更新重新带回该钩子，同步负载时需自行取舍。

5. **基础版与 gpnext 的 `Index.ets` 不逐行一致。** 基础版没有 GP 按钮及其状态
   （`GP_BUTTON_*`、`gpButtonHidden`、`isFillScreen`、`scheduleGpHide` 等）。
   基础版仅作对照基线，不再回写修复；如需参考它的壳层改动，注意不是所有符号都适用于 gpnext。
