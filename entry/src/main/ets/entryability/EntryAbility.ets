import { AbilityConstant, ConfigurationConstant, UIAbility, Want } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { SettingsService } from '../services/SettingsService';
import { AppState } from '../services/AppState';

const DOMAIN = 0xD001;
const TAG = 'ZLA';

export default class EntryAbility extends UIAbility {
  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    // 跟随系统深色模式（对齐原版"跟随系统暗黑模式"）
    this.context.getApplicationContext().setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET);

    // 初始化配置存储
    SettingsService.init(this.context);
    const fallback = `${this.context.filesDir}/downloads`;
    AppState.get().config = SettingsService.load(fallback);
    hilog.info(DOMAIN, TAG, 'EntryAbility onCreate, savePath=%{public}s', AppState.get().config!.save_path);
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    windowStage.loadContent('pages/Index', (err) => {
      if (err.code) {
        hilog.error(DOMAIN, TAG, 'loadContent failed: %{public}s', JSON.stringify(err));
        return;
      }
      hilog.info(DOMAIN, TAG, 'loadContent succeeded');
    });
  }

  onForeground(): void {}
  onBackground(): void {}
  onDestroy(): void {}
}
