import { HomePage } from './HomePage';
import { DownloadsPage } from './DownloadsPage';
import { SettingsPage } from './SettingsPage';
import { AppState } from '../services/AppState';
import { WindowService } from '../services/WindowService';

@ComponentV2
export struct MainShell {
  @Param pathStack: NavPathStack = new NavPathStack();
  @Local index: number = 0;
  @Local state: AppState = AppState.get();
  @Local hoverIndex: number = -1;
  private controller: TabsController = new TabsController();

  private go(i: number): void {
    // 侧栏高亮由 navItem 的 .animation() 缓动；内容用 changeIndex 触发滑动切换动画
    this.index = i;
    this.controller.changeIndex(i);
  }

  @Builder
  navItem(label: string, sub: string, i: number) {
    Row() {
      // 选中态左侧高亮细条（蓝）：选中时拉长，未选中收为 0
      Row()
        .width(3).height(this.index === i ? 26 : 0).borderRadius(2)
        .backgroundColor($r('app.color.sidebar_accent'))
        .animation({ duration: 240, curve: Curve.EaseOut })
      Column({ space: 2 }) {
        Text(label)
          .fontSize(15)
          .fontWeight(this.index === i ? FontWeight.Bold : FontWeight.Medium)
          .fontColor(this.index === i ? '#FFFFFF' : $r('app.color.sidebar_text'))
        Text(sub)
          .fontSize(11)
          .fontColor($r('app.color.sidebar_muted'))
      }
      .alignItems(HorizontalAlign.Start)
      .margin({ left: 14 })
    }
    .width('100%').height(56)
    .padding({ left: 8, right: 12 })
    .borderRadius(13)
    .backgroundColor(this.index === i
      ? $r('app.color.sidebar_active')
      : (this.hoverIndex === i ? '#14FFFFFF' : Color.Transparent))
    .animation({ duration: 220, curve: Curve.EaseOut })
    .onHover((isHover: boolean) => {
      if (isHover) { this.hoverIndex = i; } else if (this.hoverIndex === i) { this.hoverIndex = -1; }
    })
    .onClick(() => { this.go(i); })
  }

  @Builder
  sidebar() {
    Column() {
      // 品牌（兼作窗口拖拽热区）
      Row({ space: 12 }) {
        Image($r('app.media.app_icon'))
          .width(40).height(40).borderRadius(12)
        Column({ space: 2 }) {
          Text('浙大学习助手')
            .fontSize(16).fontWeight(FontWeight.Bold).fontColor('#FFFFFF')
          Text('求是 · 学在浙大')
            .fontSize(11).fontColor($r('app.color.sidebar_muted'))
        }.alignItems(HorizontalAlign.Start)
      }
      .width('100%').padding({ left: 4, bottom: 20 })
      .onTouch((e: TouchEvent) => { WindowService.startDrag(e); })

      Divider().color('#1AFFFFFF')

      Text('导航')
        .fontSize(11).letterSpacing(1).fontColor($r('app.color.sidebar_muted'))
        .width('100%').margin({ top: 20, bottom: 10, left: 6 })

      Column({ space: 6 }) {
        this.navItem('课程', '我的课程与课件', 0)
        this.navItem('下载', '进行中与已完成', 1)
        this.navItem('设置', '目录 · 偏好 · 账户', 2)
      }.width('100%')

      Blank()

      // 用户卡（蓝色头像 + 高对比文字，整体半透明）
      Row({ space: 10 }) {
        Text(this.state.username.length > 0 ? this.state.username.slice(0, 1).toUpperCase() : '·')
          .fontSize(16).fontWeight(FontWeight.Bold).fontColor('#0B2247')
          .width(38).height(38).borderRadius(19)
          .backgroundColor($r('app.color.sidebar_accent')).textAlign(TextAlign.Center)
        Column({ space: 3 }) {
          Text(this.state.username.length > 0 ? this.state.username : '未登录')
            .fontSize(14).fontWeight(FontWeight.Medium).fontColor('#FFFFFF')
            .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
          Row({ space: 5 }) {
            Circle({ width: 6, height: 6 }).fill($r('app.color.success'))
            Text('已登录 · 本地运行').fontSize(11).fontColor($r('app.color.sidebar_muted'))
          }
        }.alignItems(HorizontalAlign.Start).layoutWeight(1)
      }
      .width('100%').padding(10).borderRadius(14)
      .backgroundColor('#14FFFFFF')
      .border({ width: 1, color: '#1FFFFFFF' })
    }
    .width(236).height('100%')
    .padding({ left: 18, right: 18, top: 24, bottom: 18 })
    .linearGradient({
      angle: 160,
      colors: [['#103A72', 0.0], ['#0C2C57', 0.55], ['#08203F', 1.0]]
    })
  }

  build() {
    Row() {
      this.sidebar()
      Tabs({ controller: this.controller }) {
        TabContent() { HomePage() }
        TabContent() { DownloadsPage() }
        TabContent() { SettingsPage({ pathStack: this.pathStack }) }
      }
      .barHeight(0)
      .scrollable(false)
      .animationDuration(300)
      .onChange((i: number) => { this.index = i; })
      .layoutWeight(1).height('100%')
    }
    .width('100%').height('100%')
    .backgroundColor($r('app.color.bg'))
  }
}
