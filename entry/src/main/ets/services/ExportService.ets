/**
 * ExportService —— 把沙箱里下好的课件导出到「用户可见的目录」。
 *
 * 背景：Rust 只往应用沙箱写（永不 EPERM）。沙箱外的真实目录由 ArkTS 用鸿蒙文件 API 落地，
 *      符合架构边界“和鸿蒙系统打交道的逻辑放 ArkTS”。
 *
 * 目标目录二选一：
 *  1. 用户用 DocumentViewPicker 选的任意文件夹 → 其 URI 经 fileShare 持久化授权后长期可写；
 *  2. 未选则默认系统「下载」目录（需 READ_WRITE_DOWNLOAD_DIRECTORY，见 FileService/PermissionService）。
 *
 * 写入统一用 fs.copy(srcUri, destUri)：按 URI 拷贝、支持目录、强制覆盖。
 *
 * 文档依据（harmonyos-docs / API 24）：
 *  - picker.DocumentViewPicker.select({ selectMode: FOLDER }) → 文件夹 URI（临时读写权限）
 *  - fileShare.persistPermission / activatePermission（需 ohos.permission.FILE_ACCESS_PERSIST，
 *    syscap SystemCapability.FileManagement.AppFileService.FolderAuthorization）
 *  - fileIo.copy(srcUri, destUri, options?)（syscap ...File.FileIO，强制覆盖、入参为文件/目录 URI）
 *  - fileUri.getUriFromPath(path) 把沙箱路径转 URI
 *
 * ⚠️ 真机需验证点：fs.copy 是否自动创建多层目标目录；选中文件夹 URI 追加子目录段后能否被授权覆盖。
 */

import { picker, fileShare, fileIo, fileUri, Environment } from '@kit.CoreFileKit';
import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { PermissionService } from './PermissionService';

const DOMAIN = 0xD001;
const TAG = 'ZLA';
const RW: number = fileShare.OperationMode.READ_MODE | fileShare.OperationMode.WRITE_MODE;
const APP_SUBDIR = '浙大学习助手';

export class ExportService {
  /** 设备是否支持文件夹持久化授权（非 2in1 一般不支持）。 */
  static persistSupported(): boolean {
    return canIUse('SystemCapability.FileManagement.AppFileService.FolderAuthorization');
  }

  /** 让用户选导出文件夹，成功则持久化授权并返回 URI；取消/失败返回 null。 */
  static async pickExportFolder(context: common.UIAbilityContext): Promise<string | null> {
    try {
      const opt = new picker.DocumentSelectOptions();
      opt.selectMode = picker.DocumentSelectMode.FOLDER;
      opt.maxSelectNumber = 1;
      const uris: string[] = await new picker.DocumentViewPicker(context).select(opt);
      if (!uris || uris.length === 0) {
        return null;
      }
      const uri = uris[0];
      await ExportService.persist(uri);
      hilog.info(DOMAIN, TAG, 'picked export folder uri=%{public}s', uri);
      return uri;
    } catch (err) {
      const e = err as BusinessError;
      hilog.error(DOMAIN, TAG, 'pickExportFolder failed: %{public}d %{public}s', e.code, e.message);
      return null;
    }
  }

  /** 持久化某 URI 的读写授权（只能对已获取的临时权限持久化）。 */
  private static async persist(uri: string): Promise<void> {
    if (!ExportService.persistSupported()) {
      return;
    }
    try {
      const policies: Array<fileShare.PolicyInfo> = [{ uri: uri, operationMode: RW }];
      await fileShare.persistPermission(policies);
    } catch (err) {
      const e = err as BusinessError;
      hilog.warn(DOMAIN, TAG, 'persistPermission failed: %{public}d %{public}s', e.code, e.message);
    }
  }

  /** 应用启动时激活已持久化的目录授权；返回是否可用。 */
  static async activate(uri: string): Promise<boolean> {
    if (!uri || uri.length === 0 || !ExportService.persistSupported()) {
      return false;
    }
    try {
      const policies: Array<fileShare.PolicyInfo> = [{ uri: uri, operationMode: RW }];
      await fileShare.activatePermission(policies);
      return true;
    } catch (err) {
      const e = err as BusinessError;
      hilog.warn(DOMAIN, TAG, 'activatePermission failed: %{public}d %{public}s', e.code, e.message);
      return false;
    }
  }

  /**
   * 把某门课在沙箱里的目录导出到目标目录下的同名子目录。
   *  @param context          UIAbility 上下文
   *  @param sandboxCourseDir 沙箱内该课程目录的真实路径（Rust 写入处）
   *  @param courseName       课程名（用作目标子目录名）
   *  @param exportUri        用户选定的导出目录 URI；空串=用默认「下载」目录
   *  @returns 成功导出的用户可见路径描述；失败/留在沙箱返回 null
   */
  static async exportCourse(context: common.UIAbilityContext, sandboxCourseDir: string,
    courseName: string, exportUri: string): Promise<string | null> {
    const srcUri = fileUri.getUriFromPath(sandboxCourseDir);

    // 目标子目录 URI
    let destUri: string;
    let display: string;
    if (exportUri && exportUri.length > 0) {
      // 选中文件夹：在其 URI 后追加（编码后的）课程名子目录
      const ok = await ExportService.activate(exportUri);
      if (!ok) {
        hilog.warn(DOMAIN, TAG, 'export folder not active, keep in sandbox');
        return null;
      }
      destUri = `${exportUri}/${encodeURIComponent(courseName)}`;
      display = `${new fileUri.FileUri(exportUri).path}/${courseName}`;
    } else {
      // 默认「下载」目录：需先拿到公共目录写权限
      const granted = await PermissionService.ensureDownloadDir(context);
      if (!granted) {
        return null;
      }
      let base: string;
      try {
        base = Environment.getUserDownloadDir();
      } catch (err) {
        const e = err as BusinessError;
        hilog.error(DOMAIN, TAG, 'getUserDownloadDir failed: %{public}d %{public}s', e.code, e.message);
        return null;
      }
      const destPath = `${base}/${APP_SUBDIR}/${courseName}`;
      destUri = fileUri.getUriFromPath(destPath);
      display = destPath;
    }

    try {
      await fileIo.copy(srcUri, destUri);
      hilog.info(DOMAIN, TAG, 'exported course to %{public}s', display);
      return display;
    } catch (err) {
      const e = err as BusinessError;
      hilog.error(DOMAIN, TAG, 'fileIo.copy failed: %{public}d %{public}s', e.code, e.message);
      return null;
    }
  }
}
