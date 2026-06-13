/**
 * WindowService —— 自定义窗口标题栏（PC / 2in1 自由窗口沉浸式）。
 *
 * 文档依据（@ohos.window，API 24，最佳实践《窗口沉浸式》）：
 *  - 自由窗口标题栏含「应用图标 + 应用名称 + 三键区(最小化/最大化/关闭)」。
 *    setWindowDecorVisible(false) → 隐藏图标与名称，仅保留右上角三键区，页面延伸至原标题栏区域。
 *  - getTitleButtonRect(): TitleButtonRect {right, top, width, height}（单位 vp，坐标相对窗口右上角）
 *    on('windowTitleButtonRectChange') 监听三键区尺寸变化，用于内容避让。
 *  - startMoving(): Promise<void> 仅可在 onTouch 的 TouchType.Down 回调里调用，实现自定义标题栏拖拽。
 *
 * 把三键区宽度写入 AppState.captionBtnWidth，各页顶栏据此在右侧避让，避免被三键遮挡。
 */

import { window } from '@kit.ArkUI';
import { BusinessError } from '@kit.BasicServicesKit';
import { AppState } from './AppState';
import { hilog } from '@kit.PerformanceAnalysisKit';

const DOMAIN = 0xD001;
const TAG = 'ZLA';

export class WindowService {
  private static win: window.Window | null = null;

  /** 在 EntryAbility.onWindowStageCreate 的 loadContent 成功回调里调用。 */
  static setup(windowStage: window.WindowStage): void {
    try {
      const win: window.Window = windowStage.getMainWindowSync();
      WindowService.win = win;

      // 隐藏系统标题栏的图标与应用名，仅保留右上角三键区，内容延伸至顶部
      win.setWindowDecorVisible(false);
      try { win.setWindowDecorHeight(48); } catch (e) {
        hilog.warn(DOMAIN, TAG, 'setWindowDecorHeight unsupported: %{public}s', String(e));
      }
      try { win.setDecorButtonStyle({ buttonIconSize: 20 }); } catch (e) {
        hilog.warn(DOMAIN, TAG, 'setDecorButtonStyle unsupported: %{public}s', String(e));
      }

      WindowService.applyRect(win.getTitleButtonRect());
      win.on('windowTitleButtonRectChange', (rect: window.TitleButtonRect) => {
        WindowService.applyRect(rect);
      });
      hilog.info(DOMAIN, TAG, 'custom caption ready, decor hidden');
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'WindowService.setup failed: %{public}s', String(e));
    }
  }

  private static applyRect(rect: window.TitleButtonRect): void {
    const s = AppState.get();
    s.captionBtnWidth = rect.width;
    s.captionBtnHeight = rect.height;
  }

  /** 自定义标题栏拖拽：在顶栏 onTouch 回调里调用。 */
  static startDrag(event: TouchEvent): void {
    if (event.type === TouchType.Down && WindowService.win) {
      WindowService.win.startMoving().catch((err: BusinessError) => {
        hilog.warn(DOMAIN, TAG, 'startMoving failed: code=%{public}d', err.code);
      });
    }
  }
}
