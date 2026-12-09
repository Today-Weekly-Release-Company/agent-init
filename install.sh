#!/usr/bin/env sh

set -eu

PROJECT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
. "$PROJECT_DIR/scripts/host-tools.sh"
. "$PROJECT_DIR/scripts/target.sh"

case "$(uname -s)" in
  Darwin|Linux) ;;
  *) tool_error 'Windows 原生环境请运行 install.ps1 或 install.cmd。'; exit 1 ;;
esac

if [ "$#" -eq 0 ]; then
  printf '%s\n' '请选择全局初始化目标：' '  1. Codex' '  2. Claude Code' '  3. Universal（Grok Build、OpenCode、Gemini 等）'
  printf '输入序号：'
  IFS= read -r selection || { tool_error '未选择安装目标。'; exit 1; }
  case "$selection" in
    1) target=codex ;;
    2) target=claude ;;
    3) target=universal ;;
    *) tool_error '请输入 1、2 或 3。'; exit 1 ;;
  esac
elif [ "$#" -eq 2 ] && [ "$1" = --target ]; then
  target=$2
else
  tool_error '用法：install.sh [--target codex|claude|universal]'
  exit 1
fi

rule_targets=$(rule_targets "$target")
for entry in $rule_targets; do
  "$PROJECT_DIR/scripts/sync-agents.sh" "$entry" --validate
done

printf '\n==> 准备客户端 CLI、RTK 和 Plannotator\n'
original_path=$PATH
PATH="$PATH:$HOME/.local/bin${CODEX_INSTALL_DIR:+:$CODEX_INSTALL_DIR}${RTK_INSTALL_DIR:+:$RTK_INSTALL_DIR}"
export PATH
prepare_agent_cli "$target"
prepared_path=$PATH
prepare_rtk "$target" || { tool_error 'RTK 官方初始化失败，请检查上述错误并重试。'; exit 1; }
check_rtk_integration "$target"
installed_rtk=$(rtk --version)
PATH=$prepared_path
export PATH
sh "$PROJECT_DIR/scripts/sync-review-tools.sh" "$target"

printf '\n==> 同步全局规则并验证\n'
for entry in $rule_targets; do
  "$PROJECT_DIR/scripts/sync-agents.sh" "$entry"
  "$PROJECT_DIR/scripts/sync-agents.sh" "$entry" --check
done
PATH=$original_path
export PATH
hash -r
printf '全局安装完成，工具和规则已通过安装验证。\n'
if ! command -v "$cli" >/dev/null 2>&1 || ! command -v plannotator >/dev/null 2>&1 ||
  [ "$(rtk --version 2>/dev/null || :)" != "$installed_rtk" ]; then
  printf '当前 PATH 尚未解析到所需工具或 RTK 版本。请核对工具目录和 PATH 顺序，重开终端或客户端后运行 scripts/verify.sh %s。\n' "$target"
fi
if [ "$target" = universal ]; then
  printf '请按所用客户端说明接入 %s/.agents/AGENTS.md。Codex 兜底已配置。\n' "$HOME"
fi
printf '请开启新客户端会话加载规则，并按需登录审阅引擎。\n'
