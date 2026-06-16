import { AbilityConstant, UIAbility, Want } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { SettingsService } from '../services/SettingsService';
import { DownloadHistoryService } from '../services/DownloadHistoryService';
import { AppState } from '../services/AppState';
import { WindowService } from '../services/WindowService';
import { ThemeService } from '../services/ThemeService';
import { ExportService } from '../services/ExportService';

const DOMAIN = 0xD001;
const TAG = 'ZLA';

export default class EntryAbility extends UIAbility {
  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    // 初始化配置存储
    SettingsService.init(this.context);
    const fallback = `${this.context.filesDir}/downloads`;
    AppState.get().config = SettingsService.load(fallback);
    // 载入持久化的下载历史（已完成/失败），让下载页重启后仍有记录与计数。
    DownloadHistoryService.init(this.context);
    AppState.get().tasks = DownloadHistoryService.loadAll();
    AppState.get().recount();
    // 应用持久化的主题（'system' 跟随系统 / 'light' / 'dark'）
    ThemeService.apply(this.context, AppState.get().config!.theme);
    // 若用户先前选过导出文件夹，启动时激活其持久化授权（否则本次会话首次导出会失败）。
    const exportUri = AppState.get().config!.export_uri;
    if (exportUri && exportUri.length > 0) {
      ExportService.activate(exportUri);
    }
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
