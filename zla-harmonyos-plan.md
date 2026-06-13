# ZLA 鸿蒙 PC 移植实施计划（路线 A：ArkTS UI + Rust 核心）

> 本文档面向 AI 编码工具（Claude Code 等）+ 人工协作的开发模式。
> 目标产物：运行在 HarmonyOS 6.0 PC（ARM64, 2in1 设备类型）上的原生应用，
> UI 用 ArkTS/ArkUI 重写，复用 zju-learning-assistant 的 Rust 核心逻辑（CAS 登录、课件 API、下载器）。
> 上游参考：https://github.com/PeiPei233/zju-learning-assistant （Tauri 2 + React + Rust）

---

## 0. 总体架构

```
┌─────────────────────────────────────────────┐
│  ArkTS / ArkUI (entry 模块)                  │
│  登录页 / 课程列表 / 下载管理 / 设置          │
│  Asset Store Kit(凭据) · Preferences(配置)   │
│  Notification Kit(通知) · FilePicker(保存)   │
└──────────────┬──────────────────────────────┘
               │ NAPI (napi-ohos, async + 回调)
┌──────────────▼──────────────────────────────┐
│  rust-core → libzla_core.so (aarch64-ohos)  │
│  zjuam CAS 登录(RSA) · 学在浙大 API          │
│  智云课堂 API · 并发下载器 · PPT→PDF         │
│  reqwest(rustls) + tokio + serde            │
└─────────────────────────────────────────────┘
```

**分工原则**：所有"和浙大服务器打交道"的逻辑留在 Rust（从原仓库 `src-tauri/src` 提取，去 Tauri 化）；所有"和鸿蒙系统打交道"的逻辑放在 ArkTS（凭据、通知、文件、日历）。NAPI 边界尽量窄：传 JSON 字符串 + 进度回调，不传复杂对象。

**仓库结构**（新建仓库 `zla-harmony`）：

```
zla-harmony/
├── CLAUDE.md                  # AI 工具的项目说明（见附录 A）
├── docs/
│   ├── upstream/              # 原 ZLA 仓库的 src-tauri 源码快照（只读参考）
│   └── api-notes.md           # 逆向整理的浙大接口文档（AI 移植时的依据）
├── rust-core/                 # cargo 项目，ohrs 脚手架
│   ├── Cargo.toml
│   └── src/
│       ├── lib.rs             # napi-ohos 导出层
│       ├── login.rs           # zjuam CAS 登录
│       ├── learning.rs        # 学在浙大课件 API
│       ├── classroom.rs       # 智云课堂
│       └── downloader.rs      # 并发下载 + 进度上报
├── AppScope/
├── entry/                     # OHOS 应用模块 (ArkTS)
│   ├── src/main/ets/
│   │   ├── entryability/
│   │   ├── pages/             # Login / Home / Downloads / Settings
│   │   ├── services/          # NativeBridge.ets, CredentialService.ets
│   │   └── model/
│   ├── src/main/module.json5  # deviceTypes: ["2in1"], INTERNET 权限
│   └── libs/arm64-v8a/        # ohrs build 产物 libzla_core.so 拷入此处
├── scripts/
│   ├── build-rust.sh          # ohrs build + 拷贝 .so
│   └── deploy.sh              # hvigorw assembleHap + hdc install
└── build-profile.json5
```

---

## 1. 里程碑总览

| 里程碑 | 内容 | 主要执行者 | 预估 |
|---|---|---|---|
| M0 | 环境搭建 + 空工程跑通真机 | 人工为主 | 1-2 天 |
| M1 | Rust→NAPI→ArkTS 最小闭环 | AI + 人工验证 | 1 天 |
| M2 | Rust 核心移植（登录/API/下载器） | AI 为主 | 3-5 天 |
| M3 | 凭据存储 + 配置持久化 | AI | 1 天 |
| M4 | ArkUI 四个页面 | AI 为主 | 3-4 天 |
| M5 | 系统集成（通知/文件/日历） | AI + 查文档 | 2-3 天 |
| M6 | 打包签名、真机回归、发布 | 人工为主 | 1-2 天 |

总计约 2-3 周业余时间。每个里程碑都有明确验收标准，**没通过验收不进入下一个**——这对 AI 协作尤其重要，防止幻觉代码堆积。

---

## M0 环境搭建（人工为主，AI 只写脚本）

AI 工具无法替你完成 GUI 安装和账号操作，以下必须人工做：

1. **DevEco Studio 6.x** + HarmonyOS 6.0 SDK（含 native 子包，即 OHOS NDK）。记下 SDK 路径，后面设为 `OHOS_NDK_HOME`（指向 `.../sdk/default/openharmony/native`）。
2. **华为开发者账号** + 设备绑定：用 DevEco 的自动签名（debug 证书）把空工程装到你的鸿蒙 PC 上跑通。这一步验证"开发机 → 真机"链路。
3. **Rust 工具链**：
   ```bash
   rustup target add aarch64-unknown-linux-ohos
   cargo install ohrs        # napi-ohos 官方脚手架/构建工具
   ```
4. **命令行构建链路**（关键！这是让 Claude Code 能自主迭代的前提）：
   - 确认 `hvigorw assembleHap`（项目根目录）能在终端跑通；
   - 确认 `hdc list targets` 能看到你的鸿蒙 PC，`hdc install xxx.hap` 能装包；
   - 确认 `hdc hilog` 能看日志。
   把这三条命令写进 `scripts/deploy.sh`，AI 后续用它做"编译→安装→看日志"的自动循环。
5. 把原仓库 clone 下来，将 `src-tauri/` 整个拷到 `docs/upstream/` 作为只读参考（不要让 AI 直接在原仓库上改）。

**验收**：真机上能打开空白 ArkTS 应用；终端 `hvigorw assembleHap && hdc install` 全程不碰 IDE。

---

## M1 FFI 最小闭环（去风险的关键一步）

**目标**：ArkTS 页面上一个按钮，点击后调用 Rust 导出的 `greet(name)` 并显示返回值；再加一个 async 函数验证 tokio + reqwest 在 .so 里能跑。

给 Claude Code 的任务提示词模板：

```
在 rust-core/ 目录用 ohrs 初始化一个 napi-ohos 项目，crate 名 zla_core。
导出两个函数：
1. greet(name: String) -> String，同步返回 "Hello from Rust, {name}"
2. async fetch_test() -> Result<String>，内部用 reqwest(rustls-tls 特性，
   禁用默认 features 避免 openssl) GET https://www.zju.edu.cn 并返回状态码。
用 `ohrs build --arch aarch64` 构建，把产物 .so 和生成的 index.d.ts
按 napi-ohos 文档的标准接入方式放到 entry 模块。然后修改 entry 的
Index 页面：一个输入框 + 按钮，点击调用 greet 和 fetchTest 并把结果
显示在 Text 组件上。完成后运行 ./scripts/deploy.sh，用 hdc hilog 抓取
应用日志确认无 crash。注意：module.json5 需要 ohos.permission.INTERNET。
```

**人工任务**：在真机上点按钮，确认两个调用都成功。

**常见坑（提前写进 CLAUDE.md 让 AI 知道）**：
- 链接器报错 → 检查 `OHOS_NDK_HOME` 与 `.cargo/config.toml` 中 target 的 linker 配置（ohrs 通常自动处理，手动配置时 linker 指向 NDK 的 `llvm/bin/aarch64-unknown-linux-ohos-clang`）；
- `cannot find -lssl` → 说明某个依赖拉了 openssl，必须全链路 rustls；
- ArkTS 侧 import .so 的写法以 napi-ohos 文档为准，不要让 AI 凭记忆写。

**验收**：真机按钮点击 → 显示 Rust 返回值；async 网络请求返回 200。**此步通过即宣告项目无原理性风险。**

---

## M2 Rust 核心移植（AI 工作量最大的阶段）

### 2.1 先做依赖审计（一个独立的 AI 任务）

```
阅读 docs/upstream/Cargo.toml 和全部 src-tauri/src/*.rs，输出一份
docs/api-notes.md，包含：
1. 依赖清单三分类：可直接复用 / 需替换（写明替换方案）/ 删除（Tauri 相关）
2. 每个 .rs 文件的职责、对 tauri::command / AppHandle / State 的依赖点
3. zjuam 登录流程的完整时序（URL、参数、RSA 加密细节、Cookie 流转）
4. 学在浙大 & 智云课堂的每个 API 端点、请求/响应结构
不要写任何代码，这是纯分析任务。
```

预期的替换清单（供你 review AI 输出时对照）：

| 原依赖 | 处理 |
|---|---|
| tauri, tauri-plugin-* | 删除，事件/命令机制改为 napi 导出函数 + ThreadsafeFunction 回调 |
| keyring | 删除，凭据移到 ArkTS 侧 Asset Store Kit（M3） |
| reqwest (native-tls) | 改 `default-features=false, features=["rustls-tls","cookies","json","stream"]` |
| 通知/对话框相关 | 删除，移到 ArkTS 侧 |
| serde/tokio/regex/rsa 等纯 Rust | 直接复用 |

### 2.2 分模块移植（每个模块一个独立 AI 会话/任务）

顺序：`login.rs` → `learning.rs`（课件列表+下载链接）→ `downloader.rs` → `classroom.rs`（智云+PPT→PDF）。每个任务的提示词骨架：

```
参考 docs/upstream/src/{对应文件} 和 docs/api-notes.md 第 X 节，
在 rust-core/src/ 实现 {模块}。约束：
- 不引入任何 tauri 依赖；错误统一用 thiserror 定义的 ZlaError，
  napi 边界处转成 napi::Error
- 对 ArkTS 导出以下签名：{明确列出每个函数的入参/出参 JSON schema}
- 下载进度通过 ThreadsafeFunction<ProgressEvent> 回调上报，
  事件含 {task_id, file_name, downloaded, total, status}
- 为登录流程写一个集成测试（cargo test 在宿主平台跑即可，
  凭据从环境变量 ZLA_TEST_USER/ZLA_TEST_PWD 读取）。移植正确性以
  "宿主平台测试通过 + ohos 目标编译通过"双重验收
```

高效技巧：**业务逻辑先在宿主平台（你的开发机）上用 cargo test 验证**，因为登录和 API 调用与目标平台无关；ohos 目标只需 `ohrs build` 编译通过。这样 AI 的迭代循环是秒级的，不用每次都装真机。

**验收**：宿主平台集成测试用真实学号跑通登录→拉课件列表→下载一个文件；`ohrs build --arch aarch64` 零警告通过；ArkTS 侧能调通 login 并拿到课程 JSON。

---

## M3 凭据与配置（ArkTS 侧）

- 学号/密码：`@ohos.security.asset`（Asset Store Kit），等价于原版的 keyring；
- 下载路径、最大并发数、是否自动登录等配置：`@ohos.data.preferences`；
- 封装成 `entry/src/main/ets/services/CredentialService.ets` 和 `SettingsService.ets`。

AI 提示词要点：**把这两个 Kit 的官方 API 文档页面内容直接粘进上下文**（docs.openharmony.cn / developer.huawei.com 对应页面），模型对鸿蒙 API 的记忆不可靠，必须以文档为准。完成后用 `codelinter` 检查。

**验收**：杀进程重开应用，自动登录成功；卸载重装后凭据清空（Asset 行为符合预期）。

---

## M4 ArkUI 界面（四个页面）

技术约束（写进 CLAUDE.md）：
- ArkTS **V2 状态管理**（@ComponentV2 / @Local / @Param / @Event），不要混用 V1；
- 使用 `Navigation` + `NavDestination` 做路由；
- 设备类型 2in1：窗口可自由缩放，布局用自适应（栅格/百分比），禁止写死像素；
- 跟随系统深色模式（dark/ 资源限定词目录），对齐原版"跟随系统暗黑模式"特性。

页面拆解（每页一个 AI 任务，附 UI 草图描述或原版截图）：
1. **登录页**：学号/密码 + 记住凭据开关 → 调 NativeBridge.login()
2. **课程/课件页**：课程列表 → 课件树形列表，多选 + 全选，"下载选中"按钮
3. **下载管理页**：进行中/已完成两个 tab，进度条消费 Rust 的 ThreadsafeFunction 事件
4. **设置页**：下载目录选择（FilePicker）、并发数、退出登录、关于

**验收**：真机完整走一遍"登录→选课件→批量下载→文件出现在所选目录"。

---

## M5 系统集成

- **下载完成通知**：Notification Kit（进度型通知可选做）；
- **保存到用户目录**：通过 `picker.DocumentViewPicker` 让用户授权目录，把 URI 转成 Rust 可写的 fd/路径（注意鸿蒙沙箱：可能需要 ArkTS 拿 fd 传给 Rust 写入，这是本里程碑最大的不确定点，先做技术验证）；
- **成绩提醒/日历**：原版的"成绩更新提醒"依赖常驻后台，鸿蒙后台任务限制严格——第一版降级为"打开应用时检查"；日历导出保留 .ics 文件导出（纯 Rust 可做），Calendar Kit 写入作为可选增强。

**验收**：下载完成弹系统通知；文件写入用户选择的真实目录（文件管理器确认）。

---

## M6 签名、打包与发布

人工任务：申请发布证书与 Profile（或继续 debug 签名自用）；`hvigorw assembleApp` 出正式包；真机回归 M2-M5 全部验收项。分发选择：上架 AppGallery（需审核，爬虫类工具有被拒风险，描述时强调"仅本人凭据、本地运行"）或开源仓库 + 用户自签名安装说明。遵守原项目 LICENSE，README 中署名并链接上游仓库。

---

## 附录 A：CLAUDE.md 模板（放仓库根目录）

```markdown
# ZLA-Harmony 项目说明

## 项目是什么
zju-learning-assistant 的 HarmonyOS PC 原生移植。ArkTS UI + Rust 核心(.so)。
原版源码在 docs/upstream/（只读参考，禁止修改）。

## 构建与验证命令（改完代码必须跑）
- Rust: cd rust-core && cargo test && ohrs build --arch aarch64
- 整包: ./scripts/build-rust.sh && hvigorw assembleHap
- 部署: ./scripts/deploy.sh   日志: hdc hilog | grep ZLA
- ArkTS 静态检查: codelinter entry/

## 硬性规则
1. 鸿蒙 ArkTS API 极易写错：任何 @ohos.* / @kit.* 的用法必须以
   docs/ 目录下的文档摘录或用户粘贴的官方文档为准，不确定就停下来问，
   禁止凭训练记忆编造 API 签名。
2. Rust 侧禁止引入 openssl/native-tls，统一 rustls。
3. 禁止引入 tauri 系列依赖。
4. ArkUI 一律 V2 状态管理；布局自适应，不写死像素（目标设备 2in1）。
5. NAPI 边界只传 String(JSON) 和 ThreadsafeFunction 回调。
6. 每个任务完成的定义 = 对应里程碑验收命令通过，而不是"代码写完了"。
7. 凭据只存 Asset Store Kit，禁止落盘明文/在日志打印密码。

## 当前进度
- [ ] M0 环境  - [ ] M1 FFI  - [ ] M2 核心  - [ ] M3 存储
- [ ] M4 UI    - [ ] M5 系统集成  - [ ] M6 发布
（每完成一项人工勾选，让 AI 始终知道项目状态）
```

## 附录 B：与 AI 协作的执行纪律

1. **一个里程碑 = 多个小任务，一个任务 = 一次会话**。任务描述必须包含：输入（参考哪个文件/文档）、输出（什么函数/页面）、验收命令。
2. **文档先行**：M2 的依赖审计产出 api-notes.md 后，人工通读一遍再放行——这是整个项目里最值得人工把关的一份产物，后续所有移植任务都以它为准。
3. **真机日志闭环**：教会 AI 用 `hdc hilog`，出问题让它自己抓日志分析，而不是你来回贴报错。
4. **每个里程碑结束打 git tag**，AI 写崩了直接回滚。
5. **鸿蒙 API 文档投喂**：开任务前把相关 Kit 的文档页（docs.openharmony.cn / developer.huawei.com）整页复制进对话，这一步不能省。
