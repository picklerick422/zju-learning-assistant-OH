/**
 * AppState —— 全局可观察状态（V2）。页面通过 AppState.get() 共享会话/配置/下载任务。
 * 用 @ObservedV2 + @Trace 让 UI 自动随状态刷新。
 */

import { AppConfig, Course, DownloadTask } from '../model/Types';

@ObservedV2
export class AppState {
  private static instance: AppState | null = null;
  static get(): AppState {
    if (!AppState.instance) {
      AppState.instance = new AppState();
    }
    return AppState.instance;
  }

  @Trace isLoggedIn: boolean = false;
  @Trace username: string = '';
  @Trace courses: Course[] = [];
  @Trace config: AppConfig | null = null;
  /** 所有下载任务（进行中 + 已完成），UI 按 status 分 tab 展示。 */
  @Trace tasks: DownloadTask[] = [];
  /**
   * 进行中 / 已完成计数。显式 @Trace 原始数值，由 recount() 主动维护。
   * 不用 “filter().length 的 getter”——V2 对数组元素 @Trace 的聚合追踪不可靠
   * （会出现“列表已更新但顶栏计数仍是 0”）。原始类型 @Trace 刷新最稳。
   */
  @Trace activeCount: number = 0;
  @Trace doneCount: number = 0;
  /** 自定义标题栏：右上角三键区宽度(vp)，各页顶栏据此在右侧避让。见 WindowService。 */
  @Trace captionBtnWidth: number = 0;
  @Trace captionBtnHeight: number = 0;

  findTask(id: string): DownloadTask | undefined {
    return this.tasks.find((t) => t.id === id);
  }

  /** 依据 tasks 各自 status 重算进行中/已完成计数。状态每次变化后调用。 */
  recount(): void {
    let active = 0;
    let done = 0;
    for (const t of this.tasks) {
      if (t.status === 'downloading' || t.status === 'pending') {
        active++;
      } else {
        done++;
      }
    }
    this.activeCount = active;
    this.doneCount = done;
  }
}
