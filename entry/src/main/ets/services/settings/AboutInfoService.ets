import { bundleManager, common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';

/** 「关于」页面所需的只读信息。 */
export interface AboutInfo {
  versionName: string;
  versionCode: number;
  bundleName: string;
  dataRoot: string;
}

export function emptyAboutInfo(): AboutInfo {
  return {
    versionName: 'unknown',
    versionCode: 0,
    bundleName: '',
    dataRoot: ''
  };
}

/** 收集应用版本、包名与数据目录；全部失败兜底，不抛异常。 */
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
      dataRoot: dataRoot
    };
  }
}
