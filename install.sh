#!/usr/bin/env sh

set -eu

PROJECT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
original_path=$PATH
PATH="$HOME/.local/bin:$PATH"
export PATH

fail() {
  printf '错误：%s\n' "$1" >&2
  printf '请改用 README.md 中的文本指令，让 Codex 根据 INSTALL.md 处理当前环境。\n' >&2
  exit 1
}

case "$(uname -s)" in
  Darwin|Linux) ;;
  *) fail "此脚本适用于 macOS、Linux 或 WSL；Windows 原生环境请运行 install.ps1" ;;
esac

command -v curl >/dev/null 2>&1 || fail "缺少命令：curl"

printf '\n==> 安装并配置 RTK\n'
if command -v rtk >/dev/null 2>&1; then
  rtk gain >/dev/null 2>&1 || fail "检测到同名的非 Rust Token Killer rtk"
else
  curl -fsSL https://raw.githubusercontent.com/rtk-ai/rtk/refs/heads/master/install.sh | sh
  command -v rtk >/dev/null 2>&1 || fail "RTK 安装后仍无法从 PATH 找到"
fi
rtk init --global --codex

printf '\n==> 同步全局 AGENTS.md\n'
"$PROJECT_DIR/scripts/sync-agents.sh"

printf '\n==> 准备 Codex CLI 和 Plannotator\n'
PATH="$original_path" sh "$PROJECT_DIR/scripts/sync-review-tools.sh"

printf '\n==> 验证安装结果\n'
"$PROJECT_DIR/scripts/verify.sh"

printf '\n安装完成。请重启 Codex 或新建会话。\n'
