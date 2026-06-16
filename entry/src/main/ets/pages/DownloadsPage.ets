import { AppState } from '../services/AppState';
import { DownloadManager } from '../services/DownloadManager';
import { FileService } from '../services/FileService';
import { WindowService } from '../services/WindowService';
import { EmptyState } from '../components/EmptyState';
import { DownloadTask } from '../model/Types';
import { common } from '@kit.AbilityKit';
import { promptAction } from '@kit.ArkUI';

@ComponentV2
export struct DownloadsPage {
  @Local state: AppState = AppState.get();
  // 0 = 进行中, 1 = 已完成
  @Local seg: number = 0;
  @Local shown: boolean = false;

  private ctx(): common.UIAbilityContext {
    return getContext(this) as common.UIAbilityContext;
  }

  isActive(t: DownloadTask): boolean {
    return t.status === 'downloading' || t.status === 'pending';
  }

  // 计数读 AppState 上的原始 @Trace（state.activeCount / state.doneCount，由 recount() 维护）。
  // 这些原始数值在顶栏被读取 → 状态一变就触发本组件重渲染 → 下面的 shownTasks 也随之重算。
  get shownTasks(): DownloadTask[] {
    const wantActive = this.seg === 0;
    return this.state.tasks.filter((t) => this.isActive(t) === wantActive);
  }

  async open(task: DownloadTask): Promise<void> {
    const ok = await FileService.openFile(this.ctx(), task.filePath);
    if (!ok) {
      promptAction.showToast({ message: '无法打开，已复制路径' });
      FileService.copyText(task.filePath);
    }
  }

  // ---------- 顶栏：标题 + 分段切换 ----------
  @Builder
  segButton(label: string, i: number) {
    // 计数直接在本 @Builder 内读 state 的原始 @Trace（不走传值参数，避免 @Builder 参数陈旧）。
    Row({ space: 6 }) {
      Text(label)
        .fontSize(14)
        .fontWeight(this.seg === i ? FontWeight.Bold : FontWeight.Medium)
        .fontColor(this.seg === i ? $r('app.color.on_brand') : $r('app.color.text_secondary'))
      Text(`${i === 0 ? this.state.activeCount : this.state.doneCount}`)
        .fontSize(12)
        .fontColor(this.seg === i ? $r('app.color.on_brand') : $r('app.color.text_tertiary'))
        .padding({ left: 6, right: 6, top: 1, bottom: 1 })
        .borderRadius(8)
        .backgroundColor(this.seg === i ? '#33FFFFFF' : $r('app.color.bg'))
    }
    .height(32).padding({ left: 14, right: 12 })
    .borderRadius(9)
    .backgroundColor(this.seg === i ? $r('app.color.brand') : Color.Transparent)
    .animation({ duration: 220, curve: Curve.EaseOut })
    .onClick(() => { this.seg = i; })
  }

  @Builder
  topBar() {
    Row() {
      // 标题区兼作窗口拖拽热区（自定义标题栏）
      Column({ space: 2 }) {
        Text('下载管理')
          .fontSize(19).fontWeight(FontWeight.Bold).fontColor($r('app.color.text_primary'))
        Text(`${this.state.activeCount} 个进行中 · ${this.state.doneCount} 个已完成`)
          .fontSize(12).fontColor($r('app.color.text_secondary'))
      }
      .alignItems(HorizontalAlign.Start).layoutWeight(1).height('100%')
      .justifyContent(FlexAlign.Center)
      .onTouch((e: TouchEvent) => { WindowService.startDrag(e); })

      // 分段控件
      Row({ space: 4 }) {
        this.segButton('进行中', 0)
        this.segButton('已完成', 1)
      }
      .padding(4).borderRadius(12)
      .backgroundColor($r('app.color.card'))
      .border({ width: 1, color: $r('app.color.divider') })
      .animation({ duration: 220, curve: Curve.EaseOut })
    }
    .width('100%').height(56)
    .padding({ left: 28, right: 28 + this.state.captionBtnWidth })
    .backgroundColor($r('app.color.topbar_bg'))
    .border({ width: { bottom: 1 }, color: $r('app.color.divider') })
  }

  // ---------- 任务卡 ----------
  @Builder
  statusPill(status: string) {
    Text(statusLabel(status))
      .fontSize(11).fontWeight(FontWeight.Medium).fontColor(statusColor(status))
      .padding({ left: 9, right: 9, top: 3, bottom: 3 })
      .borderRadius(7)
      .backgroundColor(statusBg(status))
  }

  @Builder
  actionBtn(label: string, color: ResourceColor, onTap: () => void) {
    Button() { Text(label).fontSize(13).fontColor(color) }
      .backgroundColor(Color.Transparent)
      .height(30).padding({ left: 12, right: 12 })
      .borderRadius(8)
      .borderWidth(1).borderColor($r('app.color.divider'))
      .onClick(onTap)
  }

  @Builder
  taskCard(task: DownloadTask) {
    Column({ space: 10 }) {
      Row({ space: 12 }) {
        Text(extLabel(task.fileName))
          .fontSize(11).fontWeight(FontWeight.Bold).fontColor($r('app.color.on_brand'))
          .width(40).height(40).borderRadius(11)
          .backgroundColor(extColor(task.fileName)).textAlign(TextAlign.Center)
        Column({ space: 3 }) {
          Text(task.fileName)
            .fontSize(14).fontWeight(FontWeight.Medium).fontColor($r('app.color.text_primary'))
            .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(task.upload.course_name)
            .fontSize(12).fontColor($r('app.color.text_tertiary'))
            .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        }.alignItems(HorizontalAlign.Start).layoutWeight(1)
        this.statusPill(task.status)
      }
      .width('100%')

      if (this.isActive(task)) {
        Progress({ value: task.progressPercent, total: 100, type: ProgressType.Linear })
          .color($r('app.color.brand')).backgroundColor($r('app.color.bg')).width('100%')
        Row() {
          Text(`${formatSize(task.downloaded)} / ${formatSize(task.total)}`)
            .fontSize(11).fontColor($r('app.color.text_secondary'))
          Blank()
          Text(`${task.progressPercent}%`).fontSize(11).fontColor($r('app.color.brand'))
        }.width('100%')
      } else if (task.status === 'failed' && task.msg.length > 0) {
        Text(task.msg)
          .fontSize(11).fontColor($r('app.color.danger'))
          .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis }).width('100%')
      }

      Row({ space: 8 }) {
        Blank()
        if (this.isActive(task)) {
          this.actionBtn('取消', $r('app.color.danger'), () => { DownloadManager.cancel(task.id); })
        } else if (task.status === 'done') {
          this.actionBtn('复制路径', $r('app.color.text_secondary'), () => {
            FileService.copyText(task.filePath);
            promptAction.showToast({ message: '已复制路径' });
          })
          this.actionBtn('打开', $r('app.color.brand'), () => { this.open(task); })
        } else {
          this.actionBtn('复制路径', $r('app.color.text_secondary'), () => {
            FileService.copyText(task.filePath);
            promptAction.showToast({ message: '已复制路径' });
          })
          this.actionBtn('重试', $r('app.color.brand'), () => {
            DownloadManager.retry(task, this.state.config?.auto_download ?? true);
          })
        }
      }
      .width('100%')
    }
    .width('100%').padding(14)
    .borderRadius(14)
    .backgroundColor($r('app.color.card'))
    .border({ width: 1, color: $r('app.color.divider') })
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  emptyView() {
    Column() {
      EmptyState({
        title: this.seg === 0 ? '没有进行中的下载' : '还没有完成的下载',
        subtitle: this.seg === 0 ? '在「课程」里勾选课件即可开始下载' : '完成的文件会出现在这里'
      })
    }
    .width('100%').layoutWeight(1).justifyContent(FlexAlign.Center)
  }

  build() {
    Column() {
      this.topBar()
      Column() {
        if (this.shownTasks.length === 0) {
          this.emptyView()
        } else {
          List({ space: 10 }) {
            ForEach(this.shownTasks, (task: DownloadTask) => {
              ListItem() { this.taskCard(task) }
                .transition(TransitionEffect.OPACITY.animation({ duration: 280, curve: Curve.EaseOut })
                  .combine(TransitionEffect.translate({ y: 12 }).animation({ duration: 280, curve: Curve.EaseOut })))
            }, (task: DownloadTask) => task.id)
          }
          .layoutWeight(1).width('100%')
          .padding({ left: 28, right: 28, top: 16, bottom: 20 })
          .scrollBar(BarState.Off)
        }
      }
      .layoutWeight(1).width('100%')
      .opacity(this.shown ? 1 : 0)
      .translate({ y: this.shown ? 0 : 14 })
      .onAppear(() => {
        animateTo({ duration: 360, curve: Curve.EaseOut }, () => { this.shown = true; });
      })
    }
    .width('100%').height('100%')
    .backgroundColor($r('app.color.bg'))
  }
}

function statusLabel(s: string): string {
  if (s === 'downloading') return '下载中';
  if (s === 'done') return '已完成';
  if (s === 'failed') return '失败';
  if (s === 'canceled') return '已取消';
  return '等待中';
}
function statusColor(s: string): ResourceColor {
  if (s === 'done') return $r('app.color.success');
  if (s === 'failed') return $r('app.color.danger');
  if (s === 'downloading') return $r('app.color.brand');
  return $r('app.color.text_secondary');
}
function statusBg(s: string): ResourceColor {
  if (s === 'done') return '#1A2E7D55';
  if (s === 'failed') return '#1AC2402B';
  if (s === 'downloading') return '#1A0E4C92';
  return '#14808590';
}
function formatSize(bytes: number): string {
  if (bytes <= 0) return '0 B';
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
