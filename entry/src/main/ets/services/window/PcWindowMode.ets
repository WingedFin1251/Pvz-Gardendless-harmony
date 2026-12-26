import { window } from '@kit.ArkUI';
import { deviceInfo } from '@kit.BasicServicesKit';

/**
 * 当前窗口是否处于 PC 形态：
 * - 2in1 设备始终按 PC 形态处理；
 * - 平板进入电脑模式/自由窗口后，isInFreeWindowMode() 返回 true。
 * 旧系统没有该 API 时由调用方/此处兜底为 false，不影响普通平板分支。
 */
export function isPcWindowMode(mainWindow: window.Window): boolean {
  if (deviceInfo.deviceType === deviceInfo.DeviceTypes.TYPE_2IN1) {
    return true;
  }
  try {
    return mainWindow.isInFreeWindowMode();
  } catch (err) {
    return false;
  }
}

/**
 * 应用窗口形态：
 * - PC 形态：全屏开关开启时 ENTER_IMMERSIVE，关闭时保持普通最大化；
 * - 普通平板/手机：保持原有沉浸式全屏布局。
 */
export async function applyPcWindowMode(mainWindow: window.Window, pcMode: boolean,
  startFullscreen: boolean): Promise<void> {
  if (pcMode) {
    await mainWindow.setWindowLayoutFullScreen(startFullscreen);
    await mainWindow.maximize(startFullscreen
      ? window.MaximizePresentation.ENTER_IMMERSIVE
      : window.MaximizePresentation.EXIT_IMMERSIVE);
    return;
  }
  await mainWindow.setWindowLayoutFullScreen(true);
  // @SuppressWarnings syscap
  await mainWindow.setWindowSystemBarEnable([]);
}
