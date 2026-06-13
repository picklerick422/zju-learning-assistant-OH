/**
 * SettingsService —— 用 Preferences（用户首选项）持久化应用配置。
 *
 * 文档依据（@ohos.data.preferences，API 24）：
 *  - preferences.getPreferencesSync(context, { name }): Preferences
 *  - pref.getSync(key, default) / putSync(key, value) / flush(): Promise<void>
 *
 * 用法：在 EntryAbility.onCreate 调用 SettingsService.init(context) 后即可全局使用。
 */

import { preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { AppConfig, AppConfigData } from '../model/Types';

const DOMAIN = 0xD001;
const TAG = 'ZLA';
const STORE = 'zla_settings';
const KEY = 'config';

export class SettingsService {
  private static pref: preferences.Preferences | null = null;

  static init(context: common.UIAbilityContext): void {
    SettingsService.pref = preferences.getPreferencesSync(context, { name: STORE });
  }

  private static ensure(): preferences.Preferences {
    if (!SettingsService.pref) {
      throw new Error('SettingsService 未初始化，请先在 EntryAbility 调用 init(context)');
    }
    return SettingsService.pref;
  }

  /** 读取配置；首次无配置时返回默认值（save_path 由调用方传入下载目录）。 */
  static load(fallbackSavePath: string): AppConfig {
    try {
      const raw = SettingsService.ensure().getSync(KEY, '') as string;
      if (raw && raw.length > 0) {
        const data = JSON.parse(raw) as AppConfigData;
        return AppConfig.fromData(data, fallbackSavePath);
      }
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'load config failed: %{public}s', String(e));
    }
    return AppConfig.create(fallbackSavePath);
  }

  /** 写入并落盘。 */
  static async save(cfg: AppConfig): Promise<void> {
    const pref = SettingsService.ensure();
    pref.putSync(KEY, JSON.stringify(cfg.toData()));
    await pref.flush();
  }
}
