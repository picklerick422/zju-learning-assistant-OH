/**
 * DownloadManager —— 批量下载调度：按 max_concurrent_tasks 控制并发，
 * 每个任务调用 NativeBridge.startDownloadUpload 并把进度写回对应 DownloadTask（驱动 UI）。
 *
 * 说明：Rust 侧 start_download_upload 的 Promise 在单文件下载**完成**时才 resolve，
 * 进度在此期间通过回调上报。因此并发控制在 ArkTS 这一层做（与原版前端控并发一致）。
 */

import { NativeBridge } from './NativeBridge';
import { AppState } from './AppState';
import { DownloadHistoryService } from './DownloadHistoryService';
import { DownloadTask, Upload, Progress } from '../model/Types';
import { hilog } from '@kit.PerformanceAnalysisKit';

const DOMAIN = 0xD001;
const TAG = 'ZLA';

export class DownloadManager {
  /** 把一批课件加入下载，控制并发。syncUpload=跳过已下载且大小匹配的文件。 */
  static async enqueue(uploads: Upload[], syncUpload: boolean, maxConcurrent: number): Promise<void> {
    const state = AppState.get();
    // 建任务视图模型
    const newTasks: DownloadTask[] = uploads.map((u) => {
      const id = `${u.id}-${u.reference_id}`;
      const task = new DownloadTask(id, u);
      return task;
    });
    // 去重后整体重赋值：移除同 id 的旧任务（含历史里的已完成记录），避免重复计数/重复展示。
    const ids = new Set<string>(newTasks.map((t) => t.id));
    const remaining = state.tasks.filter((t) => !ids.has(t.id));
    state.tasks = remaining.concat(newTasks);
    state.recount();

    const limit = Math.max(1, maxConcurrent);
    let cursor = 0;

    const worker = async (): Promise<void> => {
      while (cursor < newTasks.length) {
        const idx = cursor++;
        const task = newTasks[idx];
        await DownloadManager.runOne(task, syncUpload);
      }
    };

    const workers: Promise<void>[] = [];
    for (let i = 0; i < limit; i++) {
      workers.push(worker());
    }
    await Promise.all(workers);
  }

  private static async runOne(task: DownloadTask, syncUpload: boolean): Promise<void> {
    const state = AppState.get();
    task.status = 'downloading';
    state.recount();
    try {
      await NativeBridge.startDownloadUpload(task.id, task.upload, syncUpload, (p: Progress) => {
        task.status = p.status;
        task.fileName = p.file_name || task.fileName;
        task.downloaded = p.downloaded_size;
        task.total = p.total_size || task.total;
        task.msg = p.msg;
        state.recount();
      });
      // 若回调未把状态推到终态，兜底置 done
      if (task.status === 'downloading') {
        task.status = 'done';
      }
    } catch (e) {
      task.status = 'failed';
      task.msg = String(e);
      hilog.error(DOMAIN, TAG, 'download failed %{public}s: %{public}s', task.id, String(e));
    }
    state.recount();
    // 落盘历史（终态：done/failed），下载页重启后仍可见。
    await DownloadHistoryService.record(task);
  }

  static cancel(id: string): void {
    NativeBridge.cancelDownload(id);
  }

  /** 重试一个失败/取消的任务。 */
  static async retry(task: DownloadTask, syncUpload: boolean): Promise<void> {
    task.downloaded = 0;
    task.msg = '';
    await DownloadManager.runOne(task, syncUpload);
  }
}
