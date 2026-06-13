import { AppState } from '../services/AppState';
import { CredentialService } from '../services/CredentialService';
import { NativeBridge } from '../services/NativeBridge';
import { WindowService } from '../services/WindowService';
import { LoginPage } from './LoginPage';
import { MainShell } from './MainShell';
import { hilog } from '@kit.PerformanceAnalysisKit';

const DOMAIN = 0xD001;
const TAG = 'ZLA';

@Entry
@ComponentV2
struct Index {
  pathStack: NavPathStack = new NavPathStack();
  @Local state: AppState = AppState.get();
  // 自动登录进行中 → 显示启动页，避免先闪一下登录页
  @Local autoLoggingIn: boolean = false;

  aboutToAppear(): void {
    this.tryAutoLogin();
  }

  async tryAutoLogin(): Promise<void> {
    const cfg = this.state.config;
    if (!cfg || !cfg.auto_login) {
      hilog.info(DOMAIN, TAG, 'auto-login skipped: cfg=%{public}s auto_login=%{public}s',
        String(cfg !== null), String(cfg?.auto_login));
      return;
    }
    const cred = CredentialService.load();
    if (!cred || cred.username.length === 0 || cred.password.length === 0) {
      hilog.info(DOMAIN, TAG, 'auto-login skipped: no stored credential');
      return;
    }
    this.autoLoggingIn = true;
    hilog.info(DOMAIN, TAG, 'auto-login start, user=%{public}s', cred.username);
    try {
      await NativeBridge.login(cred.username, cred.password);
      this.state.isLoggedIn = true;
      this.state.username = cred.username;
      hilog.info(DOMAIN, TAG, 'auto-login ok, navigating to Main');
      this.pathStack.pushPathByName('Main', null, false);
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'auto-login failed: %{public}s', String(e));
    } finally {
      this.autoLoggingIn = false;
    }
  }

  @Builder
  splash() {
    Column({ space: 16 }) {
      Column() {
        Image($r('app.media.app_icon')).width(60).height(60).borderRadius(18)
      }
      .width(96).height(96).borderRadius(28)
      .backgroundColor($r('app.color.brand_soft'))
      .justifyContent(FlexAlign.Center)

      Text('浙大学习助手')
        .fontSize(22).fontWeight(FontWeight.Bold).fontColor($r('app.color.text_primary'))
      Row({ space: 8 }) {
        LoadingProgress().width(18).height(18).color($r('app.color.brand'))
        Text('正在自动登录…').fontSize(14).fontColor($r('app.color.text_secondary'))
      }
    }
    .width('100%').height('100%')
    .justifyContent(FlexAlign.Center)
    .backgroundColor($r('app.color.bg'))
    .onTouch((e: TouchEvent) => { WindowService.startDrag(e); })
  }

  @Builder
  pageMap(name: string) {
    NavDestination() {
      if (name === 'Main') {
        MainShell({ pathStack: this.pathStack })
      }
    }
    .hideTitleBar(true)
  }

  build() {
    Navigation(this.pathStack) {
      if (this.autoLoggingIn) {
        this.splash()
      } else {
        LoginPage({
          onLoggedIn: () => {
            this.pathStack.pushPathByName('Main', null, false);
          }
        })
      }
    }
    .navDestination(this.pageMap)
    .hideTitleBar(true)
    .mode(NavigationMode.Stack)
  }
}
