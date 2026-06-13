import { AppState } from '../services/AppState';
import { CredentialService } from '../services/CredentialService';
import { NativeBridge } from '../services/NativeBridge';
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
  @Local autoLoginTried: boolean = false;

  aboutToAppear(): void {
    this.tryAutoLogin();
  }

  async tryAutoLogin(): Promise<void> {
    const cfg = this.state.config;
    if (!cfg || !cfg.auto_login) {
      this.autoLoginTried = true;
      return;
    }
    const cred = CredentialService.load();
    if (!cred || !cred.username || !cred.password) {
      this.autoLoginTried = true;
      return;
    }
    try {
      await NativeBridge.login(cred.username, cred.password);
      this.state.isLoggedIn = true;
      this.state.username = cred.username;
      this.pathStack.pushPathByName('Main', null, false);
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'auto login failed: %{public}s', String(e));
    } finally {
      this.autoLoginTried = true;
    }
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
      LoginPage({
        onLoggedIn: () => {
          this.pathStack.pushPathByName('Main', null, false);
        }
      })
    }
    .navDestination(this.pageMap)
    .hideTitleBar(true)
    .mode(NavigationMode.Stack)
  }
}
