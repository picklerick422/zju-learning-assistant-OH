# ZLA-Harmony · 浙大学习助手（鸿蒙 PC 版）

[zju-learning-assistant](https://github.com/PeiPei233/zju-learning-assistant) 的 **HarmonyOS PC（2in1）原生移植**。

- UI：ArkTS / ArkUI（V2 状态管理）
- 核心：复用上游 Rust 逻辑（CAS 登录、学在浙大 / 智云课堂 API、并发下载、PPT→PDF），
  去 Tauri 化后编译为 `libzla_core.so`（aarch64-ohos），经 NAPI 供 ArkTS 调用。

> 仅使用本人凭据、在本地设备运行，不上传任何数据到第三方。凭据存于系统 Asset Store Kit。

## 开发文档
- 项目说明与铁律：[`CLAUDE.md`](./CLAUDE.md)
- 接口与依赖审计：[`docs/api-notes.md`](./docs/api-notes.md)
- 实施计划：[`zla-harmonyos-plan.md`](./zla-harmonyos-plan.md)
- 上游源码只读快照：[`docs/upstream/`](./docs/upstream/)（**禁止修改**）

## 构建（需 DevEco Studio + HarmonyOS SDK + Rust/ohrs 环境）
```bash
cd rust-core && cargo test        # 平台无关逻辑测试（需 ZLA_TEST_USER/ZLA_TEST_PWD）
./scripts/build-rust.sh           # ohrs build + 拷贝 .so 到 entry/libs
hvigorw assembleHap               # 整包
./scripts/deploy.sh               # hdc install + hilog
```

## 致谢与许可
本项目移植自 [PeiPei233/zju-learning-assistant](https://github.com/PeiPei233/zju-learning-assistant)，
遵循其 **MIT License**（见 [`docs/upstream/LICENSE`](./docs/upstream/LICENSE)，Copyright (c) 2023 PeiPei233）。
感谢原作者。本移植版本同样以 MIT 协议开源。
