#!/usr/bin/env sh

set -eu
umask 077

root=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
version=v0.29.3
local_bin="$HOME/.local/bin"
codex_bin=${CODEX_INSTALL_DIR:-$local_bin}
cd "$HOME"
PATH="$PATH:$local_bin:$codex_bin"
PLANNOTATOR_UPDATE_CHECK=0
export PATH PLANNOTATOR_UPDATE_CHECK

fail() { printf '审阅工具：%s\n' "$*" >&2; exit 1; }
download() { curl -fsSL --max-time 120 -o "$2" "$1"; }

lock="$HOME/.codex-init-review-tools.lock"
mkdir "$lock" 2>/dev/null || fail "已有审阅工具初始化任务或遗留锁 $lock"
temp=''
skill_temp=''
cleanup() {
  if [ -n "$skill_temp" ]; then rm -rf "$skill_temp"; fi
  if [ -n "$temp" ]; then rm -rf "$temp"; fi
  rmdir "$lock"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
temp=$(mktemp -d "${TMPDIR:-/tmp}/codex-init-review-tools.XXXXXX")

current_codex() {
  codex_path=$(command -v codex || :)
  codex_version=''
  if [ -n "$codex_path" ]; then
    version_line=$("$codex_path" --version) || fail "无法读取 $codex_path 的版本"
    codex_version=$(printf '%s\n' "$version_line" | sed -nE 's/^codex-cli ([0-9]+\.[0-9]+\.[0-9]+([-+][0-9A-Za-z.+-]+)?)$/\1/p')
    [ -n "$codex_version" ] || fail "无法识别 $codex_path 的 Codex CLI 版本"
  fi
}

codex_is_current() {
  [ -n "$codex_version" ] && awk -v installed="$codex_version" -v latest="$latest" 'BEGIN {
    sub(/\+.*/, "", installed); prerelease = sub(/-.*/, "", installed)
    split(installed, a, "."); split(latest, b, ".")
    for (i = 1; i <= 3; i++) if (a[i] + 0 != b[i] + 0) exit !(a[i] + 0 > b[i] + 0)
    exit prerelease
  }'
}

install_codex() {
  download https://chatgpt.com/codex/install.sh "$temp/codex-install.sh"
  CODEX_NON_INTERACTIVE=1 CODEX_RELEASE=latest sh "$temp/codex-install.sh" --release "$latest"
}

update_codex() {
  if "$codex_path" --help | grep -Eq '^[[:space:]]+update[[:space:]]+'; then
    CODEX_NON_INTERACTIVE=1 CODEX_RELEASE=latest "$codex_path" update
    return
  fi
  resolved=$codex_path
  while [ -L "$resolved" ]; do
    link=$(readlink "$resolved")
    case "$link" in /*) resolved=$link ;; *) resolved="$(dirname -- "$resolved")/$link" ;; esac
  done
  resolved="$(CDPATH= cd -- "$(dirname -- "$resolved")" && pwd -P)/$(basename -- "$resolved")"
  case "$resolved" in
    */Caskroom/codex/*) brew upgrade --cask codex ;;
    */packages/standalone/releases/*) install_codex ;;
    */lib/node_modules/@openai/codex/bin/codex.js)
      npm install -g --prefix "${resolved%/lib/node_modules/@openai/codex/bin/codex.js}" @openai/codex@latest ;;
    *) fail "无法识别旧版 Codex CLI 的安装来源 $codex_path，请按原方式升级到 $latest" ;;
  esac
}

ensure_codex() {
  current_codex
  download https://releases.openai.com/codex/channels/latest "$temp/codex-release.json"
  latest=$(sed -nE 's/.*"tag_name"[[:space:]]*:[[:space:]]*"rust-v([0-9]+\.[0-9]+\.[0-9]+)".*/\1/p' "$temp/codex-release.json")
  case "$latest" in ''|*[!0-9.]*) fail '官方渠道未返回有效的 Codex CLI 稳定版本' ;; esac
  if ! codex_is_current; then
    if [ -n "$codex_path" ]; then update_codex; else install_codex; fi
    hash -r
    current_codex
    codex_is_current || fail "更新后未找到 $latest 或更新的 Codex CLI，请检查 PATH"
  fi
  printf 'Codex CLI %s（稳定版 %s）\n' "$codex_version" "$latest"
}

plannotator_compatible() {
  installed_version=$(plannotator --version) || return 1
  case "$installed_version" in 'plannotator '*) ;; *) return 1 ;; esac
  annotate_help=$(plannotator annotate --help) || return 1
  review_help=$(plannotator review --help) || return 1
  for flag in --gate --json --result-file; do
    printf '%s\n' "$annotate_help" | grep -Fq -- "$flag" || return 1
  done
  for flag in --gate --json --patch-file; do
    printf '%s\n' "$review_help" | grep -Fq -- "$flag" || return 1
  done
}

install_plannotator() {
  case "$(uname -s)" in Darwin) platform=darwin ;; Linux) platform=linux ;; *) fail 'Plannotator 不支持当前系统' ;; esac
  case "$(uname -m)" in arm64|aarch64) arch=arm64 ;; x86_64|amd64) arch=x64 ;; *) fail 'Plannotator 不支持当前架构' ;; esac
  asset="https://github.com/backnotprop/plannotator/releases/download/$version/plannotator-$platform-$arch"
  download "$asset" "$temp/plannotator"
  download "$asset.sha256" "$temp/plannotator.sha256"
  expected=$(awk 'NR == 1 { print tolower($1) }' "$temp/plannotator.sha256")
  if command -v shasum >/dev/null 2>&1; then
    actual=$(shasum -a 256 "$temp/plannotator" | awk '{ print $1 }')
  else
    actual=$(sha256sum "$temp/plannotator" | awk '{ print $1 }')
  fi
  printf '%s\n' "$expected" | grep -Eq '^[0-9a-f]{64}$' || fail 'Plannotator 官方校验和格式无效'
  [ "$expected" = "$actual" ] || fail 'Plannotator 官方校验和不匹配'
  mkdir -p "$local_bin"
  # 从同一文件系统独占发布，保护同时出现的同名文件。
  binary_temp=$(mktemp "$local_bin/.plannotator.XXXXXX")
  if ! cp "$temp/plannotator" "$binary_temp" || ! chmod 755 "$binary_temp" || ! link "$binary_temp" "$local_bin/plannotator"; then
    rm -f "$binary_temp"
    fail "无法安装 $local_bin/plannotator，检查同名文件和权限"
  fi
  rm -f "$binary_temp"
  hash -r
  printf '已安装 %s，请确保 %s 位于发起审阅环境的 PATH。\n' "$version" "$local_bin"
}

fill_plannotator_settings() {
  data_directory=$(plannotator data-dir)
  case "$data_directory" in /*) ;; *) fail 'Plannotator data-dir 未返回绝对路径' ;; esac
  mkdir -p "$data_directory"
  guide="$data_directory/guide-instructions.md"
  if [ ! -e "$guide" ] && [ ! -L "$guide" ]; then
    (set -C; cat "$root/templates/plannotator/guide-instructions.md" > "$guide")
  fi

  skills="$HOME/.agents/skills"
  mkdir -p "$skills"
  for name in plannotator plannotator-annotate plannotator-last plannotator-review; do
    destination="$skills/$name"
    if [ -e "$destination" ] || [ -L "$destination" ]; then continue; fi
    source="https://raw.githubusercontent.com/backnotprop/plannotator/$version/apps/skills/core/$name"
    if [ -z "$skill_temp" ]; then skill_temp=$(mktemp -d "$skills/.codex-init.XXXXXX"); fi
    mkdir -p "$skill_temp/$name/agents"
    download "$source/SKILL.md" "$skill_temp/$name/SKILL.md"
    download "$source/agents/openai.yaml" "$skill_temp/$name/agents/openai.yaml"
    mv -n "$skill_temp/$name" "$skills/"
  done

  config_dir=${CODEX_HOME:-$HOME/.codex}
  for file in "$config_dir/hooks.json" "$config_dir/config.toml"; do
    if [ -f "$file" ] && grep -iq plannotator "$file"; then
      printf '保留已有 Plannotator 配置，请核对是否仍启用旧计划 Hook：%s\n' "$file"
    fi
  done
}

ensure_codex
if ! command -v plannotator >/dev/null 2>&1; then install_plannotator; fi
plannotator_compatible || fail '现有 Plannotator 缺少所需参数，请按原安装方式更新'
printf '%s\n' "$installed_version"
fill_plannotator_settings
