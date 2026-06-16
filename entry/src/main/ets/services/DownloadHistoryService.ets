/**
 * DownloadHistoryService —— 用 Preferences 持久化"已完成/失败"的下载记录。
 *
 * 背景：下载任务原本只存在内存的 AppState.tasks，重启即丢 → 下载页无历史、计数归零。
 * 这里把终态任务（done/failed/canceled）落盘，启动时载回 AppState.tasks，
 * 进行中的任务不持久化（无法跨重启续传）。
 *
 * 文档依据：@ohos.data.preferences（与 SettingsService 同套用法）。
 */

import { preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { DownloadTask, Upload } from '../model/Types';

const DOMAIN = 0xD001;
const TAG = 'ZLA';
const STORE = 'zla_settings';
const KEY = 'download_history';
const MAX_RECORDS = 200;

/** 持久化的单条下载记录（纯数据）。 */
interface HistoryRecord {
  id: string;
  fileName: string;
  courseName: string;
  path: string;
  status: string;
  total: number;
  ts: number;
}

export class DownloadHistoryService {
  private static pref: preferences.Preferences | null = null;

  static init(context: common.UIAbilityContext): void {
    DownloadHistoryService.pref = preferences.getPreferencesSync(context, { name: STORE });
  }

  private static readRaw(): HistoryRecord[] {
    if (!DownloadHistoryService.pref) { return []; }
    try {
      const raw = DownloadHistoryService.pref.getSync(KEY, '') as string;
      if (raw && raw.length > 0) {
        return JSON.parse(raw) as HistoryRecord[];
      }
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'read history failed: %{public}s', String(e));
    }
    return [];
  }

  /** 载入历史记录并重建为 DownloadTask（用于启动时填充 AppState.tasks）。 */
  static loadAll(): DownloadTask[] {
    const records = DownloadHistoryService.readRaw();
    const tasks: DownloadTask[] = [];
    for (const r of records) {
      const upload: Upload = {
        id: 0,
        reference_id: 0,
        file_name: r.fileName,
        course_name: r.courseName,
        path: r.path,
        size: r.total,
      };
      const t = new DownloadTask(r.id, upload);
      t.status = r.status;
      t.total = r.total;
      t.downloaded = r.status === 'done' ? r.total : 0;
      t.fileName = r.fileName;
      tasks.push(t);
    }
    return tasks;
  }

  /** 记录一个终态任务（done/failed/canceled）；进行中的忽略。按 id 去重，限量保存。 */
  static async record(task: DownloadTask): Promise<void> {
    if (task.status === 'downloading' || task.status === 'pending') { return; }
    if (!DownloadHistoryService.pref) { return; }
    const list = DownloadHistoryService.readRaw();
    const rec: HistoryRecord = {
      id: task.id,
      fileName: task.fileName,
      courseName: task.upload.course_name,
      path: task.upload.path,
      status: task.status,
      total: task.total,
      ts: Date.now(),
    };
    const idx = list.findIndex((x) => x.id === rec.id);
    if (idx >= 0) {
      list[idx] = rec;
    } else {
      list.push(rec);
    }
    const capped = list.length > MAX_RECORDS ? list.slice(list.length - MAX_RECORDS) : list;
    try {
      DownloadHistoryService.pref.putSync(KEY, JSON.stringify(capped));
      await DownloadHistoryService.pref.flush();
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'record history failed: %{public}s', String(e));
    }
  }

  /** 清空历史记录。 */
  static async clear(): Promise<void> {
    if (!DownloadHistoryService.pref) { return; }
    DownloadHistoryService.pref.putSync(KEY, '');
    await DownloadHistoryService.pref.flush();
  }
}
