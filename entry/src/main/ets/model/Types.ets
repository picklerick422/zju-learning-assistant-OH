/**
 * ArkTS 侧数据模型。与 Rust 的 JSON 边界一一对应（见 docs/api-notes.md §8）。
 * 课程 / 课件等是浙大接口的透传 JSON，这里只声明 UI 用到的字段。
 */

/** 学在浙大课程（courses.zju.edu.cn /api/my-courses 的子集）。id 为数值（< 2^53，安全）。 */
export interface Course {
  id: number;
  name: string;
  course_code?: string;
  academic_year_id?: number;
  semester_id?: number;
  instructors?: Instructor[];
}

export interface Instructor {
  id: number;
  name: string;
}

/** 浙大接口返回的原始课件 JSON（活动/作业里的 uploads[] 元素）。文件名字段是 name。 */
export interface RawUpload {
  id: number;
  reference_id: number;
  name: string;
  size?: number;
}

/** 可下载课件，对应 rust model::Upload（serde 序列化）。 */
export interface Upload {
  id: number;
  reference_id: number;
  file_name: string;
  course_name: string;
  path: string;
  size: number;
}

/** 下载进度事件，对应 rust model::Progress。status: downloading|done|failed|canceled */
export interface Progress {
  id: string;
  status: string;
  file_name: string;
  downloaded_size: number;
  total_size: number;
  msg: string;
}

/** 智云课堂的一节课，对应 rust model::Subject。 */
export interface Subject {
  course_id: number;
  sub_id: number;
  course_name: string;
  sub_name: string;
  lecturer_name: string;
  path: string;
  ppt_image_urls: string[];
}

/** AppConfig 的纯数据形态，仅用于 JSON 序列化/反序列化。 */
export interface AppConfigData {
  save_path: string;
  to_pdf: boolean;
  auto_download: boolean;
  max_concurrent_tasks: number;
  auto_login: boolean;
  /** 深浅色模式：'system' 跟随系统 | 'light' 浅色 | 'dark' 深色 */
  theme: string;
  /** 用户选定的导出目录 URI（fileShare 持久化授权）；空串=用默认「下载」目录。 */
  export_uri: string;
}

/**
 * 应用配置（持久化到 Preferences）。V2 可观察类——字段加 @Trace，
 * 这样设置页里改 save_path / 开关等会立即反映到 UI（修复"改了下载目录仍显示旧值"）。
 */
@ObservedV2
export class AppConfig {
  @Trace save_path: string = '';
  @Trace to_pdf: boolean = true;
  @Trace auto_download: boolean = true;
  @Trace max_concurrent_tasks: number = 3;
  @Trace auto_login: boolean = true;
  @Trace theme: string = 'system';
  @Trace export_uri: string = '';

  static create(savePath: string): AppConfig {
    const c = new AppConfig();
    c.save_path = savePath;
    return c;
  }

  static fromData(o: AppConfigData, fallbackSavePath: string): AppConfig {
    const c = new AppConfig();
    c.save_path = o.save_path && o.save_path.length > 0 ? o.save_path : fallbackSavePath;
    c.to_pdf = o.to_pdf ?? true;
    c.auto_download = o.auto_download ?? true;
    c.max_concurrent_tasks = o.max_concurrent_tasks ?? 3;
    c.auto_login = o.auto_login ?? true;
    c.theme = o.theme && o.theme.length > 0 ? o.theme : 'system';
    c.export_uri = o.export_uri ?? '';
    return c;
  }

  toData(): AppConfigData {
    return {
      save_path: this.save_path,
      to_pdf: this.to_pdf,
      auto_download: this.auto_download,
      max_concurrent_tasks: this.max_concurrent_tasks,
      auto_login: this.auto_login,
      theme: this.theme,
      export_uri: this.export_uri,
    };
  }
}

/** 下载任务的 UI 视图模型（进行中 / 已完成统一用它渲染）。 */
@ObservedV2
export class DownloadTask {
  id: string;
  @Trace status: string = 'pending';
  @Trace fileName: string;
  @Trace downloaded: number = 0;
  @Trace total: number = 0;
  @Trace msg: string = '';
  upload: Upload;

  constructor(id: string, upload: Upload) {
    this.id = id;
    this.upload = upload;
    this.fileName = upload.file_name;
    this.total = upload.size;
  }

  get progressPercent(): number {
    if (this.total <= 0) return 0;
    return Math.min(100, Math.floor((this.downloaded / this.total) * 100));
  }

  /** 落盘完整路径（目录 + 实际文件名）。 */
  get filePath(): string {
    return `${this.upload.path}/${this.fileName}`;
  }
}
