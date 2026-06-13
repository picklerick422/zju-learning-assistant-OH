# 上游源码只读快照（DO NOT MODIFY）

本目录是 [PeiPei233/zju-learning-assistant](https://github.com/PeiPei233/zju-learning-assistant)
`src-tauri/` 的源码快照，仅作移植参考。**禁止在此目录修改任何文件。**

- `src/` —— 原版 Rust 源码（`zju_assist.rs` 是核心，`controller.rs` 是 Tauri 命令层）
- `Cargo.toml` / `Cargo.lock` —— 原版依赖
- `frontend-model.ts` —— 原版前端数据模型（React），ArkTS model 的参照
- `LICENSE` —— 原版 MIT 协议

移植产出在 `rust-core/`（去 Tauri 化）与 `entry/`（ArkTS）。逆向整理的接口规格见 `../api-notes.md`。
