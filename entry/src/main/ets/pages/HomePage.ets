import { AppState } from '../services/AppState';
import { NativeBridge } from '../services/NativeBridge';
import { DownloadManager } from '../services/DownloadManager';
import { WindowService } from '../services/WindowService';
import { FileService } from '../services/FileService';
import { ExportService } from '../services/ExportService';
import { SettingsService } from '../services/SettingsService';
import { EmptyState } from '../components/EmptyState';
import { Course, Upload } from '../model/Types';
import { common } from '@kit.AbilityKit';
import { promptAction } from '@kit.ArkUI';
import { hilog } from '@kit.PerformanceAnalysisKit';

const DOMAIN = 0xD001;
const TAG = 'ZLA';

@ComponentV2
export struct HomePage {
  @Local state: AppState = AppState.get();
  @Local loadingCourses: boolean = false;
  @Local selectedCourse: Course | null = null;
  @Local uploads: Upload[] = [];
  @Local checked: boolean[] = [];
  @Local loadingUploads: boolean = false;
  @Local keyword: string = '';
  @Local hoverCourseId: number = -1;
  @Local hoverFileIndex: number = -1;
  @Local shown: boolean = false;

  aboutToAppear(): void {
    this.ensureSaveDir();
    if (this.state.courses.length === 0) {
      this.loadCourses();
    }
  }

  private ctx(): common.UIAbilityContext {
    return getContext(this) as common.UIAbilityContext;
  }

  /** 下载一律落到沙箱（永不 EPERM）；用户可见目录由 ExportService 在完成后导出。 */
  private async ensureSaveDir(): Promise<void> {
    const cfg = this.state.config;
    if (!cfg) { return; }
    const dir = FileService.sandboxDownloadDir(this.ctx());
    if (dir !== cfg.save_path) {
      cfg.save_path = dir;
      await SettingsService.save(cfg);
    }
  }

  async loadCourses(): Promise<void> {
    this.loadingCourses = true;
    try {
      this.state.courses = await NativeBridge.getCourses();
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'getCourses failed: %{public}s', String(e));
      promptAction.showToast({ message: `加载课程失败：${e}` });
    } finally {
      this.loadingCourses = false;
    }
  }

  async selectCourse(course: Course): Promise<void> {
    // 选中态由课程项的 .animation() 缓动
    this.selectedCourse = course;
    this.uploads = [];
    this.checked = [];
    this.loadingUploads = true;
    try {
      const acts = await NativeBridge.getActivitiesUploads(course.id);
      const hws = await NativeBridge.getHomeworkUploads(course.id);
      const all = acts.concat(hws);
      const dir = `${this.state.config?.save_path ?? ''}/${course.name.replace(/\//g, '-')}`;
      for (const u of all) {
        u.course_name = course.name;
        u.path = dir;
      }
      this.uploads = all;
      this.checked = this.uploads.map(() => false);
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'getUploads failed: %{public}s', String(e));
      promptAction.showToast({ message: `加载课件失败：${e}` });
    } finally {
      this.loadingUploads = false;
    }
  }

  get filteredCourses(): Course[] {
    if (this.keyword.length === 0) return this.state.courses;
    const k = this.keyword.toLowerCase();
    return this.state.courses.filter((c) => c.name.toLowerCase().includes(k));
  }

  get selectedCount(): number {
    return this.checked.filter((c) => c).length;
  }
  get allSelected(): boolean {
    return this.uploads.length > 0 && this.checked.every((c) => c);
  }

  toggleAll(v: boolean): void {
    this.checked = this.uploads.map(() => v);
  }

  async downloadSelected(): Promise<void> {
    const cfg = this.state.config;
    if (!cfg) return;
    const picked: Upload[] = [];
    for (let i = 0; i < this.uploads.length; i++) {
      if (this.checked[i]) picked.push(this.uploads[i]);
    }
    if (picked.length === 0) {
      promptAction.showToast({ message: '请先选择课件' });
      return;
    }
    // 下载一律落沙箱：拼好该课程的沙箱目录，作为各文件的写入位置。
    const sandboxBase = FileService.sandboxDownloadDir(this.ctx());
    if (sandboxBase !== cfg.save_path) {
      cfg.save_path = sandboxBase;
      await SettingsService.save(cfg);
    }
    const courseDirName = this.selectedCourse ? this.selectedCourse.name.replace(/\//g, '-') : '';
    const sandboxCourseDir = `${sandboxBase}/${courseDirName}`;
    for (const u of picked) {
      u.path = sandboxCourseDir;
    }

    promptAction.showToast({ message: `已加入下载：${picked.length} 个文件` });
    await DownloadManager.enqueue(picked, true, cfg.max_concurrent_tasks);
    this.toggleAll(false);

    // 下载完成后，把这门课的目录导出到用户可见位置（所选文件夹 / 默认「下载」）。
    if (courseDirName.length > 0) {
      const display = await ExportService.exportCourse(
        this.ctx(), sandboxCourseDir, courseDirName, cfg.export_uri);
      promptAction.showToast({
        message: display ? `已保存到：${display}` : '已下载到应用目录（未导出到所选文件夹）',
      });
    }
  }

  // ---------- 左侧课程栏 ----------
  @Builder
  courseList() {
    Column() {
      Row() {
        Text('课程').fontSize(18).fontWeight(FontWeight.Bold).fontColor($r('app.color.text_primary'))
          .layoutWeight(1).height('100%')
          .onTouch((e: TouchEvent) => { WindowService.startDrag(e); })
        Text(`${this.state.courses.length}`).fontSize(13).fontColor($r('app.color.text_tertiary'))
        Button() { Text('刷新').fontSize(13).fontColor($r('app.color.brand')) }
          .backgroundColor(Color.Transparent).height(32).margin({ left: 4 })
          .onClick(() => { this.loadCourses(); })
      }
      .width('100%').height(56).padding({ left: 16, right: 12 })
      .border({ width: { bottom: 1 }, color: $r('app.color.divider') })

      Search({ value: this.keyword, placeholder: '搜索课程' })
        .onChange((v: string) => { this.keyword = v; })
        .height(38).margin({ left: 12, right: 12, top: 10, bottom: 8 })
        .backgroundColor($r('app.color.bg'))

      if (this.loadingCourses) {
        Column() { LoadingProgress().width(36).height(36) }
          .width('100%').layoutWeight(1).justifyContent(FlexAlign.Center)
      } else {
        List({ space: 6 }) {
          ForEach(this.filteredCourses, (course: Course) => {
            ListItem() {
              Row({ space: 10 }) {
                Text(course.name.slice(0, 1))
                  .fontSize(16).fontWeight(FontWeight.Medium).fontColor('#FFFFFF')
                  .width(38).height(38).borderRadius(10)
                  .backgroundColor(courseColor(course.name))
                  .textAlign(TextAlign.Center)
                Column({ space: 2 }) {
                  Text(course.name)
                    .fontSize(14).fontWeight(FontWeight.Medium)
                    .fontColor($r('app.color.text_primary'))
                    .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
                  if (course.instructors && course.instructors.length > 0) {
                    Text(course.instructors[0].name)
                      .fontSize(12).fontColor($r('app.color.text_secondary'))
                      .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
                  }
                }
                .alignItems(HorizontalAlign.Start).layoutWeight(1)
              }
              .width('100%').padding(10)
              .borderRadius(12)
              .backgroundColor(this.selectedCourse?.id === course.id
                ? $r('app.color.brand_soft')
                : (this.hoverCourseId === course.id ? $r('app.color.card_hover') : $r('app.color.card')))
              .border({
                width: { left: this.selectedCourse?.id === course.id ? 3 : 0 },
                color: $r('app.color.brand')
              })
              .scale({
                x: this.hoverCourseId === course.id ? 1.015 : 1,
                y: this.hoverCourseId === course.id ? 1.015 : 1
              })
              .animation({ duration: 180, curve: Curve.EaseOut })
              .onHover((isHover: boolean) => {
                if (isHover) { this.hoverCourseId = course.id; }
                else if (this.hoverCourseId === course.id) { this.hoverCourseId = -1; }
              })
            }
            .onClick(() => { this.selectCourse(course); })
          }, (course: Course) => String(course.id))
        }
        .layoutWeight(1).width('100%').padding({ left: 12, right: 12 })
        .scrollBar(BarState.Off)
      }
    }
    .width('34%').height('100%')
    .backgroundColor($r('app.color.card'))
    .border({ width: { right: 1 }, color: $r('app.color.divider') })
  }

  // ---------- 右侧文件栏 ----------
  @Builder
  fileHeader() {
    Row() {
      Column({ space: 2 }) {
        Text(this.selectedCourse ? this.selectedCourse.name : '课件')
          .fontSize(18).fontWeight(FontWeight.Bold).fontColor($r('app.color.text_primary'))
          .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        if (this.uploads.length > 0) {
          Text(`${this.uploads.length} 个文件 · 已选 ${this.selectedCount}`)
            .fontSize(12).fontColor($r('app.color.text_secondary'))
        }
      }
      .alignItems(HorizontalAlign.Start).layoutWeight(1).height('100%')
      .justifyContent(FlexAlign.Center)
      .onTouch((e: TouchEvent) => { WindowService.startDrag(e); })

      if (this.uploads.length > 0) {
        Row({ space: 4 }) {
          Checkbox().select(this.allSelected).selectedColor($r('app.color.brand'))
            .onChange((v: boolean) => { this.toggleAll(v); })
          Text('全选').fontSize(13).fontColor($r('app.color.text_secondary'))
        }
        .margin({ right: 12 })

        Button() {
          Text(this.selectedCount > 0 ? `下载 (${this.selectedCount})` : '下载选中')
            .fontSize(14).fontColor($r('app.color.on_brand'))
        }
        .enabled(this.selectedCount > 0)
        .opacity(this.selectedCount > 0 ? 1 : 0.5)
        .height(36).padding({ left: 16, right: 16 })
        .borderRadius(10)
        .backgroundColor($r('app.color.brand'))
        .onClick(() => { this.downloadSelected(); })
      }
    }
    .width('100%').height(56).padding({ left: 24, right: 24 + this.state.captionBtnWidth })
    .backgroundColor($r('app.color.topbar_bg'))
    .border({ width: { bottom: 1 }, color: $r('app.color.divider') })
  }

  @Builder
  fileList() {
    Column() {
      this.fileHeader()
      if (this.loadingUploads) {
        Column() { LoadingProgress().width(36).height(36) }
          .width('100%').layoutWeight(1).justifyContent(FlexAlign.Center)
      } else if (this.uploads.length === 0) {
        Column() {
          EmptyState({
            title: this.selectedCourse ? '该课程暂无课件' : '从左侧选择一门课程',
            subtitle: this.selectedCourse ? '换一门课程看看吧' : '查看课件并批量下载'
          })
        }
        .width('100%').layoutWeight(1).justifyContent(FlexAlign.Center)
      } else {
        List({ space: 8 }) {
          ForEach(this.uploads, (upload: Upload, index: number) => {
            ListItem() {
              Row({ space: 12 }) {
                Text(extLabel(upload.file_name))
                  .fontSize(11).fontWeight(FontWeight.Bold)
                  .fontColor($r('app.color.on_brand'))
                  .width(40).height(40).borderRadius(10)
                  .backgroundColor(extColor(upload.file_name))
                  .textAlign(TextAlign.Center)
                Column({ space: 3 }) {
                  Text(upload.file_name)
                    .fontSize(14).fontColor($r('app.color.text_primary'))
                    .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
                  Text(formatSize(upload.size))
                    .fontSize(12).fontColor($r('app.color.text_tertiary'))
                }
                .alignItems(HorizontalAlign.Start).layoutWeight(1)
                Checkbox().select(this.checked[index]).selectedColor($r('app.color.brand'))
                  .onChange((v: boolean) => {
                    const next = this.checked.slice();
                    next[index] = v;
                    this.checked = next;
                  })
              }
              .width('100%').padding(12)
              .borderRadius(12)
              .backgroundColor(this.checked[index]
                ? $r('app.color.brand_soft')
                : (this.hoverFileIndex === index ? $r('app.color.card_hover') : $r('app.color.card')))
              .animation({ duration: 160, curve: Curve.EaseOut })
              .onHover((isHover: boolean) => {
                if (isHover) { this.hoverFileIndex = index; }
                else if (this.hoverFileIndex === index) { this.hoverFileIndex = -1; }
              })
            }
            .onClick(() => {
              const next = this.checked.slice();
              next[index] = !next[index];
              this.checked = next;
            })
          }, (upload: Upload) => `${upload.id}-${upload.reference_id}`)
        }
        .layoutWeight(1).width('100%').padding({ left: 16, right: 16, bottom: 16 })
        .scrollBar(BarState.Off)
      }
    }
    .layoutWeight(1).height('100%')
  }

  build() {
    Row() {
      this.courseList()
      this.fileList()
    }
    .width('100%').height('100%')
    .backgroundColor($r('app.color.bg'))
    .opacity(this.shown ? 1 : 0)
    .translate({ y: this.shown ? 0 : 14 })
    .onAppear(() => {
      animateTo({ duration: 360, curve: Curve.EaseOut }, () => { this.shown = true; });
    })
  }
}

/** 课程图标背景色：按课程名哈希到一组协调的多彩色，稳定不闪烁、深浅色下白字均可读。 */
function courseColor(seed: string): string {
  const palette: string[] = [
    '#3B6FB0', '#2E8B82', '#4C8C3F', '#B5852E', '#C2693B',
    '#B0473F', '#7B5EA8', '#A8497F', '#3A7CA5', '#5E7A2E'
  ];
  let h = 0;
  for (let i = 0; i < seed.length; i++) {
    h = (h * 31 + seed.charCodeAt(i)) % 1000000;
  }
  return palette[h % palette.length];
}

function formatSize(bytes: number): string {
  if (bytes <= 0) return '未知大小';
  const units = ['B', 'KB', 'MB', 'GB'];
  let i = 0;
  let v = bytes;
  while (v >= 1024 && i < units.length - 1) { v /= 1024; i++; }
  return `${v.toFixed(i === 0 ? 0 : 1)} ${units[i]}`;
}

function extOf(name: string): string {
  const dot = name.lastIndexOf('.');
  return dot >= 0 ? name.slice(dot + 1).toLowerCase() : '';
}
function extLabel(name: string): string {
  const e = extOf(name);
  return e.length > 0 ? e.slice(0, 4).toUpperCase() : 'FILE';
}
function extColor(name: string): ResourceColor {
  const e = extOf(name);
  if (e === 'pdf') return '#E5484D';
  if (e === 'doc' || e === 'docx') return '#2667D6';
  if (e === 'ppt' || e === 'pptx') return '#D98A00';
  if (e === 'xls' || e === 'xlsx') return '#16A34A';
  if (e === 'zip' || e === 'rar' || e === '7z') return '#8957E5';
  if (e === 'mp4' || e === 'avi' || e === 'mov') return '#0E7490';
  return '#80858F';
}
