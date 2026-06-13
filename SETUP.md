# 接手指南 / 验证清单（人工在 DevEco 开发机执行）

AI 已经把整套代码与配置写好（M1–M4 的代码部分）。但**编译、签名、装真机**这些需要 GUI/账号/设备的步骤，
必须由你在装了 DevEco Studio 的机器上做。下面按里程碑给出你要做的事和验收命令。

> 说明：本仓库所在的 `/mnt/linux_share/...` 是共享目录，里面没有 Rust/SDK/hdc，AI 无法在此编译或跑真机。

---

## ⚠️ 接手第一步：把工程"认领"给 DevEco（重要）

本仓库的工程配置文件（`build-profile.json5` / `*/hvigorfile.ts` / `oh-package.json5` / `module.json5` /
`AppScope/app.json5`）是 AI 按 API 24 习惯**手写**的参考版，**版本号/字段可能与你的 DevEco 不完全匹配**。
两种接法，二选一：

- **方案 A（推荐，最稳）**：用 DevEco「新建工程」(Empty Ability，2in1 设备) 生成一个标准空工程，
  然后把本仓库的这些目录覆盖进去：
  - `entry/src/main/ets/`（全部 ArkTS 代码）
  - `entry/src/main/module.json5` 里的 `deviceTypes`/`requestPermissions` 两处合并过去
  - `rust-core/`、`scripts/`、`docs/`、`CLAUDE.md`
  保留 DevEco 生成的 `build-profile.json5`/`hvigorfile.ts`/`oh-package.json5`/SDK 版本号。
- **方案 B**：直接用本仓库，在 DevEco 打开后按提示让它把 SDK 版本、签名配置补齐（`build-profile.json5`
  的 `compatibleSdkVersion`/`signingConfigs` 让它自动填）。

---

## M0 环境（一次性）
1. 安装 DevEco Studio 6.x + HarmonyOS SDK（含 native/NDK 子包）。记下
   `OHOS_NDK_HOME = .../sdk/default/openharmony/native`。
2. Rust 工具链：
   ```bash
   rustup target add aarch64-unknown-linux-ohos
   cargo install ohrs
   export OHOS_NDK_HOME=.../sdk/default/openharmony/native
   ```
3. 华为开发者账号 + 设备绑定，DevEco 自动签名（debug 证书）。
4. 确认命令行链路：`hvigorw assembleHap`、`hdc list targets`、`hdc install`、`hdc hilog` 均可用。

**验收**：真机能打开 DevEco 新建的空 ArkTS 应用。

---

## M1 FFI 最小闭环
1. **对齐 ohrs 脚手架**（关键）：临时 `ohrs init` 生成一个标准 napi-ohos 工程，
   对照它的 `Cargo.toml`（napi-ohos / napi-derive-ohos / napi-build-ohos 的确切版本与 features）、
   `build.rs`、`.cargo/config.toml`，回填到 `rust-core/`（保留本仓库的 `src/`）。详见 `rust-core/README.md`。
2. 构建并装机：
   ```bash
   ./scripts/build-rust.sh      # 宿主 cargo test + ohrs build + 拷 .so 到 entry/libs/arm64-v8a
   ./scripts/deploy.sh          # assembleHap + hdc install + hilog
   ```
3. 若 `import zla from 'libzla_core.so'`（NativeBridge.ets 顶部）解析不了，以 napi-ohos/DevEco
   prebuilt-so 文档调整导入方式；并用 ohrs 生成的 `index.d.ts` 替换 `entry/.../services/zla_core.d.ts`。

**验收**：登录页输入学号密码能调到 Rust（先验证 `login` 不 crash；`hdc hilog | grep ZLA` 看日志）。

---

## M2 Rust 核心（已移植，待验收）
代码已在 `rust-core/src/`。**先在宿主验证**（秒级，与目标平台无关）：
```bash
cd rust-core
cargo test                                                  # utils 单测
ZLA_TEST_USER=你的学号 ZLA_TEST_PWD=你的密码 cargo test -- --nocapture   # 真登录集成测试
```
再交叉编译：`ohrs build --release` 应零错误通过。

**验收**：宿主集成测试跑通 登录→拉课程→拉课件清单；`ohrs build` 通过；ArkTS 侧 login 能拿到课程 JSON。

> ⚠️ AI 无法在共享目录编译，以上 Rust 代码**尚未经过编译器检验**。首次 `cargo test` 大概率有少量
> 编译/借用错误需要修（尤其 napi 边界 `lib.rs::ffi`，要对齐 napi-ohos 真实 API）。这是预期内的。

---

## M3 凭据与配置（已写，待验收）
- `services/CredentialService.ets`（Asset Store Kit）、`services/SettingsService.ets`（Preferences）。
- 检查：`codelinter entry/`。

**验收**：勾"记住凭据"登录 → 杀进程重开 → 自动登录成功；退出登录后凭据清空。

---

## M4 UI（已写四页，待真机走查）
`pages/`：Index(导航壳) / LoginPage / MainShell(Tabs) / HomePage / DownloadsPage / SettingsPage。

**验收**：真机走一遍 登录 → 选课 → 勾课件 → 下载 → "下载"tab 看进度 → 文件落到 save_path。

---

## M5 / M6（未做）
- **M5 系统集成**：下载完成通知（Notification Kit）、用 `picker.DocumentViewPicker` 选真实用户目录
  并把 fd/URI 交给 Rust 写入（鸿蒙沙箱，需技术验证）、.ics 导出、成绩"打开时检查"。
  HomePage/SettingsPage 里已留 `TODO(M5)` 锚点。
- **M6 发布**：发布证书、`hvigorw assembleApp`、真机回归、上架或开源自签名分发。

---

## AI 已完成清单
- [x] 仓库骨架、`CLAUDE.md`、`docs/api-notes.md`（依赖审计 + 浙大接口规格）、上游只读快照
- [x] `rust-core/` 全量移植（登录/学在浙大/智云/教务网/下载器 + NAPI 导出 + 宿主测试），去 Tauri、全 rustls
- [x] HarmonyOS 工程配置（2in1 + INTERNET 权限）
- [x] ArkTS：NativeBridge / Credential / Settings / AppState / DownloadManager + 四个页面（V2 状态管理）
- [x] `scripts/build-rust.sh`、`scripts/deploy.sh`

## 待你做（需开发机/账号/设备）
- [ ] M0 环境 + 对齐 ohrs 脚手架与 DevEco 工程配置
- [ ] 首次 `cargo test` / `ohrs build`，修编译错误（预期少量，尤其 napi 边界）
- [ ] 真机 M1→M4 验收
- [ ] M5 系统集成、M6 发布
