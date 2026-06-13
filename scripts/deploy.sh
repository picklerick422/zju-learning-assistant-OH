#!/usr/bin/env bash
# 编译 → 安装 → 看日志 的一键循环（Claude Code 自主迭代用）。
# 前置（M0 人工）：hvigorw 可用、hdc 能看到设备、已配置 debug 自动签名。
#
# 用法：
#   ./scripts/deploy.sh            # 全流程：build-rust + assembleHap + install + hilog
#   ./scripts/deploy.sh --no-rust  # 跳过 Rust 构建（只重打 ArkTS）
#   ./scripts/deploy.sh --log-only # 只抓日志
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

BUNDLE="com.zju.learningassistant"

if [[ "${1:-}" == "--log-only" ]]; then
  echo "==> hdc hilog（Ctrl-C 退出）"
  hdc hilog | grep --line-buffered ZLA
  exit 0
fi

if [[ "${1:-}" != "--no-rust" ]]; then
  echo "==> 构建 Rust 核心"
  ./scripts/build-rust.sh
fi

echo "==> hvigorw assembleHap"
# Windows 上用 hvigorw.bat；类 Unix 用 ./hvigorw
if [[ -x ./hvigorw ]]; then
  ./hvigorw --mode module -p product=default assembleHap --no-daemon
else
  hvigorw --mode module -p product=default assembleHap --no-daemon
fi

echo "==> 定位 HAP"
HAP="$(find "$ROOT/entry/build" -name "*.hap" 2>/dev/null | head -n1 || true)"
if [[ -z "$HAP" ]]; then
  echo "✗ 没找到 .hap，检查 assembleHap 输出" >&2
  exit 1
fi
echo "  HAP = $HAP"

echo "==> hdc 设备检查"
hdc list targets

echo "==> 安装"
hdc install -r "$HAP"

echo "==> 启动应用"
hdc shell aa start -a EntryAbility -b "$BUNDLE" || true

echo "==> hilog（grep ZLA，Ctrl-C 退出）"
hdc hilog | grep --line-buffered ZLA
