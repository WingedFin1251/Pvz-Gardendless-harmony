/**
 * GP-Next 原生桥共享类型（纯类型、无 IO）。
 * 由 GpNextBridge.ets 顶部接口定义迁入；后续 PathGuard / Dispatcher / fs / pack / export 服务共用。
 */

export interface GpNextHeaders {
  path: string;
  options?: string;
}

export interface GpNextOptions {
  baseDir?: number;
  /** 仅 plugin:fs|rename 使用：源 / 目标各自的 baseDir */
  oldPathBaseDir?: number;
  newPathBaseDir?: number;
  recursive?: boolean;
  /** 仅 plugin:dialog|open 使用：多选 / 选目录（对应 Tauri open 的选项） */
  multiple?: boolean;
  directory?: boolean;
  encoding?: string;
  headers?: GpNextHeaders;
  defaultPath?: string;
  filters?: Object[];
}

export interface GpNextArgs {
  path?: string;
  /** plugin:path|join 用：任意段，前面段会被后面的绝对路径段替换（Tauri 语义） */
  paths?: string[];
  /** 0.16.27 包存储（gp_next_*）：内容寻址的包 digest */
  digest?: string;
  /** gp_next_install_pack 用：包内文件列表 */
  files?: GpNextPackFile[];
  /** gp_next_capture_local_pack 用：本地包源路径（如 gp-next/packs/xxx） */
  source?: string;
  /** 大模组原生暂存读块/安装（壳层扩展） */
  snapshotId?: string;
  offset?: number;
  length?: number;
  /** gp_next_shell_log 用：垫片侧的一行诊断文本 */
  message?: string;
  /** 0.16.31 gp_next_remove_local_sources 用：要删除的本地包源（`{path, fingerprint}` 或纯字符串） */
  sources?: Object[];
  oldPath?: string;
  newPath?: string;
  url?: string;
  directory?: number;
  options?: GpNextOptions;
  __gpNextBytes?: string;
  event?: string;
  eventId?: number;
  payload?: Object;
  handler?: number;
  target?: Object;
  protocol?: string;
}

/**
 * Tauri plugin-fs 的 `FileInfo`（`plugin:fs|lstat` / `plugin:fs|stat` 的返回值）。
 * 0.15.0 的数据包加载器靠它逐级校验路径祖先：`isSymlink` 为真就拒绝、`!isDirectory` 也拒绝，
 * 最后按 `isFile` 分流。旧负载里这条命令由页面内联的 polyfill 用 localStorage 桩糊过去，
 * 0.15.0 去掉 polyfill 后必须由原生桥提供 —— 实测缺失时报
 * 「[Files] 未兼容的 GP-Next 命令：plugin:fs|lstat」，模组页显示 1 项错误。
 */
export interface GpNextFileInfo {
  isFile: boolean;
  isDirectory: boolean;
  isSymlink: boolean;
  size: number;
  mtime: number;
  atime: number;
  birthtime: number;
  readonly: boolean;
}

export interface GpNextRequest {
  command: string;
  args?: GpNextArgs;
  options?: GpNextOptions;
}

export interface GpNextBytesValue {
  __gpNextBytes: string;
}

export interface GpNextDirEntry {
  name: string;
  isDirectory: boolean;
  isFile: boolean;
  isSymlink: boolean;
}

/**
 * `gp_next_local_package_inventory` 的返回元素（0.16.27 新增）。
 * payload 只把它当作 Map 用：path → fingerprint，指纹只比相等，格式随意。
 */
export interface GpNextLocalPackEntry {
  path: string;
  fingerprint: string;
}

/** 0.16.27 包存储里"一个包内文件"的传输形态（path + base64 内容） */
export interface GpNextPackFile {
  path: string;
  base64: string;
}

/** gp_next_read_package_index 的返回：{ digest, files:[{path,length}] } */
export interface GpNextPackIndexFile {
  path: string;
  length: number;
}

/** gp_next_remove_local_sources 的元素：负载传的是 {path, fingerprint} */
export interface GpNextSourceRef {
  path: string;
  fingerprint?: string;
}
/** gp_next_read_package_index 的外层包装：负载按 `{index, eager}` 解构 */
export interface GpNextPackIndexEnvelope {
  index: GpNextPackIndex;
  eager: GpNextPackFile[];
}
export interface GpNextPackIndex {
  digest: string;
  files: GpNextPackIndexFile[];
}

/** gp_next_capture_local_pack 的返回：目录包给 files，zip 包给 zip 的 base64 */
export interface GpNextCaptureResult {
  zip: string | null;
  files: GpNextPackFile[];
}

/**
 * 性能页"原生指标"块的数据结构，字段名必须和 payload 的 tab-performance 对齐：
 * 面板按 `native.status === 'available'` 决定是否渲染这些行，并按 `process.cpuStatus`
 * / `system.cpuStatus` 逐行判断（不设的话会被当成 available 去渲染 undefined）。
 */
export interface GpNextSnapshotOs {
  name: string;
  longVersion: string;
  arch: string;
}

export interface GpNextSnapshotApp {
  version: string;
}

export interface GpNextSnapshotProcess {
  pid: number;
  cpuStatus: string;
  cpuUsage: number | null;
  memoryBytes: number | null;
}

export interface GpNextSnapshotSystem {
  cpuStatus: string;
  cpuUsage: number | null;
  usedMemoryBytes: number | null;
  totalMemoryBytes: number | null;
}

export interface GpNextNativeSnapshot {
  source: string;
  status: string;
  collectedAtMs: number;
  os: GpNextSnapshotOs;
  app: GpNextSnapshotApp;
  process: GpNextSnapshotProcess;
  system: GpNextSnapshotSystem;
}

/**
 * 宿主能力（都涉及 UI / 系统对话框）以函数参数传入，而不是用对象字面量实现接口——
 * ArkTS 的 arkts-no-untyped-obj-literals 不允许在调用处用字面量实现带方法的接口。
 */
export type GpNextOpenExternal = (url: string) => void;
export type GpNextPickSaveTarget = (fileName: string) => Promise<string | null>;
export type GpNextImportPackages = () => Promise<void>;
/**
 * 选文件（新版模组导入）：extensions 是**不带点**的后缀数组，multiple 为多选。
 * 返回用户选中的 uri 列表；用户取消时返回空数组（与"选择失败"合并处理，因为桥里两者结果都是"没有文件"）。
 */
export type GpNextPickOpenTargets = (extensions: string[], multiple: boolean, directory: boolean) => Promise<string[]>;

/**
 * 顶部提示（宿主页面实现）。导出失败时**必须**让用户看见原因：
 * 之前只写日志，用户只看到系统选择器建的空文件，完全不知道发生了什么。
 */
export type GpNextNotify = (message: string, duration: number) => void;

/** plugin:dialog|open 的 filters 元素 */
export interface GpNextDialogFilter {
  name?: string;
  extensions?: string[];
}

/** gp-next/settings.json 的结构（与 payload 内 polyfill 预置的默认值保持一致） */
export interface GpNextScrollSensitivity {
  enabled: boolean;
  wheel: number;
  discreteMinIntervalMs: number;
}

export interface GpNextSettingsFile {
  version: number;
  packOrder: string[];
  disabledPacks: string[];
  scrollSensitivity: GpNextScrollSensitivity;
}
