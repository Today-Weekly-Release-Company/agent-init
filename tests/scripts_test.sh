#!/usr/bin/env sh

set -eu

PROJECT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
TEST_ROOT=$(mktemp -d "${TMPDIR:-/tmp}/codex-init-test.XXXXXX")
TEST_HOME="$TEST_ROOT/home"
STUB_BIN="$TEST_ROOT/bin"

cleanup() {
  rm -rf "$TEST_ROOT"
}

trap cleanup EXIT HUP INT TERM

mkdir -p "$TEST_HOME/.codex" "$STUB_BIN"

AGENTS_FILE="$TEST_HOME/.codex/AGENTS.md"
printf '\357\273\277%s\r\n' '# 用户已有规则' > "$AGENTS_FILE"
printf '%s\r\n' '' '<!-- AI_DEV_KIT_START -->' '旧内容' '<!-- AI_DEV_KIT_END -->' '' >> "$AGENTS_FILE"
printf '%s' '<!-- OTHER_TOOL_START -->
保留其他工具托管内容
<!-- OTHER_TOOL_END -->' >> "$AGENTS_FILE"
cp "$AGENTS_FILE" "$TEST_ROOT/original-rules"

HOME="$TEST_HOME" CODEX_HOME="$TEST_HOME/.codex" "$PROJECT_DIR/scripts/sync-agents.sh" >/dev/null
cp "$AGENTS_FILE" "$TEST_ROOT/updated-rules"
HOME="$TEST_HOME" CODEX_HOME="$TEST_HOME/.codex" "$PROJECT_DIR/scripts/sync-agents.sh" >/dev/null
cmp "$AGENTS_FILE" "$TEST_ROOT/updated-rules"
[ "$(grep -Fc '<!-- agent-init:start -->' "$AGENTS_FILE")" -eq 1 ]
! grep -Fq 'AI_DEV_KIT_START' "$AGENTS_FILE"
grep -Fq '# agent-init 全局开发规则' "$AGENTS_FILE"
head -n 2 "$TEST_ROOT/original-rules" > "$TEST_ROOT/original-prefix"
head -n 2 "$AGENTS_FILE" | cmp -s - "$TEST_ROOT/original-prefix"
tail -n 3 "$AGENTS_FILE" > "$TEST_ROOT/updated-suffix"
tail -n 3 "$TEST_ROOT/original-rules" | cmp -s - "$TEST_ROOT/updated-suffix"
set -- "$AGENTS_FILE".agent-init.bak.*
[ "$#" -eq 1 ]
cmp "$1" "$TEST_ROOT/original-rules"

cat > "$STUB_BIN/rtk" <<'EOF'
#!/bin/sh
case "$*" in
  '--version') printf 'rtk 1.3.0\n' ;;
  'gain --help') printf 'Usage: rtk gain [OPTIONS]\n' ;;
  'init --global --codex --show') test -f "$HOME/codex-hook" && printf '[ok] Global hook:\n' ;;
  'init --global --show')
    if [ ! -f "$HOME/claude-hook" ]; then
      printf '[--] Hook: not found\n'
    else
      printf '[ok] Hook: rtk hook claude (native binary command)\n'
      if [ "${FIXTURE_BROKEN_CLAUDE_HOOK:-}" = yes ]; then
        printf '[warn] settings.json: PreToolUse hook misses matcher Bash\n'
      fi
    fi
    ;;
  'init --global --codex --no-trust-filters') printf '%s\n' "$*" > "$HOME/codex-hook" ;;
  'init --global --auto-patch --no-trust-filters') printf '%s\n' "$*" > "$HOME/claude-hook" ;;
  *) printf '意外运行 rtk %s\n' "$*" >&2; exit 1 ;;
esac
EOF

cat > "$STUB_BIN/curl" <<'EOF'
#!/bin/sh
set -eu
while [ "$1" != '-o' ]; do shift; done
printf '%s\n' "$3" >> "$HOME/downloads.log"
[ "${DOWNLOAD_FAILURE:-}" != yes ] || exit 22
case "$3" in
  https://plannotator.ai/install.sh)
    cat > "$2" <<'INSTALLER'
#!/bin/sh
set -eu
[ "$#" -eq 1 ] && [ "$1" = --minimal ]
[ "${INSTALL_FAILURE:-}" != yes ] || exit 19
mkdir -p "$HOME/.local/bin"
cp "$FIXTURE_BIN/plannotator-fixture" "$HOME/.local/bin/plannotator"
INSTALLER
    ;;
  https://raw.githubusercontent.com/rtk-ai/rtk/refs/heads/master/install.sh)
    cat > "$2" <<'INSTALLER'
#!/bin/sh
set -eu
[ -z "${RTK_VERSION:-}" ]
mkdir -p "$HOME/.local/bin"
cp "$FIXTURE_BIN/rtk" "$HOME/.local/bin/rtk"
INSTALLER
    ;;
  https://chatgpt.com/codex/install.sh|https://claude.ai/install.sh)
    cli=codex
    if [ "$3" = https://claude.ai/install.sh ]; then
      cli=claude
    else
      [ "${CODEX_NON_INTERACTIVE:-}" = 1 ]
    fi
    cat > "$2" <<INSTALLER
#!/bin/sh
set -eu
mkdir -p "\$HOME/.local/bin"
cp "\$FIXTURE_BIN/$cli-fixture" "\$HOME/.local/bin/$cli"
INSTALLER
    ;;
  *) printf '意外下载：%s\n' "$3" >&2; exit 1 ;;
esac
EOF

cat > "$STUB_BIN/codex-fixture" <<'EOF'
#!/bin/sh
test "$1" = --version && printf 'codex-cli 0.200.0\n'
EOF
cat > "$STUB_BIN/claude-fixture" <<'EOF'
#!/bin/sh
test "$1" = --version && printf '2.1.100 (Claude Code)\n'
EOF
cat > "$STUB_BIN/plannotator-fixture" <<'EOF'
#!/bin/sh
case "$1" in
  --version) printf 'plannotator 0.40.1\n' ;;
  annotate) printf '%s\n' '--gate --json --result-file' ;;
  review) printf '%s\n' '--gate --json --patch-file' ;;
  data-dir) printf '%s\n' "${PLANNOTATOR_DATA_DIR:-$HOME/独立 审阅目录}" ;;
  *) exit 1 ;;
esac
EOF
chmod +x "$STUB_BIN/"*
run_in_fixture() (
  fixture_home=$1
  shift
  HOME="$fixture_home" CODEX_HOME="$fixture_home/codex profile" CLAUDE_CONFIG_DIR="$fixture_home/claude profile" \
    PATH="$STUB_BIN:/usr/bin:/bin${FIXTURE_PATH_SUFFIX-:$fixture_home/.local/bin}" FIXTURE_BIN="$STUB_BIN" "$@"
)

for target in codex claude universal; do
  fixture_home="$TEST_ROOT/target $target"
  mkdir -p "$fixture_home/codex profile" "$fixture_home/.agents/skills/plannotator-review"
  printf '个人技能\n' > "$fixture_home/.agents/skills/plannotator-review/SKILL.md"
  printf '{"Stop":"plannotator plan"}\n' > "$fixture_home/codex profile/hooks.json"

  if [ "$target" = codex ]; then
    printf '1\n' | run_in_fixture "$fixture_home" "$PROJECT_DIR/install.sh" > "$TEST_ROOT/install.log"
  else
    run_in_fixture "$fixture_home" "$PROJECT_DIR/install.sh" --target "$target" > "$TEST_ROOT/install.log"
  fi
  run_in_fixture "$fixture_home" "$PROJECT_DIR/scripts/verify.sh" "$target" >/dev/null

  guide="$fixture_home/独立 审阅目录/guide-instructions.md"
  grep -Fq '概览先给结论，优先用短句。' "$guide"
  grep -Fxq 'https://plannotator.ai/install.sh' "$fixture_home/downloads.log"
  grep -Fq '可能重复打开计划' "$TEST_ROOT/install.log"
  [ "$(cat "$fixture_home/codex profile/hooks.json")" = '{"Stop":"plannotator plan"}' ]
  [ "$(cat "$fixture_home/.agents/skills/plannotator-review/SKILL.md")" = '个人技能' ]
  [ ! -e "$fixture_home/.agents/skills/plannotator-annotate" ]
  [ ! -e "$fixture_home/.local/bin/.plannotator.codex-init" ]
  if [ "$target" = claude ]; then
    rules="$fixture_home/claude profile/CLAUDE.md"
    grep -Fxq 'init --global --auto-patch --no-trust-filters' "$fixture_home/claude-hook"
    grep -Fxq 'https://claude.ai/install.sh' "$fixture_home/downloads.log"
  else
    rules="$fixture_home/codex profile/AGENTS.md"
    grep -Fxq 'init --global --codex --no-trust-filters' "$fixture_home/codex-hook"
    grep -Fxq 'https://chatgpt.com/codex/install.sh' "$fixture_home/downloads.log"
  fi
  grep -Fq '<!-- agent-init:start -->' "$rules"
  if grep -Fq '## Windows Shell' "$rules"; then
    printf 'Unix 安装不应写入 Windows Shell 规则\n' >&2
    exit 1
  fi
  cp "$rules" "$TEST_ROOT/first-install"
  printf '个人导览\r\n' > "$guide"
  cp "$guide" "$TEST_ROOT/personal-guide"
  : > "$fixture_home/downloads.log"
  run_in_fixture "$fixture_home" "$PROJECT_DIR/install.sh" --target "$target" >/dev/null
  cmp "$guide" "$TEST_ROOT/personal-guide"
  cmp "$rules" "$TEST_ROOT/first-install"
  [ "$(cat "$fixture_home/downloads.log")" = "https://raw.githubusercontent.com/rtk-ai/rtk/refs/heads/master/install.sh" ]
  if [ "$target" = universal ]; then
    grep -Fq '<!-- agent-init:start -->' "$fixture_home/.agents/AGENTS.md"
    run_in_fixture "$fixture_home" "$PROJECT_DIR/install.sh" --target codex >/dev/null
    cmp "$rules" "$TEST_ROOT/first-install"
    [ "$(grep -Fc '<!-- agent-init:start -->' "$rules")" -eq 1 ]
  fi
done

stale_home="$TEST_ROOT/stale PATH"
mkdir "$stale_home"
(FIXTURE_PATH_SUFFIX= run_in_fixture "$stale_home" "$PROJECT_DIR/install.sh" --target claude) > "$TEST_ROOT/install.log"
grep -Fq '全局安装完成，工具和规则已通过安装验证。' "$TEST_ROOT/install.log"
grep -Fq '当前 PATH 尚未解析' "$TEST_ROOT/install.log"
[ -x "$stale_home/.local/bin/claude" ]
[ -x "$stale_home/.local/bin/plannotator" ]
if (FIXTURE_PATH_SUFFIX= run_in_fixture "$stale_home" "$PROJECT_DIR/scripts/verify.sh" claude) > "$TEST_ROOT/failure.log" 2>&1; then
  printf '只读验证应拒绝当前 PATH 缺失工具\n' >&2
  exit 1
fi
grep -Fq '当前 PATH 找不到 claude' "$TEST_ROOT/failure.log"
run_in_fixture "$stale_home" "$PROJECT_DIR/scripts/verify.sh" claude >/dev/null
if run_in_fixture "$stale_home" env FIXTURE_BROKEN_CLAUDE_HOOK=yes "$PROJECT_DIR/scripts/verify.sh" claude > "$TEST_ROOT/failure.log" 2>&1; then
  printf '只读验证应拒绝原生 Hook 注册缺项\n' >&2
  exit 1
fi
grep -Fq '未在 claude 完成全局 Hook' "$TEST_ROOT/failure.log"
rm "$stale_home/claude-hook"
if run_in_fixture "$stale_home" "$PROJECT_DIR/scripts/verify.sh" claude > "$TEST_ROOT/failure.log" 2>&1; then exit 1; fi
grep -Fq '未在 claude 完成全局 Hook' "$TEST_ROOT/failure.log"

failed_home="$TEST_ROOT/failed"
mkdir "$failed_home"
for setting in DOWNLOAD_FAILURE INSTALL_FAILURE; do
  if run_in_fixture "$failed_home" env "$setting=yes" sh "$PROJECT_DIR/scripts/sync-review-tools.sh" > "$TEST_ROOT/failure.log" 2>&1; then
    printf '官方安装失败时应退出\n' >&2
    exit 1
  fi
  grep -Fq 'Plannotator 官方最小安装失败' "$TEST_ROOT/failure.log"
  [ ! -e "$failed_home/.codex-init-review-tools.lock" ]
  [ ! -e "$failed_home/.local/bin/plannotator" ]
done

mkdir -p "$failed_home/.local/bin/plannotator"
if run_in_fixture "$failed_home" sh "$PROJECT_DIR/scripts/sync-review-tools.sh" > "$TEST_ROOT/failure.log" 2>&1; then
  cat "$TEST_ROOT/failure.log" >&2
  printf '同名 Plannotator 目录应阻止安装\n' >&2
  exit 1
fi
grep -Fq "$failed_home/.local/bin/plannotator" "$TEST_ROOT/failure.log"
[ -d "$failed_home/.local/bin/plannotator" ]

fixture_home="$TEST_ROOT/target codex"
run_in_fixture "$fixture_home" sh "$PROJECT_DIR/scripts/sync-review-tools.sh" codex --check >/dev/null
bad_guide="$fixture_home/guide conflict"
mkdir -p "$bad_guide/guide-instructions.md"
if run_in_fixture "$fixture_home" env "PLANNOTATOR_DATA_DIR=$bad_guide" sh "$PROJECT_DIR/scripts/sync-review-tools.sh" > "$TEST_ROOT/failure.log" 2>&1; then exit 1; fi
grep -Fq 'Guide 缺失或不可读' "$TEST_ROOT/failure.log"
[ -d "$bad_guide/guide-instructions.md" ]

if run_in_fixture "$failed_home" "$PROJECT_DIR/install.sh" --target bad > "$TEST_ROOT/failure.log" 2>&1; then exit 1; fi

BROKEN_CODEX_HOME="$TEST_ROOT/broken/.codex"
mkdir -p "$BROKEN_CODEX_HOME"
cat > "$BROKEN_CODEX_HOME/AGENTS.md" <<'EOF'
<!-- AI_DEV_KIT_END -->
顺序错误
<!-- AI_DEV_KIT_START -->
EOF

if HOME="$TEST_HOME" CODEX_HOME="$BROKEN_CODEX_HOME" \
  "$PROJECT_DIR/scripts/sync-agents.sh" >/dev/null 2>&1; then
  printf 'sync-agents 应拒绝顺序错误的托管标记\n' >&2
  exit 1
fi

printf '%s\n' '<!-- agent-init:start -->' '个人内容' '<!-- AI_DEV_KIT_END -->' > "$BROKEN_CODEX_HOME/AGENTS.md"
cp "$BROKEN_CODEX_HOME/AGENTS.md" "$TEST_ROOT/conflicting-rules"
if HOME="$TEST_HOME" CODEX_HOME="$BROKEN_CODEX_HOME" "$PROJECT_DIR/scripts/sync-agents.sh" >/dev/null 2>&1; then
  printf 'sync-agents 应拒绝混用新旧托管标记\n' >&2
  exit 1
fi
cmp "$BROKEN_CODEX_HOME/AGENTS.md" "$TEST_ROOT/conflicting-rules"

printf '覆盖规则\n' > "$TEST_HOME/.codex/AGENTS.override.md"
if HOME="$TEST_HOME" CODEX_HOME="$TEST_HOME/.codex" PATH="$STUB_BIN:/usr/bin:/bin" \
  "$PROJECT_DIR/scripts/verify.sh" >/dev/null; then
  printf 'verify 应在全局规则被 override 遮蔽时失败\n' >&2
  exit 1
fi

printf 'scripts_test: passed\n'
