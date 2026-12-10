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

cat > "$TEST_HOME/.codex/AGENTS.md" <<'EOF'
# 用户已有规则

<!-- AI_DEV_KIT_START -->
旧内容
<!-- AI_DEV_KIT_END -->

<!-- OTHER_TOOL_START -->
保留其他工具托管内容
<!-- OTHER_TOOL_END -->
EOF

HOME="$TEST_HOME" CODEX_HOME="$TEST_HOME/.codex" "$PROJECT_DIR/scripts/sync-agents.sh" >/dev/null
HOME="$TEST_HOME" CODEX_HOME="$TEST_HOME/.codex" "$PROJECT_DIR/scripts/sync-agents.sh" >/dev/null

AGENTS_FILE="$TEST_HOME/.codex/AGENTS.md"
[ "$(grep -Fc '<!-- AI_DEV_KIT_START -->' "$AGENTS_FILE")" -eq 1 ]
grep -Fq '# 用户已有规则' "$AGENTS_FILE"
grep -Fq '保留其他工具托管内容' "$AGENTS_FILE"
grep -Fq '# agent-init 全局开发规则' "$AGENTS_FILE"
[ -f "$AGENTS_FILE.ai-dev-kit.bak" ]

cat > "$STUB_BIN/rtk" <<'EOF'
#!/usr/bin/env sh
case "${1:-}" in
  gain) exit 0 ;;
  --version) printf 'rtk 0.49.0\n' ;;
  *) exit 0 ;;
esac
EOF

chmod +x "$STUB_BIN/rtk"

cat > "$STUB_BIN/curl" <<'EOF'
#!/bin/sh
set -eu
if [ "$1" = '-fsSLI' ]; then
  for url do :; done
  [ "$url" = 'https://github.com/backnotprop/plannotator/releases/latest' ]
  printf '%s\n' "$url" >> "$HOME/downloads.log"
  printf 'https://github.com/backnotprop/plannotator/releases/tag/%s' "${PLANNOTATOR_FIXTURE_TAG:-v0.40.1}"
  exit 0
fi
while [ "$1" != '-o' ]; do shift; done
destination=$2
url=$3
printf '%s\n' "$url" >> "$HOME/downloads.log"
case "$url" in
  */channels/latest) printf '{"tag_name":"rust-v0.200.0"}\n' > "$destination" ;;
  */codex/install.sh)
    cat > "$destination" <<'INSTALL'
#!/bin/sh
set -eu
[ "$1:$2:$CODEX_NON_INTERACTIVE" = '--release:0.200.0:1' ]
mkdir -p "$HOME/.local/bin"
cp "$FIXTURE_BIN/codex-fixture" "$HOME/.local/bin/codex"
printf '0.200.0\n' > "$HOME/codex-version"
INSTALL
    ;;
  */releases/download/v0.40.[123]/*.sha256)
    tag=${url%/*}; tag=${tag##*/}
    if [ "${BROKEN_CHECKSUM:-}" = 'yes' ]; then
      printf '%064d\n' 0 > "$destination"
    else
      if command -v shasum >/dev/null 2>&1; then
        shasum -a 256 "$FIXTURE_BIN/plannotator-$tag" > "$destination"
      else
        sha256sum "$FIXTURE_BIN/plannotator-$tag" > "$destination"
      fi
    fi
    ;;
  */releases/download/v0.40.[123]/plannotator-*)
    [ "${BROKEN_DOWNLOAD:-}" != yes ] || exit 22
    tag=${url%/*}; tag=${tag##*/}
    cp "$FIXTURE_BIN/plannotator-$tag" "$destination"
    ;;
  */apps/skills/core/*/SKILL.md) printf 'official skill\n' > "$destination" ;;
  */apps/skills/core/*/agents/openai.yaml) printf 'official agent\n' > "$destination" ;;
  *) printf '意外下载：%s\n' "$url" >&2; exit 1 ;;
esac
EOF
cat > "$STUB_BIN/codex-fixture" <<'EOF'
#!/bin/sh
case "$1" in
  --version) printf 'codex-cli %s\n' "$(cat "$HOME/codex-version")" ;;
  --help) printf '  update  Update Codex\n' ;;
  update) printf '0.200.0\n' > "$HOME/codex-version" ;;
  *) exit 1 ;;
esac
EOF
cat > "$STUB_BIN/plannotator-v0.40.1" <<'EOF'
#!/bin/sh
case "$1" in
  --version) printf 'plannotator 0.40.1\n' ;;
  annotate) printf '%s\n' '--gate --json --result-file' ;;
  review) printf '%s\n' '--gate --json --patch-file' ;;
  data-dir) printf '%s\n' "$HOME/独立审阅目录" ;;
  *) exit 1 ;;
esac
EOF
sed 's/plannotator 0.40.1/plannotator 0.40.2/' "$STUB_BIN/plannotator-v0.40.1" > "$STUB_BIN/plannotator-v0.40.2"
sed -e 's/plannotator 0.40.1/plannotator 0.40.3/' -e 's/--gate --json --patch-file/--json/' \
  "$STUB_BIN/plannotator-v0.40.1" > "$STUB_BIN/plannotator-v0.40.3"
chmod +x "$STUB_BIN/curl" "$STUB_BIN/codex-fixture"
review_tools() (
  fixture_home=$1
  shift
  for setting do export "$setting"; done
  HOME="$fixture_home" CODEX_HOME="$fixture_home/.codex" PATH="$STUB_BIN:/usr/bin:/bin" FIXTURE_BIN="$STUB_BIN" \
    sh "$PROJECT_DIR/scripts/sync-review-tools.sh"
)

HOME="$TEST_HOME" \
CODEX_HOME="$TEST_HOME/.codex" \
PATH="$STUB_BIN:/usr/bin:/bin" \
  "$PROJECT_DIR/scripts/verify.sh" >/dev/null

mkdir -p "$TEST_HOME/.agents/skills/plannotator-review"
printf '个人技能\n' > "$TEST_HOME/.agents/skills/plannotator-review/SKILL.md"
printf '{"Stop":"plannotator plan"}\n' > "$TEST_HOME/.codex/hooks.json"
HOME="$TEST_HOME" \
CODEX_HOME="$TEST_HOME/.codex" \
PATH="$STUB_BIN:/usr/bin:/bin" \
FIXTURE_BIN="$STUB_BIN" \
  "$PROJECT_DIR/install.sh" > "$TEST_ROOT/install.log"
grep -Fq '旧计划 Hook' "$TEST_ROOT/install.log"
[ "$(cat "$TEST_HOME/.codex/hooks.json")" = '{"Stop":"plannotator plan"}' ]
[ "$("$TEST_HOME/.local/bin/plannotator" --version)" = 'plannotator 0.40.1' ]
[ "$(cat "$TEST_HOME/codex-version")" = '0.200.0' ]
for skill in plannotator plannotator-annotate plannotator-last; do
  [ -f "$TEST_HOME/.agents/skills/$skill/agents/openai.yaml" ]
done
[ "$(cat "$TEST_HOME/.agents/skills/plannotator-review/SKILL.md")" = '个人技能' ]
guide="$TEST_HOME/独立审阅目录/guide-instructions.md"
grep -Fq '简体中文' "$guide"
printf '个人导览\n' > "$guide"
printf '0.198.0\n' > "$TEST_HOME/codex-version"
: > "$TEST_HOME/downloads.log"
review_tools "$TEST_HOME" >/dev/null
[ "$(cat "$TEST_HOME/codex-version")" = '0.200.0' ]
[ "$(cat "$guide")" = '个人导览' ]
grep -Fxq 'https://github.com/backnotprop/plannotator/releases/latest' "$TEST_HOME/downloads.log"
[ "$(grep -Fc '/releases/download/' "$TEST_HOME/downloads.log" || :)" -eq 0 ]

installed="$TEST_HOME/.local/bin/plannotator"
fail_upgrade="$TEST_ROOT/failed-upgrade.log"
review_tools "$TEST_HOME" PLANNOTATOR_FIXTURE_TAG=v0.40.2 > "$TEST_ROOT/upgrade.log"
[ "$("$installed" --version)" = 'plannotator 0.40.2' ]
review_tools "$TEST_HOME" PLANNOTATOR_FIXTURE_TAG=v0.40.1 >/dev/null
[ "$("$installed" --version)" = 'plannotator 0.40.2' ]

review_tools "$TEST_HOME" PLANNOTATOR_FIXTURE_TAG=v0.40.3 BROKEN_DOWNLOAD=yes > "$fail_upgrade" 2>&1
grep -Fq '无法下载 Plannotator v0.40.3 二进制' "$fail_upgrade"
[ "$("$installed" --version)" = 'plannotator 0.40.2' ]
review_tools "$TEST_HOME" PLANNOTATOR_FIXTURE_TAG=v0.40.3 BROKEN_CHECKSUM=yes > "$fail_upgrade" 2>&1
grep -Fq '官方校验和不匹配' "$fail_upgrade"
[ "$("$installed" --version)" = 'plannotator 0.40.2' ]
review_tools "$TEST_HOME" PLANNOTATOR_FIXTURE_TAG=v0.40.3 > "$fail_upgrade" 2>&1
grep -Fq '候选程序未通过版本或审阅能力验证' "$fail_upgrade"
grep -Fq '保留当前版本' "$fail_upgrade"
[ "$("$installed" --version)" = 'plannotator 0.40.2' ]
review_tools "$TEST_HOME" PLANNOTATOR_FIXTURE_TAG=v0.40.3-rc.1 > "$fail_upgrade" 2>&1
grep -Fq '无法从官方渠道获取 Plannotator 最新稳定版' "$fail_upgrade"
[ "$("$installed" --version)" = 'plannotator 0.40.2' ]
[ "$(cat "$guide")" = '个人导览' ]
[ "$(cat "$TEST_HOME/.agents/skills/plannotator-review/SKILL.md")" = '个人技能' ]
[ "$(cat "$TEST_HOME/.codex/hooks.json")" = '{"Stop":"plannotator plan"}' ]

brew_plannotator="$TEST_ROOT/brew/Cellar/plannotator/0.40.2/bin/plannotator"
mkdir -p "$(dirname "$brew_plannotator")"
mv "$installed" "$brew_plannotator"
ln -s "$brew_plannotator" "$installed"
: > "$TEST_HOME/downloads.log"
review_tools "$TEST_HOME" PLANNOTATOR_FIXTURE_TAG=v0.40.3 >/dev/null
[ -L "$installed" ]
[ "$("$installed" --version)" = 'plannotator 0.40.2' ]
[ "$(grep -Fc 'backnotprop/plannotator' "$TEST_HOME/downloads.log" || :)" -eq 0 ]
rm "$installed"
cp "$STUB_BIN/plannotator-v0.40.1" "$installed"
chmod +x "$installed"
review_tools "$TEST_HOME" PLANNOTATOR_FIXTURE_TAG=v0.40.3 >/dev/null
[ "$("$installed" --version)" = 'plannotator 0.40.1' ]
[ "$(grep -Fc 'backnotprop/plannotator' "$TEST_HOME/downloads.log" || :)" -eq 0 ]

bad_home="$TEST_ROOT/bad-checksum"
mkdir "$bad_home"
if review_tools "$bad_home" BROKEN_CHECKSUM=yes > "$TEST_ROOT/bad.log" 2>&1; then
  printf '校验失败时不应安装 Plannotator\n' >&2
  exit 1
fi
grep -Fq '官方校验和不匹配' "$TEST_ROOT/bad.log"
[ ! -e "$bad_home/.local/bin/plannotator" ]
[ ! -e "$bad_home/.codex-init-review-tools.lock" ]

conflict_home="$TEST_ROOT/conflict"
mkdir -p "$conflict_home/.local/bin/plannotator"
if review_tools "$conflict_home" > "$TEST_ROOT/conflict.log" 2>&1; then
  printf '安装时应保留同名目录并报告冲突\n' >&2
  exit 1
fi
[ -z "$(ls -A "$conflict_home/.local/bin/plannotator")" ]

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

printf '覆盖规则\n' > "$TEST_HOME/.codex/AGENTS.override.md"
if HOME="$TEST_HOME" CODEX_HOME="$TEST_HOME/.codex" PATH="$STUB_BIN:/usr/bin:/bin" \
  "$PROJECT_DIR/scripts/verify.sh" >/dev/null; then
  printf 'verify 应在全局规则被 override 遮蔽时失败\n' >&2
  exit 1
fi

printf 'scripts_test: passed\n'
