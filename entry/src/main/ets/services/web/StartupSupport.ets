import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { util } from '@kit.ArkTS';
import { GPNEXT_SHIM } from '../../common/GpNextShim';
import { CONTROL_MODE_TOUCH, normalizeControlMode } from '../../common/ControlMode';
import { PAYLOAD_DIR } from './PayloadServer';

/** 注入脚本片段名：顺序与拼接规则只在 buildStartupInjectedScript 一处维护 */
const TOUCH_PATCH_RAWFILE: string = 'touchPatch.js';
const STORAGE_BRIDGE_RAWFILE: string = 'storageBridge.js';
const PERF_HOOKS_RAWFILE: string = 'perfHooks.js';
const VIEWPORT_BRIDGE_RAWFILE: string = 'viewportBridge.js';

export interface StartupScriptBundle {
  baseScript: string;
  injectedScript: string;
}

function readRawText(context: common.UIAbilityContext, name: string): string {
  try {
    const bytes = context.resourceManager.getRawFileContentSync(name);
    return util.TextDecoder.create('utf-8').decodeToString(bytes);
  } catch (readErr) {
    const error = readErr as BusinessError;
    console.error(`读取注入脚本片段 ${name} 失败: code=${error.code}, message=${error.message}`);
    return '';
  }
}

/**
 * 拼出 document-start 注入脚本：
 * shim → storage（setItem 钩子先就位）→ perf（早于引擎建 canvas）→ viewport → touch
 * → 待应用导入数据。
 * 待应用的导入数据必须放在整条脚本最末尾，确保 setItem 钩子已经安装、而负载代码还没执行。
 */
export function buildStartupInjectedScript(context: common.UIAbilityContext,
  pendingImportJson: string, renderResolution: string = '100',
  controlMode: string = CONTROL_MODE_TOUCH): StartupScriptBundle {
  const storageBridge: string = readRawText(context, STORAGE_BRIDGE_RAWFILE);
  const perfHooks: string = readRawText(context, PERF_HOOKS_RAWFILE);
  const viewportBridge: string = readRawText(context, VIEWPORT_BRIDGE_RAWFILE);
  const touchPatch: string = readRawText(context, TOUCH_PATCH_RAWFILE);
  const resolutionNumber: number = Number(renderResolution);
  const renderScale: number = resolutionNumber === 75 ? 0.75 : (resolutionNumber === 50 ? 0.5 : 1);
  // 触摸变体 index.touch.js 把游戏的 MouseClickCoolingDown 清零（见 agent/domains/control-mode.md），
  // touchPatch 据此决定是否还需要“跨游戏两帧”的按钮闸门；鼠标模式保持原版冷却。
  const cooldownDisabled: boolean = normalizeControlMode(controlMode) === CONTROL_MODE_TOUCH;
  const configPrefix: string = 'window.__pvzRenderScale = ' + renderScale + ';\n'
    + 'window.__pvzGameClickCooldownDisabled = ' + (cooldownDisabled ? 'true' : 'false') + ';\n'
    + 'window.__gpLegacyScrollMigration = ' + (cooldownDisabled ? 'true' : 'false') + ';\n';
  if (viewportBridge.length === 0) {
    console.error('viewportBridge.js 内容为空，raw 铺满适配不可用');
  }
  const shimScript: string = configPrefix + GPNEXT_SHIM;
  if (touchPatch.length > 0) {
    const baseScript: string = shimScript + '\n;\n' + storageBridge + '\n;\n'
      + perfHooks + '\n;\n' + viewportBridge + '\n;\n' + touchPatch;
    let injected: string = baseScript;
    if (pendingImportJson.length > 0) {
      injected += '\n;\nwindow.__pvzApplyImportSync(' + JSON.stringify(pendingImportJson) + ');';
      console.info(`[A6] 已内联待应用导入数据到注入脚本末尾（${pendingImportJson.length} 字符）`);
    }
    console.info(`注入脚本就绪: shim ${GPNEXT_SHIM.length} B + storage ${storageBridge.length} B + perf ${perfHooks.length} B + viewport ${viewportBridge.length} B + touch ${touchPatch.length} B + render=${renderResolution}% + control=${controlMode}`);
    return { baseScript: baseScript, injectedScript: injected };
  }
  console.error('touchPatch.js 内容为空，仅注入 shim');
  const fallbackScript: string = shimScript + '\n;\n' + viewportBridge;
  return { baseScript: fallbackScript, injectedScript: fallbackScript };
}

/**
 * 负载自检：新布局下「更新负载 = 替换 game/ 目录」，但拦截器对不存在的文件会返回
 * 200 + 空体（见 docs/BUILD.md），换错/换漏目录会静默黑屏。这里只读两个关键文件，返回缺失列表。
 */
export function findMissingPayloadFiles(context: common.UIAbilityContext): string[] {
  const missing: string[] = [];
  for (const rel of [PAYLOAD_DIR + 'index.html', PAYLOAD_DIR + 'src/settings.json']) {
    try {
      const bytes = context.resourceManager.getRawFileContentSync(rel);
      if (!bytes || bytes.byteLength === 0) {
        missing.push(rel);
      }
    } catch (err) {
      missing.push(rel);
    }
  }
  if (missing.length > 0) {
    console.error(`负载文件缺失: ${missing.join(', ')} —— 请确认 ${PAYLOAD_DIR} 目录已完整替换`);
  } else {
    console.info(`负载自检通过: ${PAYLOAD_DIR}`);
  }
  return missing;
}
