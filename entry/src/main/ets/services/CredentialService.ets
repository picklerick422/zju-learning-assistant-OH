/**
 * CredentialService —— 用 Asset Store Kit（关键资产存储服务）安全存取学号/密码。
 * 等价于原版的 keyring。凭据加密存于系统，卸载即清空。
 *
 * 文档依据（@ohos.security.asset，API 24）：
 *  - asset.addSync(AssetMap) / removeSync(query) / querySync(query): Array<AssetMap>
 *  - 读取明文：query 时设 Tag.RETURN_TYPE = ReturnType.ALL，再 get(Tag.SECRET)
 *  - 值类型：SECRET/ALIAS/DATA_LABEL_NORMAL_1 为 Uint8Array；ACCESSIBILITY/RETURN_TYPE 为 number 枚举
 *
 * 铁律 #7：凭据只存这里，绝不落盘明文 / 打印密码。
 */

import { asset } from '@kit.AssetStoreKit';
import { util } from '@kit.ArkTS';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

const DOMAIN = 0xD001;
const TAG = 'ZLA';

/** 固定别名：本应用只存一份"当前用户"凭据。 */
const ALIAS = 'zla_credential';

export interface Credential {
  username: string;
  password: string;
}

function strToU8(s: string): Uint8Array {
  return new util.TextEncoder().encodeInto(s);
}
function u8ToStr(u: Uint8Array): string {
  return new util.TextDecoder().decodeWithStream(u, { stream: false });
}

export class CredentialService {
  /** 保存（覆盖）凭据：username 存 DATA_LABEL_NORMAL_1，password 存 SECRET。 */
  static save(cred: Credential): void {
    // 先删旧的，避免 24000003 already exists
    CredentialService.remove();
    const attr: asset.AssetMap = new Map();
    attr.set(asset.Tag.ALIAS, strToU8(ALIAS));
    attr.set(asset.Tag.SECRET, strToU8(cred.password));
    attr.set(asset.Tag.DATA_LABEL_NORMAL_1, strToU8(cred.username));
    // 首次解锁后可访问（支持自动登录），无需用户每次认证
    attr.set(asset.Tag.ACCESSIBILITY, asset.Accessibility.DEVICE_FIRST_UNLOCKED);
    try {
      asset.addSync(attr);
    } catch (err) {
      const e = err as BusinessError;
      hilog.error(DOMAIN, TAG, 'asset add failed: code=%{public}d', e.code);
      throw new Error(`保存凭据失败 (code=${e.code})`);
    }
  }

  /** 读取凭据；无则返回 null。 */
  static load(): Credential | null {
    const query: asset.AssetMap = new Map();
    query.set(asset.Tag.ALIAS, strToU8(ALIAS));
    query.set(asset.Tag.RETURN_TYPE, asset.ReturnType.ALL); // 返回明文 + 属性
    try {
      const res: Array<asset.AssetMap> = asset.querySync(query);
      if (res.length === 0) {
        return null;
      }
      const item = res[0];
      const secret = item.get(asset.Tag.SECRET) as Uint8Array;
      const label = item.get(asset.Tag.DATA_LABEL_NORMAL_1) as Uint8Array;
      return {
        username: label ? u8ToStr(label) : '',
        password: secret ? u8ToStr(secret) : '',
      };
    } catch (err) {
      const e = err as BusinessError;
      // 24000002 = not found：视为"无凭据"，非错误
      if (e.code !== 24000002) {
        hilog.error(DOMAIN, TAG, 'asset query failed: code=%{public}d', e.code);
      }
      return null;
    }
  }

  /** 删除凭据（退出登录 / 取消记住）。not-found 静默忽略。 */
  static remove(): void {
    const query: asset.AssetMap = new Map();
    query.set(asset.Tag.ALIAS, strToU8(ALIAS));
    try {
      asset.removeSync(query);
    } catch (err) {
      const e = err as BusinessError;
      if (e.code !== 24000002) {
        hilog.warn(DOMAIN, TAG, 'asset remove failed: code=%{public}d', e.code);
      }
    }
  }

  static has(): boolean {
    return CredentialService.load() !== null;
  }
}
