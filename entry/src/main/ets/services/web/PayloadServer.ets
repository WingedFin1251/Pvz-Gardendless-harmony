/**
 * 本地负载服务：把 `https://cocos.local/...` 的请求映射到 rawfile。
 *
 * 处理顺序：
 *   1. 校验 URL 前缀、切掉 query、解码、拒绝可疑路径
 *   2. 按规则补负载前缀（壳层自带文件不补）
 *   3. 直接把 `$rawfile`（Resource）交给内核 —— **不做任何堆内读取或缓存**
 *
 * ⚠️ 2026-10-07：这里原来还有一条"同步整文件读 → 回填 LRU 缓存"的路径，已**移除**。
 *    实测（交替 6 轮、A/B 各 3 次，见 docs/perf/RESOURCE_CACHE_AB.md）：
 *    · 命中率只有 0–1%；
 *    · 却多占约 **140MB native 堆**（188,477 kB → 48,439 kB）；
 *    · 启动耗时**没有差异**（首个负载读取：14.109 s vs 14.145 s）。
 *    ⇒ 零收益、零速度代价、净亏内存。所以直接 `$rawfile` 直传，让内核自己读。
 *
 * 说明：读取 rawfile 的函数由页面传入（`$rawfile` 是 UI 全局），数据来源保持不变。
 */

import { CONTROL_MODE_TOUCH, normalizeControlMode } from '../../common/ControlMode';

/** 游戏负载（Cocos 构建产物，含它**自带的** index.html）统一放在 rawfile/<PAYLOAD_DIR> 下 */
export const PAYLOAD_DIR: string = 'game/';

/** 桌面原版与触摸最小改造版的主逻辑脚本（后者仅作为变体存放，不直接引用） */
const DESKTOP_MAIN_SCRIPT: string = PAYLOAD_DIR + 'assets/main/index.js';
const TOUCH_MAIN_SCRIPT: string = PAYLOAD_DIR + 'assets/main/index.touch.js';

/**
 * 负载覆盖层：GP-NL 1.7.3 大模组低内存导入的三个 hashed 模块与启动模块的视口 hook。
 * 原始 `rawfile/game/` 保持原样，修正版纳入 Git 放在 rawfile/gpnext-overrides/。
 * 换上游负载后 hashed 文件名变化，这里不会误命中；届时按新文件名重新生成覆盖模块。
 */
const GP_NEXT_OVERRIDE_FILES: string[] = [
  PAYLOAD_DIR + 'assets/game-BTc_1rNr.js',
  PAYLOAD_DIR + 'assets/mod-package-picker-Ck8a92F0.js',
  PAYLOAD_DIR + 'assets/local-pack-sync-B2iNd-NM.js',
  PAYLOAD_DIR + 'assets/pack-install-store-Cdl56WHg.js'
];
const GP_NEXT_OVERRIDE_DIR: string = 'gpnext-overrides/';

/**
 * 非 hashed JS 的 CodeCache 修订号。
 *
 * `$rawfile` 直传时无法取得字节长度，ResponseDataID 原先只含路径；而 index.touch.js
 * 等路径在更新后保持不变，内核可能继续执行旧 CodeCache。
 * 修改这些 JS 后递增本值，强制丢弃旧编译缓存。
 */
const RESPONSE_CACHE_REVISION: string = 'gpnl-0.16.44-viewport-1';

/** 留在 rawfile 根、由壳层自己提供的文件：不补负载前缀 */
const SHELL_ROOT_FILES: string[] = ['touchPatch.js', 'storageBridge.js', 'perfHooks.js'];

/**
 * 文件后缀 → MIME。
 * 其余一律按二进制：0.15.0 的 lite 用 .avif 纹理，先前 default=text/plain
 * 会让图片解码失败、引擎资源加载卡死（表现为面板一直「Waiting for engine…」）。
 */
export function mimeOf(fileName: string): string {
  const ext = fileName.split('.').pop()?.toLowerCase();
  switch (ext) {
    case 'html': return 'text/html';
    case 'js': return 'application/javascript';
    case 'wasm': return 'application/wasm';
    case 'json': return 'application/json';
    case 'css': return 'text/css';
    case 'png': return 'image/png';
    case 'jpg':
    case 'jpeg': return 'image/jpeg';
    case 'webp': return 'image/webp';
    case 'avif': return 'image/avif';
    case 'gif': return 'image/gif';
    // 音频/视频：Cocos 多数场景按 ArrayBuffer 解码，MIME 主要影响直接播放
    case 'mp3': return 'audio/mpeg';
    case 'm4a': return 'audio/mp4';
    case 'aac': return 'audio/aac';
    case 'ogg': return 'audio/ogg';
    case 'wav': return 'audio/wav';
    case 'mp4': return 'video/mp4';
    case 'webm': return 'video/webm';
    case 'ttf': return 'font/ttf';
    case 'otf': return 'font/otf';
    case 'woff': return 'font/woff';
    case 'woff2': return 'font/woff2';
    case 'txt': return 'text/plain';
    case 'xml': return 'application/xml';
    case 'csv': return 'text/csv';
    case 'svg': return 'image/svg+xml';
    case 'data': return 'application/octet-stream';
    default: return 'application/octet-stream';
  }
}

export class PayloadServer {
  /**
   * 处理一次请求。
   * @param url 请求 URL（非 cocos.local 的一律返回 null）
   * @param readRawfile 读取 rawfile 的函数（页面传 `$rawfile`，保持数据来源不变）
   * @param controlMode 当前操控模式；触摸模式把 /assets/main/index.js 路由到最小改造版
   */
  static serve(url: string,
    readRawfile: (path: string) => Resource,
    controlMode: string = CONTROL_MODE_TOUCH): WebResourceResponse | null {
    if (!url.startsWith('https://cocos.local/')) {
      return null;
    }
    // ⚠️ 顺序：**先切 query 再 decode**。反过来的话，文件名里含 `%3F` 的请求会被截断。
    const rawPath = url.replace('https://cocos.local/', '').split('?')[0];
    let rawFilePath: string;
    try {
      rawFilePath = decodeURIComponent(rawPath);
    } catch (error) {
      // 畸形转义（如 `%zz`）会让 decodeURIComponent 抛异常；不接住就会抛穿 ArkWeb 的回调
      console.warn(`URL 解码失败，按未找到处理: ${rawPath}`);
      return null;
    }

    // 路径穿越防护：解码后再查（`%2e%2e` 解码后就是 `..`），命中即本地拒绝，不外发
    if (rawFilePath.indexOf('..') >= 0 || rawFilePath.indexOf('\\') >= 0 ||
      rawFilePath.indexOf('\u0000') >= 0) {
      console.warn(`拒绝可疑路径: ${rawFilePath}`);
      const denied = new WebResourceResponse();
      denied.setResponseCode(403);
      denied.setReasonMessage('Forbidden');
      denied.setResponseIsReady(true);
      return denied;
    }

    // 负载自带的 index.html 用根绝对路径引用自己的模块（/assets/<hash>.js），故这里补前缀；
    // 已经是 game/ 开头的请求（来自页面的相对路径）不重复补。
    if (!rawFilePath.startsWith(PAYLOAD_DIR) && SHELL_ROOT_FILES.indexOf(rawFilePath) < 0) {
      rawFilePath = PAYLOAD_DIR + rawFilePath;
    }

    // 直接 `$rawfile`（Resource）交给内核：内核自己读文件，内容不进 ArkTS 堆。
    // 历史：此处曾有一条"同步整文件读 + 回填 LRU 缓存"的路径，实测为负优化已移除
    // （命中率 0–1%，却多占约 140MB native 堆；启动耗时无差异），见 docs/perf/RESOURCE_CACHE_AB.md。
    const servedPath: string = PayloadServer.resolveServedPath(rawFilePath, controlMode);
    try {
      return PayloadServer.buildResponse(readRawfile(servedPath), mimeOf(servedPath), servedPath);
    } catch (error) {
      console.error(`拦截器读取文件失败: ${servedPath}`, error);
      return null;
    }
  }

  /**
   * 将游戏请求的主脚本路由到当前模式对应的 rawfile。
   * 返回的 servedPath 同时作为 CodeCache 种子：两种模式共用同一请求 URL，但缓存必须分开。
   */
  private static resolveServedPath(rawFilePath: string, controlMode: string): string {
    if (GP_NEXT_OVERRIDE_FILES.indexOf(rawFilePath) >= 0) {
      const slash: number = rawFilePath.lastIndexOf('/');
      return GP_NEXT_OVERRIDE_DIR + rawFilePath.substring(slash + 1);
    }
    if (normalizeControlMode(controlMode) === CONTROL_MODE_TOUCH &&
      rawFilePath === DESKTOP_MAIN_SCRIPT) {
      return TOUCH_MAIN_SCRIPT;
    }
    return rawFilePath;
  }

  /**
   * 生成 CodeCache 用的 ResponseDataID。
   *
   * 官方《自定义页面请求响应》：在响应头里加 ResponseDataID，内核会为该 JS 生成 CodeCache；
   * **不加则默认不生成**；且要求 ① 格式为不超过 13 位纯数字 ② 响应长度 ≥ 1024 ③ 内容变更时必须换值。
   *
   * 这里用「路径 + 字节长度」的简易哈希：负载资源名本身带内容哈希，长度再兜一层，
   * 足以在负载更新时改变取值。⚠️ 待实测项：该头在 onInterceptRequest 路径上的实际收益。
   */
  private static codeCacheId(seed: string): string {
    let hash = 2166136261;                       // FNV-1a 32bit
    for (let i = 0; i < seed.length; i++) {
      hash ^= seed.charCodeAt(i);
      hash = (hash * 16777619) >>> 0;
    }
    const text = `${hash}`.padStart(10, '0').slice(0, 13);
    return text;
  }

  /** 统一构造 200 响应 */
  private static buildResponse(data: ArrayBuffer | Resource, mime: string, path?: string): WebResourceResponse {
    const response = new WebResourceResponse();
    response.setResponseData(data);
    // ⚠️ 只有文本类才设 utf-8。
    // 首次实测教训：给二进制（wasm/avif/png…）设了 utf-8 后，内核按文本解码字节，
    // 资源全部被解坏 —— 表现是整包卡在 Cocos 引擎启动页（引擎 JS 是文本所以能过）。
    if (PayloadServer.isTextMime(mime)) {
      response.setResponseEncoding('utf-8');
    }
    response.setResponseMimeType(mime);
    response.setResponseCode(200);
    response.setReasonMessage('OK');
    // CodeCache：值随"路径 + 修订号 + 字节长度"变化。`$rawfile` 直传时拿不到长度，
    // 未带内容哈希的改写 JS 依赖 RESPONSE_CACHE_REVISION 手动失效旧缓存。
    // 官方另有"响应长度 ≥1024 才生成"的条件，那是内核侧的判断，这里不必自己筛。
    if (mime === 'application/javascript' && path !== undefined) {
      const byteLength = PayloadServer.dataByteLength(data);
      const seed = byteLength > 0
        ? `${path}:${RESPONSE_CACHE_REVISION}:${byteLength}`
        : `${path}:${RESPONSE_CACHE_REVISION}`;
      response.setResponseHeader([{ headerKey: 'ResponseDataID', headerValue: PayloadServer.codeCacheId(seed) }]);
    }
    response.setResponseIsReady(true);
    return response;
  }

  /** 取响应数据的字节长度；Resource 类型拿不到长度则返回 0（此时不加 CodeCache 头） */
  private static dataByteLength(data: ArrayBuffer | Resource): number {
    if (data instanceof ArrayBuffer) {
      return data.byteLength;
    }
    return 0;
  }

  /** 文本类 MIME：这类才需要显式 utf-8；二进制一律不设编码，交由内核按 MIME 处理 */
  private static isTextMime(mime: string): boolean {
    return mime.startsWith('text/') ||
      mime === 'application/javascript' ||
      mime === 'application/json' ||
      mime === 'application/xml';
  }


}
