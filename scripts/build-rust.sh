#!/usr/bin/env bash
# 构建 Rust 核心并把产物拷到 entry 模块。
#
# 本机是【鸿蒙 PC（原生 aarch64-ohos）】，用 Harmonybrew 的 rust 工具链原生编译，
# 不交叉编译、不需要 ohrs。参考 featured-packages.md 场景二·用法1。
#
# 前置（一次性）：
#   brew install rust llvm-gcc-compat        # llvm-gcc-compat 提供 cc->clang(自带签名)
#   export OHOS_NDK_HOME="$(brew --prefix ohos-sdk)/native"   # 供 napi-build 定位 libace_napi
#
# 用法：./scripts/build-rust.sh [--debug]
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RUST_DIR="$ROOT/rust-core"
LIBS_DIR="$ROOT/entry/libs/arm64-v8a"
SO_NAME="libzla_core.so"

PROFILE="release"
PROFILE_FLAG="--release"
if [[ "${1:-}" == "--debug" ]]; then
  PROFILE="debug"
  PROFILE_FLAG=""
fi

if [[ -z "${OHOS_NDK_HOME:-}" ]]; then
  echo "✗ 未设置 OHOS_NDK_HOME（应为 \$(brew --prefix ohos-sdk)/native）" >&2
  exit 1
fi

echo "==> 原生 cargo build ($PROFILE)，host = $(rustc -vV | sed -n 's/host: //p')"
( cd "$RUST_DIR" && cargo build $PROFILE_FLAG )

SO_PATH="$RUST_DIR/target/$PROFILE/$SO_NAME"
if [[ ! -f "$SO_PATH" ]]; then
  echo "✗ 没找到 $SO_PATH，检查 Cargo.toml 的 crate-type 是否含 cdylib" >&2
  exit 1
fi

mkdir -p "$LIBS_DIR"
cp -v "$SO_PATH" "$LIBS_DIR/$SO_NAME"
echo "✓ 完成：$LIBS_DIR/$SO_NAME"
echo "   接下来在 DevEco 里 Build HAP 即可（.so 已就位）。"
