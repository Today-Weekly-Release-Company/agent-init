#!/usr/bin/env sh

set -eu
umask 077
root=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
. "$root/scripts/host-tools.sh"
. "$root/scripts/target.sh"
target="${1:-codex}"
select_paths "$target"
check="${2:-}"
PLANNOTATOR_UPDATE_CHECK=0
export PLANNOTATOR_UPDATE_CHECK

fail() { printf '审阅工具：%s\n' "$*" >&2; exit 1; }

check_plannotator() {
  version=$("$plannotator_path" --version) || return 1
  case "$version" in 'plannotator '*) ;; *) return 1 ;; esac
  annotate_help=$("$plannotator_path" annotate --help) || return 1
  review_help=$("$plannotator_path" review --help) || return 1
  for flag in --gate --json --result-file; do
    printf '%s\n' "$annotate_help" | grep -Fq -- "$flag" || return 1
  done
  for flag in --gate --json --patch-file; do
    printf '%s\n' "$review_help" | grep -Fq -- "$flag" || return 1
  done
}

if [ "$check" != --check ]; then
  lock="$HOME/.codex-init-review-tools.lock"
  mkdir "$lock" 2>/dev/null || fail "已有审阅工具初始化任务或遗留锁 $lock"
  guide_stage=''
  trap '[ -z "$guide_stage" ] || rm -f "$guide_stage"; rmdir "$lock"' EXIT
  trap 'exit 1' HUP INT TERM
fi
plannotator_path=$(command -v plannotator || :)
if [ -z "$plannotator_path" ] && [ "$check" != --check ]; then
  destination="$HOME/.local/bin/plannotator"
  if [ -e "$destination" ] || [ -L "$destination" ]; then
    fail "检测到 ${destination}，请先核对文件及 PATH，按原安装渠道修复。"
  fi
  run_official_installer bash https://plannotator.ai/install.sh --minimal || fail 'Plannotator 官方最小安装失败。'
  hash -r
  plannotator_path=$(command -v plannotator || :)
fi
[ -n "$plannotator_path" ] || fail '当前 PATH 找不到 Plannotator，请检查工具目录或重开客户端。'
check_plannotator || fail "$plannotator_path 缺少审阅能力。请按原安装渠道修复；旧套件安装可确认并移走该程序后重跑本入口。"
data_directory=$("$plannotator_path" data-dir) || fail "$plannotator_path 无法查询数据目录。"
case "$data_directory" in
  *'
'*) fail "$plannotator_path data-dir 返回了多行内容。" ;;
  /*) ;;
  *) fail "$plannotator_path data-dir 未返回绝对路径：$data_directory" ;;
esac
guide="$data_directory/guide-instructions.md"
if [ "$check" != --check ] && [ ! -e "$guide" ] && [ ! -L "$guide" ]; then
  mkdir -p "$data_directory" || fail "无法创建 Guide 目录 $data_directory"
  guide_stage=$(mktemp "$data_directory/.agent-init-guide.XXXXXX") || fail "无法在 $data_directory 创建 Guide 临时文件"
  cat "$root/templates/plannotator/guide-instructions.md" > "$guide_stage" || fail "无法写入 Guide 模板：$guide"
  # Publish a complete file without replacing concurrent writes or symlinks.
  link "$guide_stage" "$guide" 2>/dev/null || [ -f "$guide" ] || fail "无法写入 Guide：$guide"
fi
[ -f "$guide" ] && [ -r "$guide" ] || fail "Guide 缺失或不可读：$guide"
printf 'PASS  %s (%s)，Guide %s\n' "$version" "$plannotator_path" "$guide"

if [ "$check" != --check ]; then
  for file in "${CODEX_HOME:-$HOME/.codex}/hooks.json" "${CODEX_HOME:-$HOME/.codex}/config.toml" \
    "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/settings.json" "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/installed_plugins.json" \
    "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/plugins/installed_plugins.json"; do
    if [ -f "$file" ] && grep -iq plannotator "$file"; then
      printf '请核对可能重复打开计划的旧 Plannotator 配置：%s\n' "$file"
    fi
  done
fi
