/**
 * ThemeService —— 深浅色模式切换。
 *
 * 文档依据（@kit.AbilityKit，API 24）：
 *  - applicationContext.setColorMode(colorMode: ConfigurationConstant.ColorMode): void
 *  - ColorMode: COLOR_MODE_NOT_SET(跟随系统) | COLOR_MODE_LIGHT | COLOR_MODE_DARK
 *
 * 主题持久化在 AppConfig.theme（'system'|'light'|'dark'），启动时与切换时各 apply 一次。
 */

import { ConfigurationConstant, common } from '@kit.AbilityKit';

export class ThemeService {
  static modeOf(theme: string): ConfigurationConstant.ColorMode {
    if (theme === 'light') {
      return ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT;
    }
    if (theme === 'dark') {
      return ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
    }
    return ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET;
  }

  static apply(ctx: common.UIAbilityContext, theme: string): void {
    ctx.getApplicationContext().setColorMode(ThemeService.modeOf(theme));
  }
}
