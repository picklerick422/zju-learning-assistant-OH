# ZLA-Harmony 项目说明

## 项目是什么
zju-learning-assistant 的 HarmonyOS PC（2in1）原生移植。
**ArkTS/ArkUI 重写 UI + Rust 核心编译为 .so（aarch64-ohos）经 NAPI 调用。**
原版源码在 `docs/upstream/`（**只读参考，禁止修改**）。
逆向整理的接口文档在 `docs/api-notes.md`（移植以它为准）。

目标设备：HarmonyOS 6.0 PC（ARM64，deviceType `2in1`）。

## 架构边界（铁律）
- 所有"和浙大服务器打交道"的逻辑 → **Rust**（`rust-core/`，从 `docs/upstream/src` 提取并去 Tauri 化）。
- 所有"和鸿蒙系统打交道"的逻辑 → **ArkTS**（凭据 / 通知 / 文件 / 偏好设置，`entry/`）。
- NAPI 边界尽量窄：**只传 String(JSON) 入出参 + ThreadsafeFunction 进度回调**，不传复杂对象、不传文件句柄裸指针。

## 构建与验证命令（改完代码必须跑 —— 在装了 SDK 的开发机上）
- Rust 宿主测试: `cd rust-core && cargo test`   （登录/API 与平台无关，秒级迭代）
- Rust 交叉编译: `cd rust-core && ohrs build --release`   （产物 .so + index.d.ts）
- 同步 .so 到 entry: `./scripts/build-rust.sh`
- 整包: `hvigorw assembleHap`
- 部署+日志: `./scripts/deploy.sh`    日志过滤: `hdc hilog | grep ZLA`
- ArkTS 静态检查: `codelinter entry/`

> ⚠️ 注意：本仓库的 Linux 共享目录里 **没有** Rust / ohrs / HarmonyOS SDK / hdc。
> 上述命令都要在你装了 DevEco Studio 的开发机上跑。AI 在共享目录里只能写代码、做平台无关的分析，
> **不能编译、不能部署、不能跑真机**——涉及这些的"验收"必须由人工在开发机执行。

## 硬性规则
1. 鸿蒙 ArkTS API 极易写错：任何 `@ohos.*` / `@kit.*` 的用法**必须**以
   `harmonyos-docs` skill 检索到的官方文档、或 `docs/` 下的文档摘录、或用户粘贴的官方文档为准。
   不确定就停下来问，**禁止凭训练记忆编造 API 签名**。
2. Rust 侧禁止引入 `openssl` / `native-tls`，统一 `rustls`（reqwest `default-features=false`,
   `features=["rustls-tls","cookies","json","stream"]`）。`cannot find -lssl` = 有依赖偷偷拉了 openssl，必须排查。
3. 禁止引入 `tauri` 系列依赖；事件/命令机制改为 napi 导出函数 + `ThreadsafeFunction` 回调。
4. ArkUI 一律 **V2 状态管理**（`@ComponentV2` / `@Local` / `@Param` / `@Event` / `@Monitor`），不要混用 V1。
   布局自适应（栅格/百分比），不写死像素（目标设备 2in1，窗口可自由缩放）。跟随系统深色模式（`dark/` 资源限定词目录）。
5. NAPI 边界只传 String(JSON) 和 ThreadsafeFunction 回调。
6. 每个任务"完成"的定义 = 对应里程碑验收命令通过，而不是"代码写完了"。
7. 凭据只存 Asset Store Kit（`@ohos.security.asset`），**禁止落盘明文 / 在日志打印密码**。

## 目录结构
```
docs/upstream/        原版 src-tauri 源码快照（只读参考）
docs/api-notes.md     逆向整理的浙大接口文档 + 依赖审计（移植依据）
rust-core/            cargo 项目（ohrs 脚手架），编译为 libzla_core.so
  src/lib.rs          napi-ohos 导出层（ArkTS 可见的函数）
  src/zju_assist.rs   ZjuAssist：CAS 登录 + 全部浙大 API
  src/model.rs        数据模型
  src/error.rs        ZlaError (thiserror) → napi::Error
  src/downloader.rs   并发下载 + ThreadsafeFunction 进度
  src/utils.rs        RSA / images_to_pdf / ics / subtitle
entry/                OHOS 应用模块（ArkTS）
  src/main/ets/services/NativeBridge.ets   封装 NAPI 调用
  src/main/ets/services/CredentialService.ets  Asset Store Kit
  src/main/ets/services/SettingsService.ets     Preferences
  src/main/ets/pages/   Login / Home / Downloads / Settings
  libs/arm64-v8a/       ohrs 产物 .so 拷入此处
scripts/build-rust.sh, scripts/deploy.sh
```

## 当前进度
- [x] M0 环境（人工：装 DevEco/SDK/Rust/ohrs，自动签名，真机跑通空工程）— **待人工完成**
- [~] M1 FFI 最小闭环（AI 已写代码，待人工 ohrs build + 真机验证）
- [~] M2 核心移植（AI 已 de-Tauri 化移植，待人工 `cargo test` + `ohrs build` 验收）
- [~] M3 凭据/配置（AI 已写 Credential/Settings service，待人工 codelinter + 真机验收）
- [~] M4 UI（AI 已写四个页面，待人工真机走查）
- [ ] M5 系统集成（通知/文件 picker/日历）
- [ ] M6 发布（人工：签名、打包、回归）

（`[~]` = AI 写完代码、等人工在开发机验收。每完成一项验收，人工把它改成 `[x]`。）

## 与 AI 协作纪律
- 一个里程碑 = 多个小任务，一个任务 = 一次会话；任务描述含：输入（参考哪个文件/文档）、输出（什么函数/页面）、验收命令。
- 文档先行：`docs/api-notes.md` 是最值得人工通读把关的产物，后续移植以它为准。
- 真机日志闭环：出问题用 `hdc hilog | grep ZLA` 抓日志分析。
- 每个里程碑结束打 git tag，方便回滚。
- 开 ArkTS/鸿蒙 API 任务前，先用 `harmonyos-docs` skill 把相关 Kit 文档检索进上下文。
