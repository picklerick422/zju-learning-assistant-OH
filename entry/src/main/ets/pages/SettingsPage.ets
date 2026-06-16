import { AppState } from '../services/AppState';
import { SettingsService } from '../services/SettingsService';
import { CredentialService } from '../services/CredentialService';
import { NativeBridge } from '../services/NativeBridge';
import { ExportService } from '../services/ExportService';
import { WindowService } from '../services/WindowService';
import { ThemeService } from '../services/ThemeService';
import { AppConfig } from '../model/Types';
import { common } from '@kit.AbilityKit';
import { fileUri } from '@kit.CoreFileKit';
import { promptAction } from '@kit.ArkUI';

@ComponentV2
export struct SettingsPage {
  @Param pathStack: NavPathStack = new NavPathStack();
  @Local state: AppState = AppState.get();
  @Local shown: boolean = false;

  private ctx(): common.UIAbilityContext {
    return getContext(this) as common.UIAbilityContext;
  }
  get cfg(): AppConfig | null {
    return this.state.config;
  }

  async persist(): Promise<void> {
    if (this.cfg) {
      await SettingsService.save(this.cfg);
    }
  }

  /** 当前导出目标的展示文案。 */
  exportTargetLabel(): string {
    const uri = this.cfg?.export_uri ?? '';
    if (uri.length > 0) {
      return new fileUri.FileUri(uri).path;
    }
    return '系统「下载」/ 浙大学习助手';
  }

  /** 选择任意导出文件夹，并持久化授权。 */
  async chooseExportFolder(): Promise<void> {
    if (!this.cfg) { return; }
    const uri = await ExportService.pickExportFolder(this.ctx());
    if (!uri) { return; }
    this.cfg.export_uri = uri;
    await this.persist();
    promptAction.showToast({ message: '导出文件夹已设置' });
  }

  /** 恢复默认：导出到系统「下载」目录。 */
  async useDefaultExport(): Promise<void> {
    if (!this.cfg) { return; }
    this.cfg.export_uri = '';
    await this.persist();
    promptAction.showToast({ message: '已恢复默认「下载」目录' });
  }

  setTheme(t: string): void {
    if (!this.cfg) { return; }
    this.cfg.theme = t;
    ThemeService.apply(this.ctx(), t);
    this.persist();
  }

  async logout(): Promise<void> {
    await NativeBridge.logout();
    CredentialService.remove();
    this.state.isLoggedIn = false;
    this.state.username = '';
    this.state.courses = [];
    this.pathStack.pop(false);
  }

  @Builder
  groupTitle(t: string) {
    Text(t)
      .fontSize(13).fontColor($r('app.color.text_secondary'))
      .margin({ left: 4, top: 18, bottom: 8 })
  }

  @Builder
  rowToggle(label: string, value: boolean, onChange: (v: boolean) => void) {
    Row() {
      Text(label).fontSize(15).fontColor($r('app.color.text_primary')).layoutWeight(1)
      Toggle({ type: ToggleType.Switch, isOn: value })
        .selectedColor($r('app.color.brand'))
        .onChange(onChange)
    }
    .width('100%').padding({ left: 16, right: 16, top: 14, bottom: 14 })
  }

  @Builder
  divider() {
    Divider().color($r('app.color.divider')).margin({ left: 16, right: 16 })
  }

  @Builder
  themeSeg(label: string, value: string) {
    Text(label)
      .fontSize(13)
      .fontWeight((this.cfg?.theme ?? 'system') === value ? FontWeight.Bold : FontWeight.Normal)
      .fontColor((this.cfg?.theme ?? 'system') === value ? $r('app.color.on_brand') : $r('app.color.text_secondary'))
      .textAlign(TextAlign.Center).layoutWeight(1).height(30).borderRadius(8)
      .backgroundColor((this.cfg?.theme ?? 'system') === value ? $r('app.color.brand') : Color.Transparent)
      .animation({ duration: 220, curve: Curve.EaseOut })
      .onClick(() => { this.setTheme(value); })
  }

  @Builder
  themeRow() {
    Row() {
      Column({ space: 3 }) {
        Text('深浅模式').fontSize(15).fontColor($r('app.color.text_primary'))
        Text('跟随系统或手动指定').fontSize(12).fontColor($r('app.color.text_secondary'))
      }.alignItems(HorizontalAlign.Start).layoutWeight(1)
      Row({ space: 2 }) {
        this.themeSeg('跟随系统', 'system')
        this.themeSeg('浅色', 'light')
        this.themeSeg('深色', 'dark')
      }
      .width(220).padding(3).borderRadius(10)
      .backgroundColor($r('app.color.bg'))
    }
    .width('100%').padding({ left: 16, right: 16, top: 12, bottom: 12 })
  }

  @Builder
  topBar() {
    Row() {
      Column({ space: 2 }) {
        Text('设置').fontSize(19).fontWeight(FontWeight.Bold).fontColor($r('app.color.text_primary'))
        Text('下载偏好 · 账户 · 关于').fontSize(12).fontColor($r('app.color.text_secondary'))
      }
      .alignItems(HorizontalAlign.Start).layoutWeight(1).height('100%')
      .justifyContent(FlexAlign.Center)
      .onTouch((e: TouchEvent) => { WindowService.startDrag(e); })
    }
    .width('100%').height(56)
    .padding({ left: 28, right: 28 + this.state.captionBtnWidth })
    .backgroundColor($r('app.color.topbar_bg'))
    .border({ width: { bottom: 1 }, color: $r('app.color.divider') })
  }

  build() {
    Column() {
      this.topBar()
      Scroll() {
      Column() {
        // 账户
        this.groupTitle('账户')
        Column() {
          Row({ space: 12 }) {
            Text(this.state.username.slice(0, 1))
              .fontSize(18).fontColor($r('app.color.on_brand'))
              .width(44).height(44).borderRadius(22)
              .backgroundColor($r('app.color.brand')).textAlign(TextAlign.Center)
            Column({ space: 2 }) {
              Text(this.state.username).fontSize(16).fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.text_primary'))
              Text('浙江大学统一身份').fontSize(12).fontColor($r('app.color.text_secondary'))
            }.alignItems(HorizontalAlign.Start).layoutWeight(1)
            Button() { Text('退出').fontSize(13).fontColor($r('app.color.danger')) }
              .backgroundColor(Color.Transparent).height(34)
              .borderWidth(1).borderColor($r('app.color.divider')).borderRadius(8)
              .padding({ left: 14, right: 14 })
              .onClick(() => { this.logout(); })
          }
          .width('100%').padding(16)
        }
        .width('100%').borderRadius(14).backgroundColor($r('app.color.card'))

        // 下载
        this.groupTitle('下载')
        Column() {
          Row() {
            Column({ space: 3 }) {
              Text('保存位置').fontSize(15).fontColor($r('app.color.text_primary'))
              Text(this.exportTargetLabel())
                .fontSize(12).fontColor($r('app.color.text_secondary'))
                .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
              Text('下载完成后导出到此目录；不选则用系统「下载」文件夹')
                .fontSize(11).fontColor($r('app.color.text_tertiary'))
            }.alignItems(HorizontalAlign.Start).layoutWeight(1)
            Column({ space: 6 }) {
              Button() { Text('选择文件夹').fontSize(13).fontColor($r('app.color.brand')) }
                .backgroundColor($r('app.color.brand_soft')).height(34).borderRadius(8)
                .padding({ left: 14, right: 14 })
                .onClick(() => { this.chooseExportFolder(); })
              if ((this.cfg?.export_uri ?? '').length > 0) {
                Button() { Text('用默认').fontSize(13).fontColor($r('app.color.text_secondary')) }
                  .backgroundColor(Color.Transparent).height(30).borderRadius(8)
                  .borderWidth(1).borderColor($r('app.color.divider'))
                  .padding({ left: 14, right: 14 })
                  .onClick(() => { this.useDefaultExport(); })
              }
            }.margin({ left: 8 })
          }
          .width('100%').padding({ left: 16, right: 16, top: 14, bottom: 14 })

          this.divider()
          this.rowToggle('PPT 转 PDF', this.cfg?.to_pdf ?? true, (v: boolean) => {
            if (this.cfg) { this.cfg.to_pdf = v; this.persist(); }
          })
          this.divider()
          this.rowToggle('增量下载（跳过已下载）', this.cfg?.auto_download ?? true, (v: boolean) => {
            if (this.cfg) { this.cfg.auto_download = v; this.persist(); }
          })
          this.divider()
          Row() {
            Text(`最大并发`).fontSize(15).fontColor($r('app.color.text_primary')).layoutWeight(1)
            Text(`${this.cfg?.max_concurrent_tasks ?? 3}`)
              .fontSize(15).fontColor($r('app.color.brand')).margin({ right: 8 })
            Slider({ value: this.cfg?.max_concurrent_tasks ?? 3, min: 1, max: 8, step: 1 })
              .width('45%').blockColor($r('app.color.brand')).selectedColor($r('app.color.brand'))
              .onChange((v: number, mode: SliderChangeMode) => {
                if (!this.cfg) { return; }
                this.cfg.max_concurrent_tasks = Math.round(v);
                if (mode === SliderChangeMode.End) { this.persist(); }
              })
          }
          .width('100%').padding({ left: 16, right: 16, top: 14, bottom: 14 })
        }
        .width('100%').borderRadius(14).backgroundColor($r('app.color.card'))

        // 通用
        this.groupTitle('通用')
        Column() {
          this.themeRow()
          this.divider()
          this.rowToggle('自动登录', this.cfg?.auto_login ?? true, (v: boolean) => {
            if (this.cfg) { this.cfg.auto_login = v; this.persist(); }
          })
        }
        .width('100%').borderRadius(14).backgroundColor($r('app.color.card'))

        // 关于
        this.groupTitle('关于')
        Column({ space: 6 }) {
          Text('浙大学习助手 · v0.1.1').fontSize(14).fontColor($r('app.color.text_primary'))
          Text('移植自 PeiPei233/zju-learning-assistant (MIT)')
            .fontSize(12).fontColor($r('app.color.text_secondary'))
          Text('仅使用本人凭据 · 本地运行').fontSize(12).fontColor($r('app.color.text_tertiary'))
        }
        .width('100%').padding(16).borderRadius(14).backgroundColor($r('app.color.card'))
        .alignItems(HorizontalAlign.Start)

        Blank().height(24)
      }
      .width('100%').constraintSize({ maxWidth: 680 })
      .padding({ left: 16, right: 16, top: 8 })
      }
      .layoutWeight(1).width('100%')
      .align(Alignment.Top)
      .scrollBar(BarState.Off)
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
