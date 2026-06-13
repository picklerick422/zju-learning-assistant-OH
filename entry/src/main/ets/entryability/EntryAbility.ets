import { AbilityConstant, UIAbility, Want } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { SettingsService } from '../services/SettingsService';
import { AppState } from '../services/AppState';
import { WindowService } from '../services/WindowService';
import { ThemeService } from '../services/ThemeService';

const DOMAIN = 0xD001;
const TAG = 'ZLA';

export default class EntryAbility extends UIAbility {
  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    // 初始化配置存储
    SettingsService.init(this.context);
    const fallback = `${this.context.filesDir}/downloads`;
    AppState.get().config = SettingsService.load(fallback);
    // 应用持久化的主题（'system' 跟随系统 / 'light' / 'dark'）
    ThemeService.apply(this.context, AppState.get().config!.theme);
    hilog.info(DOMAIN, TAG, 'EntryAbility onCreate, savePath=%{public}s', AppState.get().config!.save_path);
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    windowStage.loadContent('pages/Index', (err) => {
      if (err.code) {
        hilog.error(DOMAIN, TAG, 'loadContent failed: %{public}s', JSON.stringify(err));
        return;
      }
      hilog.info(DOMAIN, TAG, 'loadContent succeeded');
      // 隐藏系统默认标题栏（图标+应用名），保留三键区，内容延伸至顶部
      WindowService.setup(windowStage);
    });
  }

  onForeground(): void {}
  onBackground(): void {}
  onDestroy(): void {}
}
