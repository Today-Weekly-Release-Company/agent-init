#!/usr/bin/env sh

set -eu
umask 077

PROJECT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
. "$PROJECT_DIR/scripts/target.sh"
target="${1:-codex}"
select_paths "$target"

template="$PROJECT_DIR/templates/AGENTS.md"
start_marker='<!-- agent-init:start -->'
end_marker='<!-- agent-init:end -->'

fail() {
  printf '全局规则：%s\n' "$*" >&2
  exit 1
}

check_target() {
  if [ "$target" = codex ] && [ -f "$config_dir/AGENTS.override.md" ] &&
    LC_ALL=C grep -q '[^[:space:]]' "$config_dir/AGENTS.override.md"; then
    fail "Codex 正在优先读取 $config_dir/AGENTS.override.md，请先确认规则入口。"
  fi
  if [ -L "$rules_file" ] || { [ -e "$rules_file" ] && [ ! -f "$rules_file" ]; }; then
    fail "保留已有链接或非普通文件 $rules_file，请确认实际规则入口。"
  fi
}

render_rules() {
  existing=$1
  # 找到区块在原文件中的字节范围。其余字节直接从原文件复制。
  layout=$(LC_ALL=C awk -v start="$start_marker" -v end="$end_marker" -v target="$target" '
    BEGIN { bom = sprintf("%c%c%c", 239, 187, 191) }
    {
      line = $0
      if (NR == 1 && index(line, bom) == 1) {
        line = substr(line, 4)
        prefix = 3
      }
      has_cr = sub(/\r$/, "", line)
      if (NR == 1 && has_cr) newline = "crlf"
      if (line == start || (target == "codex" && line == "<!-- AI_DEV_KIT_START -->")) {
        starts++
        first = offset + (NR == 1 ? prefix : 0)
        legacy_start = (line != start)
      }
      if (line == end || (target == "codex" && line == "<!-- AI_DEV_KIT_END -->")) {
        ends++
        last = offset + length($0) - has_cr
        legacy_end = (line != end)
      }
      offset += length($0) + 1
    }
    END {
      if (starts != ends || starts > 1 || (starts && (first >= last || legacy_start != legacy_end))) exit 1
      printf "%d %d %d %d %s\n", starts, first, last, prefix, newline
    }
  ' "$existing") || fail "$rules_file 的托管标记不完整、重复或顺序错误。"

  set -- $layout
  newline=$(printf '\n.')
  if [ "${5:-}" = crlf ]; then newline=$(printf '\r\n.'); fi
  newline=${newline%.}

  if [ "$1" -eq 1 ]; then
    if [ "$2" -gt 0 ]; then head -c "$2" "$existing"; fi
  else
    cat "$existing"
    if [ "$(wc -c < "$existing")" -gt "$4" ]; then
      if [ "$(tail -c 1 "$existing" | wc -l)" -eq 0 ]; then printf '%s' "$newline"; fi
      printf '%s' "$newline"
    fi
  fi

  printf '%s%s' "$start_marker" "$newline"
  if [ "${5:-}" = crlf ]; then
    awk '{printf "%s\r\n", $0}' "$template"
  else
    cat "$template"
  fi
  printf '%s' "$end_marker"
  if [ "$1" -eq 1 ]; then
    tail -c "+$(($3 + 1))" "$existing"
  else
    printf '%s' "$newline"
  fi
}

validate_encoding() {
  if ! iconv -f UTF-8 -t UTF-8 "$1" 2>/dev/null | cmp -s "$1" - ||
    ! LC_ALL=C tr -d '\000' < "$1" | cmp -s "$1" -; then
    fail "$rules_file 需要使用 UTF-8 编码，请先确认文件内容。"
  fi
}

check_target
if [ "${2:-}" = --validate ]; then
  if [ -f "$rules_file" ]; then
    validate_encoding "$rules_file"
    render_rules "$rules_file" >/dev/null
  fi
  exit 0
fi
if [ "${2:-}" = --check ]; then
  [ -f "$rules_file" ] || fail "缺少 $rules_file。"
  validate_encoding "$rules_file"
  if ! render_rules "$rules_file" | cmp -s "$rules_file" -; then
    fail "$rules_file 的托管规则需要同步。"
  fi
  printf 'PASS  全局规则 %s\n' "$rules_file"
  exit 0
fi

mkdir -p "$config_dir"
lock="$rules_file.agent-init.lock"
mkdir "$lock" 2>/dev/null || fail "已有同步任务或遗留锁 $lock。"
trap 'rm -f "$lock/original" "$lock/updated"; rmdir "$lock"' EXIT
trap 'exit 1' HUP INT TERM
check_target

original=/dev/null
if [ -f "$rules_file" ]; then
  original="$lock/original"
  cp -p "$rules_file" "$original"
  validate_encoding "$original"
  cp -p "$original" "$lock/updated"
fi
render_rules "$original" > "$lock/updated"

if cmp -s "$original" "$lock/updated"; then
  printf 'UNCHANGED %s\n' "$rules_file"
  exit 0
fi

check_target
if [ "$original" != /dev/null ]; then
  cmp -s "$rules_file" "$original" || fail "$rules_file 在同步期间发生变化，保留当前内容。"
  backup=$(mktemp "$rules_file.agent-init.bak.XXXXXX")
  if ! cp -p "$original" "$backup"; then
    rm -f "$backup"
    fail "无法备份 $rules_file，保留原文件。"
  fi
  printf 'BACKUP %s\n' "$backup"
else
  [ ! -e "$rules_file" ] || fail "$rules_file 在同步期间创建，请重新运行。"
fi
mv -f "$lock/updated" "$rules_file"
printf 'UPDATED %s\n' "$rules_file"
