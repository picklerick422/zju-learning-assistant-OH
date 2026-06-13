import { AppState } from '../services/AppState';
import { NativeBridge } from '../services/NativeBridge';
import { CredentialService } from '../services/CredentialService';
import { WindowService } from '../services/WindowService';
import { promptAction } from '@kit.ArkUI';
import { hilog } from '@kit.PerformanceAnalysisKit';

const DOMAIN = 0xD001;
const TAG = 'ZLA';

@ComponentV2
export struct LoginPage {
  @Event onLoggedIn: () => void = () => {};
  @Local state: AppState = AppState.get();
  @Local username: string = '';
  @Local password: string = '';
  @Local remember: boolean = true;
  @Local loading: boolean = false;
  @Local shown: boolean = false;

  aboutToAppear(): void {
    const cred = CredentialService.load();
    if (cred) {
      this.username = cred.username;
    }
  }

  async doLogin(): Promise<void> {
    if (this.username.length === 0 || this.password.length === 0) {
      promptAction.showToast({ message: '请输入学号和密码' });
      return;
    }
    this.loading = true;
    try {
      await NativeBridge.login(this.username, this.password);
      this.state.isLoggedIn = true;
      this.state.username = this.username;
      if (this.remember) {
        CredentialService.save({ username: this.username, password: this.password });
      } else {
        CredentialService.remove();
      }
      this.password = '';
      this.onLoggedIn();
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'login failed: %{public}s', String(e));
      promptAction.showToast({ message: `登录失败：${e}` });
    } finally {
      this.loading = false;
    }
  }

  build() {
    Column() {
      // 顶部窗口拖拽热区（系统标题栏已隐藏）
      Row().width('100%').height(40)
        .onTouch((e: TouchEvent) => { WindowService.startDrag(e); })

      Stack() {
      Column({ space: 18 }) {
        // 品牌标识
        Column() {
          Image($r('app.media.app_icon'))
            .width(56).height(56)
            .borderRadius(16)
        }
        .width(88).height(88)
        .borderRadius(24)
        .backgroundColor($r('app.color.brand_soft'))
        .justifyContent(FlexAlign.Center)
        .margin({ bottom: 4 })

        Text('浙大学习助手')
          .fontSize(26).fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.text_primary'))
        Text('统一身份认证登录')
          .fontSize(14)
          .fontColor($r('app.color.text_secondary'))
          .margin({ bottom: 8 })

        TextInput({ placeholder: '学号', text: this.username })
          .onChange((v: string) => { this.username = v; })
          .width('100%').height(50).borderRadius(12)
          .backgroundColor($r('app.color.bg'))
          .padding({ left: 16, right: 16 }).fontSize(16)

        TextInput({ placeholder: '密码', text: this.password })
          .type(InputType.Password)
          .onChange((v: string) => { this.password = v; })
          .onSubmit(() => { this.doLogin(); })
          .width('100%').height(50).borderRadius(12)
          .backgroundColor($r('app.color.bg'))
          .padding({ left: 16, right: 16 }).fontSize(16)

        Row() {
          Checkbox()
            .select(this.remember)
            .selectedColor($r('app.color.brand'))
            .onChange((v: boolean) => { this.remember = v; })
          Text('记住凭据，下次自动登录')
            .fontSize(14)
            .fontColor($r('app.color.text_secondary'))
          Blank()
        }
        .width('100%')

        Button() {
          Row({ space: 8 }) {
            if (this.loading) {
              LoadingProgress().width(20).height(20).color($r('app.color.on_brand'))
            }
            Text(this.loading ? '登录中…' : '登 录')
              .fontSize(17).fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.on_brand'))
          }
        }
        .enabled(!this.loading)
        .width('100%').height(50)
        .borderRadius(12)
        .backgroundColor($r('app.color.brand'))
        .onClick(() => { this.doLogin(); })

        Text('仅使用本人凭据 · 本地运行 · 凭据加密存于系统')
          .fontSize(11)
          .fontColor($r('app.color.text_tertiary'))
          .margin({ top: 4 })
      }
      .width('100%')
      .constraintSize({ maxWidth: 380 })
      .padding(28)
      .borderRadius(24)
      .backgroundColor($r('app.color.card'))
      .shadow({ radius: 24, color: '#14000000', offsetY: 8 })
      .opacity(this.shown ? 1 : 0)
      .scale({ x: this.shown ? 1 : 0.96, y: this.shown ? 1 : 0.96 })
      .translate({ y: this.shown ? 0 : 12 })
      .onAppear(() => {
        animateTo({ duration: 420, curve: Curve.EaseOut }, () => { this.shown = true; });
      })
      }
      .width('100%').layoutWeight(1)
      .padding({ left: 24, right: 24 })
    }
    .width('100%').height('100%')
    .backgroundColor($r('app.color.bg'))
  }
}
