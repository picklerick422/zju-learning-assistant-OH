/**
 * NativeBridge —— 封装对 libzla_core.so（Rust 核心）的全部调用。
 *
 * 集成方式（务必与 ohrs 实际产物对齐）：
 *  1) `./scripts/build-rust.sh` 会把 ohrs 产物 libzla_core.so 拷到 entry/libs/arm64-v8a/。
 *  2) ArkTS 通过 `import zla from 'libzla_core.so'` 加载（HarmonyOS 对 libs/ 下的 .so 走 NAPI 模块解析，
 *     模块名 = napi 注册名 = crate 名 zla_core）。
 *  3) 类型来自手写的 services/zla_core.d.ts —— 首次构建后用 ohrs 生成的 index.d.ts 核对替换。
 *
 * ⚠️ 若 DevEco 对 'libzla_core.so' 的 import 解析方式与此不同（例如要求在 oh-package.json5 里映射
 *    prebuilt so），以 napi-ohos / DevEco 官方文档为准调整本文件顶部的 import。
 *
 * 设计：所有跨 FFI 的复杂数据都是 JSON 字符串；本文件负责 parse/stringify，对上层暴露强类型。
 */

import zla from 'libzla_core.so';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { Course, Upload, RawUpload, Subject, Progress } from '../model/Types';

const DOMAIN = 0xD001;
const TAG = 'ZLA';

/** 进度回调签名（上层提供，收解析后的 Progress）。 */
export type ProgressHandler = (p: Progress) => void;

/** 把浙大原始 upload(JSON 字段 name) 映射成强类型 Upload(file_name)。course_name/path 由调用方补。 */
function toUpload(r: RawUpload): Upload {
  return {
    id: r.id,
    reference_id: r.reference_id,
    file_name: r.name,
    course_name: '',
    path: '',
    size: r.size ?? 0,
  };
}

export class NativeBridge {
  // ---------------- 会话 ----------------
  static async login(username: string, password: string): Promise<void> {
    await zla.login(username, password);
  }
  static async logout(): Promise<void> {
    await zla.logout();
  }
  static async isLogin(): Promise<boolean> {
    const v: boolean = await zla.isLogin();
    return v;
  }
  static async getUsername(): Promise<string> {
    const v: string = await zla.getUsername();
    return v;
  }

  // ---------------- 学在浙大 ----------------
  // 注意：当前 SDK 尚未"校验" libzla_core.so，ArkTS 把 zla.* 视为 any，
  // 故所有结果都显式标注类型，避免 arkts-no-any-unknown。
  static async getCourses(): Promise<Course[]> {
    const json: string = await zla.getCourses();
    return JSON.parse(json) as Course[];
  }

  static async getActivitiesUploads(courseId: number): Promise<Upload[]> {
    const json: string = await zla.getActivitiesUploads(String(courseId));
    return (JSON.parse(json) as RawUpload[]).map(toUpload);
  }

  static async getHomeworkUploads(courseId: number): Promise<Upload[]> {
    const json: string = await zla.getHomeworkUploads(String(courseId));
    return (JSON.parse(json) as RawUpload[]).map(toUpload);
  }

  /** 把课程列表展开成可下载文件清单。courses 直接来自 getCourses()。 */
  static async getUploadsList(courses: Course[], syncUpload: boolean, savePath: string): Promise<Upload[]> {
    const json: string = await zla.getUploadsList(JSON.stringify(courses), syncUpload, savePath);
    return JSON.parse(json) as Upload[];
  }

  // ---------------- 下载 ----------------
  /**
   * 下载单个课件。进度通过 onProgress 回调上报（已解析为 Progress）。
   * id 由调用方生成（建议用 upload.id + reference_id 或 UUID）。
   */
  static async startDownloadUpload(
    id: string,
    upload: Upload,
    syncUpload: boolean,
    onProgress: ProgressHandler
  ): Promise<void> {
    await zla.startDownloadUpload(
      id,
      JSON.stringify(upload),
      syncUpload,
      (err: Error | null, data: string) => {
        if (err) {
          hilog.error(DOMAIN, TAG, 'progress callback error: %{public}s', err.message);
          return;
        }
        try {
          onProgress(JSON.parse(data) as Progress);
        } catch (e) {
          hilog.error(DOMAIN, TAG, 'parse progress failed: %{public}s', String(data));
        }
      }
    );
  }

  static cancelDownload(id: string): void {
    zla.cancelDownload(id);
  }

  // ---------------- 智云课堂 ----------------
  static async getMonthSubs(month: string): Promise<Subject[]> {
    const json: string = await zla.getMonthSubs(month);
    return JSON.parse(json) as Subject[];
  }
  static async getRangeSubs(start: string, end: string): Promise<Subject[]> {
    const json: string = await zla.getRangeSubs(start, end);
    return JSON.parse(json) as Subject[];
  }
  static async getCourseSubs(courseId: number): Promise<Subject[]> {
    const json: string = await zla.getCourseSubs(String(courseId));
    return JSON.parse(json) as Subject[];
  }
  static async getSubPptUrls(courseId: number, subId: number): Promise<string[]> {
    const json: string = await zla.getSubPptUrls(String(courseId), String(subId));
    return JSON.parse(json) as string[];
  }

  // ---------------- 本地工具 ----------------
  static async imagesToPdf(imagePaths: string[], pdfPath: string): Promise<void> {
    await zla.imagesToPdf(JSON.stringify(imagePaths), pdfPath);
  }
}
