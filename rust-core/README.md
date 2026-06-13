# rust-core —— libzla_core

浙大学习助手的 Rust 核心，去 Tauri 化移植自 `../docs/upstream/src`。编译为 `libzla_core.so`（aarch64-ohos），经 NAPI 供 ArkTS 调用。

## 代码结构
| 文件 | 职责 | 依赖 napi? |
|---|---|---|
| `src/error.rs` | `ZlaError`（thiserror） | 否 |
| `src/model.rs` | Upload / Progress / Subject / SubtitleContent | 否 |
| `src/utils.rs` | RSA 加密、PPT→PDF、ICS、回放签名、字幕 | 否 |
| `src/zju_assist.rs` | CAS 登录 + 学在浙大/智云/教务网全部接口 | 否 |
| `src/downloader.rs` | 流式下载 + 进度回调 + 取消 | 否 |
| `src/lib.rs` | `mod ffi`：`#[napi]` 导出层 | **是**，`#[cfg(target_env="ohos")]` |
| `tests/login_test.rs` | 宿主集成测试（凭据走环境变量） | 否 |

**设计要点**：核心逻辑与 napi 完全解耦——napi 导出层只在 `target_env = "ohos"` 时编译。
因此宿主 `cargo test` 不会拉 / 编译 napi-ohos，迭代是秒级的（铁律：业务逻辑先在宿主验证）。

## 宿主测试（开发机，任意平台）
```bash
cd rust-core
cargo test                                   # 跑 utils 单元测试
ZLA_TEST_USER=学号 ZLA_TEST_PWD=密码 cargo test -- --nocapture   # 跑真机登录集成测试
```

## 交叉编译到鸿蒙（开发机，需 OHOS NDK + ohrs）
```bash
# 前置（M0 人工）：
rustup target add aarch64-unknown-linux-ohos
cargo install ohrs
export OHOS_NDK_HOME=.../sdk/default/openharmony/native

ohrs build --release        # 产物 .so + index.d.ts
# 或直接用脚本（会顺带拷 .so 到 entry/libs）：
../scripts/build-rust.sh
```

## ⚠️ 与 ohrs 脚手架的对齐（首次构建必读）
本目录的 `Cargo.toml` / `build.rs` 是**参考实现**。napi-ohos 生态版本/写法可能与此不同。
首次接入时建议：
1. 在临时目录 `ohrs init` 生成一个标准脚手架，对照它的：
   - `Cargo.toml` 里 `napi-ohos` / `napi-derive-ohos` / `napi-build-ohos` 的**确切版本与 features**；
   - 生成的 `build.rs`、`.cargo/config.toml`（ohos 链接器配置）、`package.json`；
2. 把上述版本/配置回填到本目录，保留本目录的 `src/`（业务代码）。
3. `src/lib.rs` 里 `mod ffi` 的 `ThreadsafeFunction` / async 返回类型若与 napi-ohos 文档不符，以**文档**为准修正
   （铁律 #1：不要凭记忆写鸿蒙/napi API）。

链接器若报 `cannot find -lssl`：说明有依赖偷偷拉了 openssl，全链路必须 rustls（已在 Cargo.toml 配置 `default-features=false`）。
