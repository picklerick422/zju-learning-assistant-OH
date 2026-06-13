/**
 * libzla_core.so 的类型声明（手写版，对应 rust-core/src/lib.rs 的 #[napi] 导出）。
 *
 * ⚠️ 重要：`ohrs build` 会**自动生成**一份 index.d.ts。首次构建后，请用 ohrs 生成的版本核对/替换本文件，
 *    以它为准（铁律 #1：不凭记忆写 napi 边界）。本文件是在拿到真实产物前的占位类型，便于先写 ArkTS。
 *
 * napi-rs/ohos 默认把 Rust 的 snake_case 函数名转成 camelCase。
 * 所有 id 以 string 传递（避免大整数精度丢失，见 docs/api-notes.md §8）。
 * 返回 string 的函数其内容均为 JSON 文本，由 NativeBridge 负责 parse。
 *
 * 进度回调遵循 napi 默认（CalleeHandled）签名：(err, value)。
 */
declare module 'libzla_core.so' {
  // 会话
  export function login(username: string, password: string): Promise<void>;
  export function logout(): Promise<void>;
  export function isLogin(): Promise<boolean>;
  export function getUsername(): Promise<string>;

  // 学在浙大（返回 JSON 字符串）
  export function getCourses(): Promise<string>;
  export function getAcademicYearList(): Promise<string>;
  export function getSemesterList(): Promise<string>;
  export function getActivitiesUploads(courseId: string): Promise<string>;
  export function getHomeworkUploads(courseId: string): Promise<string>;
  export function getTodoList(): Promise<string>;
  export function getUploadsList(coursesJson: string, syncUpload: boolean, savePath: string): Promise<string>;

  // 下载
  export function startDownloadUpload(
    id: string,
    uploadJson: string,
    syncUpload: boolean,
    progress: (err: Error | null, data: string) => void
  ): Promise<void>;
  export function cancelDownload(id: string): void;

  // 智云课堂（返回 JSON 字符串）
  export function getMonthSubs(month: string): Promise<string>;
  export function getRangeSubs(start: string, end: string): Promise<string>;
  export function searchCourses(courseName: string, teacherName: string): Promise<string>;
  export function getCourseSubs(courseId: string): Promise<string>;
  export function getSubPptUrls(courseId: string, subId: string): Promise<string>;

  // 教务网
  export function getScore(): Promise<string>;
  export function checkEvaluationDone(): Promise<boolean>;

  // 本地工具
  export function imagesToPdf(imagePathsJson: string, pdfPath: string): Promise<void>;
  export function exportTodoIcs(todoListJson: string, icsPath: string): Promise<void>;
}
