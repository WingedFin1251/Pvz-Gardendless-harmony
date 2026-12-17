import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { FilePickerHelper } from '../common/FilePickerHelper';

/**
 * 宿主对文件选择器的统一封装：选择器初始化、取消/失败语义与用户提示都留在这一层；
 * 页面只把结果交给桥、备份流程或下载流程，不再直接持有 FilePickerHelper。
 */
export class FilePickerHost {
  private helper?: FilePickerHelper;
  private notify: (message: string, duration: number) => void = () => { };

  attach(context: common.UIAbilityContext, notify: (message: string, duration: number) => void): void {
    this.helper = new FilePickerHelper(context);
    this.notify = notify;
  }

  /** 网页发起“另存为”：宽容版，失败时提示真实原因并返回 null（让用户离开当前流程）。 */
  async pickSaveTarget(fileName: string): Promise<string | null> {
    if (!this.helper) {
      return null;
    }
    try {
      return await this.helper.selectSavePath(fileName);
    } catch (err) {
      const error = err as BusinessError;
      console.error(`选择保存位置失败: ${error.message}`);
      this.notify(error.message, 4000);
      return null;
    }
  }

  /** 严格版：失败时抛出，让 DownloadSaver 能区分“用户取消”和“权限被拒/选择失败”。 */
  async pickSaveTargetStrict(fileName: string): Promise<string | null> {
    if (!this.helper) {
      throw new Error('文件选择器尚未初始化');
    }
    return await this.helper.selectSavePath(fileName);
  }

  /** 新版模组导入：按需选文件夹或按后缀选若干文件。 */
  async pickOpenTargets(extensions: string[], multiple: boolean, directory: boolean): Promise<string[]> {
    if (!this.helper) {
      return [];
    }
    if (directory) {
      const folder = await this.helper.selectFolder();
      return folder ? [folder] : [];
    }
    return await this.helper.selectFilesWithExtensions(extensions, multiple);
  }

  /** 选择 GP-Next 数据包（.zip）或单文件补丁。 */
  async selectPackFiles(): Promise<string[]> {
    if (!this.helper) {
      return [];
    }
    return await this.helper.selectPackFiles();
  }

  /** A6：选一个备份文件（用户取消返回 null；选择失败仍按原逻辑抛出）。 */
  async pickStorageFile(): Promise<string | null> {
    if (!this.helper) {
      return null;
    }
    const uris = await this.helper.selectStorageFile();
    return (uris && uris.length > 0) ? uris[0] : null;
  }
}
