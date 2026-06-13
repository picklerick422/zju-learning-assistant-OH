import { AppState } from '../services/AppState';
import { DownloadManager } from '../services/DownloadManager';
import { FileService } from '../services/FileService';
import { DownloadTask } from '../model/Types';
import { common } from '@kit.AbilityKit';
import { promptAction } from '@kit.ArkUI';

@ComponentV2
export struct DownloadsPage {
  @Local state: AppState = AppState.get();
  @Local curTab: number = 0;

  private ctx(): common.UIAbilityContext {
    return getContext(this) as common.UIAbilityContext;
  }

  isActive(t: DownloadTask): boolean {
    return t.status === 'downloading' || t.status === 'pending';
  }

  async open(task: DownloadTask): Promise<void> {
    const ok = await FileService.openFile(this.ctx(), task.filePath);
    if (!ok) {
      promptAction.showToast({ message: '无法打开，已复制路径' });
      FileService.copyText(task.filePath);
    }
  }

  @Builder
  statusPill(status: string) {
    Text(statusLabel(status))
      .fontSize(11).fontColor(statusColor(status))
      .padding({ left: 8, right: 8, top: 3, bottom: 3 })
      .borderRadius(6)
      .backgroundColor(statusBg(status))
  }

  @Builder
  actionBtn(label: string, color: ResourceColor, onTap: () => void) {
    Button() { Text(label).fontSize(13).fontColor(color) }
      .backgroundColor(Color.Transparent)
      .height(30).padding({ left: 10, right: 10 })
      .borderRadius(8)
      .borderWidth(1).borderColor($r('app.color.divider'))
      .onClick(onTap)
  }

  @Builder
  taskCard(task: DownloadTask) {
    Column({ space: 8 }) {
      Row({ space: 8 }) {
        Text(task.fileName)
          .fontSize(14).fontWeight(FontWeight.Medium).fontColor($r('app.color.text_primary'))
          .layoutWeight(1).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        this.statusPill(task.status)
      }
      .width('100%')

      Text(task.upload.course_name)
        .fontSize(12).fontColor($r('app.color.text_tertiary'))
        .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        .width('100%')

      if (this.isActive(task)) {
        Progress({ value: task.progressPercent, total: 100, type: ProgressType.Linear })
          .color($r('app.color.brand')).width('100%')
        Row() {
          Text(`${formatSize(task.downloaded)} / ${formatSize(task.total)}`)
            .fontSize(11).fontColor($r('app.color.text_secondary'))
          Blank()
          Text(`${task.progressPercent}%`).fontSize(11).fontColor($r('app.color.brand'))
        }.width('100%')
      }

      // 操作区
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
    .shadow({ radius: 8, color: '#0D000000', offsetY: 2 })
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  taskList(active: boolean) {
    if (this.state.tasks.filter((t) => this.isActive(t) === active).length === 0) {
      Column({ space: 8 }) {
        Text(active ? '⬇️' : '✅').fontSize(40)
        Text(active ? '没有进行中的下载' : '还没有完成的下载')
          .fontSize(14).fontColor($r('app.color.text_secondary'))
      }
      .width('100%').height('100%').justifyContent(FlexAlign.Center)
    } else {
      List({ space: 10 }) {
        ForEach(
          this.state.tasks.filter((t) => this.isActive(t) === active),
          (task: DownloadTask) => {
            ListItem() { this.taskCard(task) }
          },
          (task: DownloadTask) => task.id
        )
      }
      .width('100%').height('100%').padding(16).scrollBar(BarState.Off)
    }
  }

  @Builder
  subBar(title: string, on: boolean) {
    Text(title)
      .fontSize(15).fontWeight(on ? FontWeight.Bold : FontWeight.Normal)
      .fontColor(on ? $r('app.color.brand') : $r('app.color.text_secondary'))
      .height('100%').textAlign(TextAlign.Center)
  }

  build() {
    Column() {
      Tabs({ index: this.curTab }) {
        TabContent() { this.taskList(true) }.tabBar(this.subBar('进行中', this.curTab === 0))
        TabContent() { this.taskList(false) }.tabBar(this.subBar('已完成', this.curTab === 1))
      }
      .barWidth('60%').barHeight(44)
      .onChange((i: number) => { this.curTab = i; })
      .width('100%').height('100%')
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
  if (s === 'done') return '#1A16A34A';
  if (s === 'failed') return '#1AE5484D';
  if (s === 'downloading') return '#1A2667D6';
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
