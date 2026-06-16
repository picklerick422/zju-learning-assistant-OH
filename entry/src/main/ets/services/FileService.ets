/**
 * FileService —— 鸿蒙文件相关能力：沙箱下载目录、打开文件、复制路径。
 *
 * 文档依据：
 *  - @ohos.file.fileuri：getUriFromPath 把沙箱路径转 uri（打开文件用）
 *  - startAbility + 隐式 want action 'ohos.want.action.viewData' 用默认应用打开文件
 *  - @ohos.pasteboard：复制文本兜底
 *
 * 下载落地策略：Rust 一律下载到应用沙箱（永不 EPERM）；用户可见目录由 ExportService
 * 在下载完成后用 fs.copy 导出。历史坑：早先把 picker 选的真实路径交给 Rust 裸写，
 * 公共目录无权限 → Rust std::fs 报 EPERM(os error 1)，已废弃该做法。
 */

import { fileUri } from '@kit.CoreFileKit';
import { common, Want, wantConstant } from '@kit.AbilityKit';
import { pasteboard, BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

const DOMAIN = 0xD001;
const TAG = 'ZLA';

export class FileService {
  /** Rust 下载落地的沙箱目录（永远可写、无需权限）。 */
  static sandboxDownloadDir(context: common.UIAbilityContext): string {
    return `${context.filesDir}/downloads`;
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
