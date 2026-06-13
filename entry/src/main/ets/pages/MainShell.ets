import { HomePage } from './HomePage';
import { DownloadsPage } from './DownloadsPage';
import { SettingsPage } from './SettingsPage';
import { AppState } from '../services/AppState';

@ComponentV2
export struct MainShell {
  @Param pathStack: NavPathStack = new NavPathStack();
  @Local currentIndex: number = 0;
  @Local state: AppState = AppState.get();

  @Builder
  tabBar(title: string, index: number) {
    Column() {
      Text(title)
        .fontSize(15)
        .fontWeight(this.currentIndex === index ? FontWeight.Bold : FontWeight.Normal)
        .fontColor(this.currentIndex === index ? $r('app.color.brand') : $r('app.color.text_secondary'))
      Divider()
        .strokeWidth(3)
        .width(24)
        .color(this.currentIndex === index ? $r('app.color.brand') : Color.Transparent)
        .margin({ top: 6 })
        .borderRadius(2)
    }
    .justifyContent(FlexAlign.Center)
    .height('100%')
  }

  build() {
    Column() {
      // 顶部应用条
      Row() {
        Text('浙大学习助手')
          .fontSize(18).fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.text_primary'))
        Blank()
        if (this.state.username.length > 0) {
          Row({ space: 6 }) {
            Text(this.state.username.slice(0, 1))
              .fontSize(13).fontColor($r('app.color.on_brand'))
              .width(26).height(26)
              .borderRadius(13)
              .backgroundColor($r('app.color.brand'))
              .textAlign(TextAlign.Center)
            Text(this.state.username)
              .fontSize(13).fontColor($r('app.color.text_secondary'))
          }
        }
      }
      .width('100%').height(52)
      .padding({ left: 20, right: 20 })
      .backgroundColor($r('app.color.card'))

      Tabs({ barPosition: BarPosition.Start, index: this.currentIndex }) {
        TabContent() { HomePage() }.tabBar(this.tabBar('课程', 0))
        TabContent() { DownloadsPage() }.tabBar(this.tabBar('下载', 1))
        TabContent() { SettingsPage({ pathStack: this.pathStack }) }.tabBar(this.tabBar('设置', 2))
      }
      .vertical(false)
      .barHeight(48)
      .barMode(BarMode.Fixed)
      .onChange((index: number) => { this.currentIndex = index; })
      .layoutWeight(1)
    }
    .width('100%').height('100%')
    .backgroundColor($r('app.color.bg'))
  }
}
