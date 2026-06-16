/**
 * PermissionService —— user_grant 权限的校验与动态申请。
 *
 * 文档依据（harmonyos-docs / API 24）：
 *  - abilityAccessCtrl.createAtManager() → AtManager
 *  - AtManager.checkAccessToken(tokenId, permission): Promise<GrantStatus>
 *  - AtManager.requestPermissionsFromUser(context, permissions): Promise<{ authResults: number[] }>
 *    authResults[i] === 0 表示已授权。
 *  - bundleManager.getBundleInfoForSelf(GET_BUNDLE_INFO_WITH_APPLICATION) 取 appInfo.accessTokenId。
 *  - 注意：requestPermissionsFromUser 必须在 loadContent/setUIContent 完成后调用，否则失败。
 *
 * 本项目用到的权限：
 *  - ohos.permission.READ_WRITE_DOWNLOAD_DIRECTORY（写系统「下载」公共目录，仅 PC/2in1）。
 */

import { abilityAccessCtrl, bundleManager, common, Permissions } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

const DOMAIN = 0xD001;
const TAG = 'ZLA';

export const PERM_DOWNLOAD_DIR: Permissions = 'ohos.permission.READ_WRITE_DOWNLOAD_DIRECTORY';

export class PermissionService {
  /** 校验某权限当前是否已授予。 */
  static async isGranted(permission: Permissions): Promise<boolean> {
    const atManager = abilityAccessCtrl.createAtManager();
    try {
      const info = await bundleManager.getBundleInfoForSelf(
        bundleManager.BundleFlag.GET_BUNDLE_INFO_WITH_APPLICATION);
      const tokenId = info.appInfo.accessTokenId;
      const status = await atManager.checkAccessToken(tokenId, permission);
      return status === abilityAccessCtrl.GrantStatus.PERMISSION_GRANTED;
    } catch (err) {
      const e = err as BusinessError;
      hilog.error(DOMAIN, TAG, 'checkAccessToken failed: %{public}d %{public}s', e.code, e.message);
      return false;
    }
  }

  /** 确保已授权：已授权直接返回 true；否则弹窗申请，依据结果返回。 */
  static async ensure(context: common.UIAbilityContext, permission: Permissions): Promise<boolean> {
    if (await PermissionService.isGranted(permission)) {
      return true;
    }
    const atManager = abilityAccessCtrl.createAtManager();
    try {
      const data = await atManager.requestPermissionsFromUser(context, [permission]);
      const results = data.authResults;
      const ok = results.length > 0 && results[0] === 0;
      if (!ok) {
        hilog.warn(DOMAIN, TAG, 'permission %{public}s denied by user', permission);
      }
      return ok;
    } catch (err) {
      const e = err as BusinessError;
      hilog.error(DOMAIN, TAG, 'requestPermissionsFromUser failed: %{public}d %{public}s', e.code, e.message);
      return false;
    }
  }

  /** 便捷：确保「下载」公共目录写权限。 */
  static ensureDownloadDir(context: common.UIAbilityContext): Promise<boolean> {
    return PermissionService.ensure(context, PERM_DOWNLOAD_DIR);
  }
}
