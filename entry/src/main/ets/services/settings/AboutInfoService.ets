import { bundleManager, common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
import { BusinessError } from '@kit.BasicServicesKit';

/** 「关于」页面所需的只读信息。 */
export interface AboutInfo {
  versionName: string;
  versionCode: number;
  bundleName: string;
  dataRoot: string;
  lucideLicenseText: string;
  gameLicenseText: string;
}

export function emptyAboutInfo(): AboutInfo {
  return {
    versionName: 'unknown',
    versionCode: 0,
    bundleName: '',
    dataRoot: '',
    lucideLicenseText: '',
    gameLicenseText: ''
  };
}

function readRawText(context: common.UIAbilityContext, name: string): string {
  try {
    const bytes: Uint8Array = context.resourceManager.getRawFileContentSync(name);
    return util.TextDecoder.create('utf-8').decodeToString(bytes);
  } catch (err) {
    const error = err as BusinessError;
    console.error(`读取许可文本 ${name} 失败: code=${error.code}, message=${error.message}`);
    return '';
  }
}

/** 收集应用版本/包名/数据目录与随包内的开源许可文本；全部失败兜底，不抛异常。 */
export class AboutInfoService {
  static collect(context: common.UIAbilityContext, dataRoot: string): AboutInfo {
    let versionName: string = 'unknown';
    let versionCode: number = 0;
    let bundleName: string = '';
    try {
      const info = bundleManager.getBundleInfoForSelfSync(bundleManager.BundleFlag.GET_BUNDLE_INFO_DEFAULT);
      if (info.versionName && info.versionName.length > 0) {
        versionName = info.versionName;
      }
      versionCode = info.versionCode;
      bundleName = info.name;
    } catch (err) {
      const error = err as BusinessError;
      console.error(`读取应用版本信息失败: code=${error.code}, message=${error.message}`);
    }
    return {
      versionName: versionName,
      versionCode: versionCode,
      bundleName: bundleName,
      dataRoot: dataRoot,
      lucideLicenseText: readRawText(context, 'licenses/LUCIDE_ICONS_LICENSE.txt'),
      gameLicenseText: readRawText(context, 'licenses/GARDENDLESS_GPL-3.0.txt')
    };
  }
}
