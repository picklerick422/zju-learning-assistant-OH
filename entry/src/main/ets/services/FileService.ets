/**
 * FileService —— 鸿蒙文件相关能力：选下载目录、打开文件、复制路径。
 *
 * 文档依据：
 *  - @ohos.file.picker：DocumentViewPicker(ctx).select({ selectMode: FOLDER }) -> Array<uri>
 *  - @ohos.file.fileuri：new fileUri.FileUri(uri).path 把 uri 转沙箱/文件路径；getUriFromPath 反向
 *  - startAbility + 隐式 want action 'ohos.want.action.viewData' 用默认应用打开文件
 *  - @ohos.pasteboard：复制文本兜底
 */

import { picker } from '@kit.CoreFileKit';
import { fileUri } from '@kit.CoreFileKit';
import { common, Want, wantConstant } from '@kit.AbilityKit';
import { pasteboard, BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

const DOMAIN = 0xD001;
const TAG = 'ZLA';

export class FileService {
  /** 让用户选一个下载目录，返回可写的文件路径；取消返回 null。 */
  static async pickDownloadFolder(context: common.UIAbilityContext): Promise<string | null> {
    try {
      const options = new picker.DocumentSelectOptions();
      options.selectMode = picker.DocumentSelectMode.FOLDER;
      options.maxSelectNumber = 1;
      const documentPicker = new picker.DocumentViewPicker(context);
      const uris: Array<string> = await documentPicker.select(options);
      if (!uris || uris.length === 0) {
        return null;
      }
      const path = new fileUri.FileUri(uris[0]).path;
      hilog.info(DOMAIN, TAG, 'picked folder uri=%{public}s path=%{public}s', uris[0], path);
      return path;
    } catch (err) {
      const e = err as BusinessError;
      hilog.error(DOMAIN, TAG, 'pickDownloadFolder failed: %{public}d %{public}s', e.code, e.message);
      return null;
    }
  }

  /** 用默认应用打开一个文件。带上 MIME type，否则部分应用（如 WPS）只会打开主页不加载文件。 */
  static async openFile(context: common.UIAbilityContext, filePath: string): Promise<boolean> {
    try {
      const uri = fileUri.getUriFromPath(filePath);
      const want: Want = {
        action: 'ohos.want.action.viewData',
        uri: uri,
        type: mimeOf(filePath),
        flags: wantConstant.Flags.FLAG_AUTH_READ_URI_PERMISSION,
      };
      await context.startAbility(want);
      return true;
    } catch (err) {
      const e = err as BusinessError;
      hilog.error(DOMAIN, TAG, 'openFile failed: %{public}d %{public}s', e.code, e.message);
      return false;
    }
  }

  /** 复制文本到剪贴板（“复制路径”兜底，必定可用）。 */
  static copyText(text: string): void {
    const data = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text);
    pasteboard.getSystemPasteboard().setData(data);
  }
}

/** 按扩展名推断 MIME type。 */
function mimeOf(path: string): string {
  const dot = path.lastIndexOf('.');
  const ext = dot >= 0 ? path.slice(dot + 1).toLowerCase() : '';
  switch (ext) {
    case 'pdf': return 'application/pdf';
    case 'doc': return 'application/msword';
    case 'docx': return 'application/vnd.openxmlformats-officedocument.wordprocessingml.document';
    case 'ppt': return 'application/vnd.ms-powerpoint';
    case 'pptx': return 'application/vnd.openxmlformats-officedocument.presentationml.presentation';
    case 'xls': return 'application/vnd.ms-excel';
    case 'xlsx': return 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';
    case 'txt': return 'text/plain';
    case 'png': return 'image/png';
    case 'jpg':
    case 'jpeg': return 'image/jpeg';
    case 'gif': return 'image/gif';
    case 'zip': return 'application/zip';
    case 'mp4': return 'video/mp4';
    case 'mp3': return 'audio/mpeg';
    default: return 'application/octet-stream';
  }
}
