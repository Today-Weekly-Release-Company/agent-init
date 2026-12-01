#!/usr/bin/env sh

set -eu
umask 077

root=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
plannotator_release=https://github.com/backnotprop/plannotator/releases
skill_version=v0.29.3
local_bin="$HOME/.local/bin"
plannotator_destination="$local_bin/plannotator"
plannotator_receipt="$local_bin/.plannotator.codex-init"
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
  installed_version=$("$1" --version) || return 1
  case "$installed_version" in 'plannotator '*) ;; *) return 1 ;; esac
  annotate_help=$("$1" annotate --help) || return 1
  review_help=$("$1" review --help) || return 1
  for flag in --gate --json --result-file; do
    printf '%s\n' "$annotate_help" | grep -Fq -- "$flag" || return 1
  done
  for flag in --gate --json --patch-file; do
    printf '%s\n' "$review_help" | grep -Fq -- "$flag" || return 1
  done
}

latest_plannotator() {
  release_url=$(curl -fsSLI --max-time 30 -o /dev/null -w '%{url_effective}' "$plannotator_release/latest") || return 1
  case "$release_url" in "$plannotator_release/tag/"*) tag=${release_url##*/} ;; *) return 1 ;; esac
  [ "$release_url" = "$plannotator_release/tag/$tag" ] || return 1
  printf '%s\n' "$tag" | grep -Eq '^v[0-9]+\.[0-9]+\.[0-9]+$' || return 1
  printf '%s\n' "$tag"
}

plannotator_hash() {
  if command -v shasum >/dev/null 2>&1; then
    shasum -a 256 "$1"
  else
    sha256sum "$1"
  fi | awk '{ print tolower($1) }'
}

is_plannotator_receipt() {
  [ ! -L "$plannotator_receipt" ] && [ -f "$plannotator_receipt" ] &&
    [ "$(sed -n '1p' "$plannotator_receipt")" = 'codex-init/plannotator-v1' ]
}

managed_plannotator_hash() {
  [ ! -L "$plannotator_destination" ] && [ -f "$plannotator_destination" ] && is_plannotator_receipt || return 1
  digest=$(plannotator_hash "$plannotator_destination")
  printf '%s\n' "$digest" | grep -Eq '^[0-9a-f]{64}$' && grep -Fxq "$digest" "$plannotator_receipt" || return 1
  printf '%s\n' "$digest"
}

is_managed_plannotator_path() {
  [ "${plannotator_path##*/}" = plannotator ] &&
    [ "$(CDPATH= cd -- "$(dirname -- "$plannotator_path")" && pwd -P)" = "$(CDPATH= cd -- "$local_bin" && pwd -P)" ]
}

plannotator_is_current() {
  running_version=$("$plannotator_path" --version) || return 1
  installed=$(printf '%s\n' "$running_version" | sed -nE 's/^plannotator ([0-9]+\.[0-9]+\.[0-9]+)$/\1/p')
  [ -n "$installed" ] && awk -v installed="$installed" -v latest="${1#v}" 'BEGIN {
    split(installed, a, "."); split(latest, b, ".")
    for (i = 1; i <= 3; i++) if (a[i] + 0 != b[i] + 0) exit !(a[i] + 0 > b[i] + 0)
  }'
}

plannotator_data_directory() {
  data_directory=$("$1" data-dir) || return 1
  case "$data_directory" in /*) printf '%s\n' "$data_directory" ;; *) return 1 ;; esac
}

install_plannotator() (
  version=$1
  previous_hash=${2:-}
  binary_stage=''
  trap '[ -z "$binary_stage" ] || rm -rf "$binary_stage"' EXIT
  case "$(uname -s)" in Darwin) platform=darwin ;; Linux) platform=linux ;; *) fail 'Plannotator 不支持当前系统' ;; esac
  case "$(uname -m)" in arm64|aarch64) arch=arm64 ;; x86_64|amd64) arch=x64 ;; *) fail 'Plannotator 不支持当前架构' ;; esac
  asset="$plannotator_release/download/$version/plannotator-$platform-$arch"
  mkdir -p "$local_bin" || fail "无法创建 $local_bin"
  binary_stage=$(mktemp -d "$local_bin/.plannotator.XXXXXX") || fail "无法在 $local_bin 准备安装文件"
  candidate="$binary_stage/plannotator"
  download "$asset" "$candidate" || fail "无法下载 Plannotator $version 二进制"
  download "$asset.sha256" "$binary_stage/plannotator.sha256" || fail "无法下载 Plannotator $version 校验和"
  expected=$(awk 'NR == 1 { print tolower($1) }' "$binary_stage/plannotator.sha256")
  actual=$(plannotator_hash "$candidate")
  printf '%s\n' "$expected" | grep -Eq '^[0-9a-f]{64}$' || fail 'Plannotator 官方校验和格式无效'
  [ "$expected" = "$actual" ] || fail 'Plannotator 官方校验和不匹配'
  chmod 755 "$candidate" && plannotator_compatible "$candidate" &&
    [ "$installed_version" = "plannotator ${version#v}" ] && plannotator_data_directory "$candidate" >/dev/null ||
    fail "Plannotator $version 候选程序未通过版本或审阅能力验证"

  if [ -n "$previous_hash" ]; then
    [ "$(managed_plannotator_hash)" = "$previous_hash" ] || fail '安装文件已变更，请重跑并检查安装来源'
  elif [ -e "$plannotator_destination" ] || [ -L "$plannotator_destination" ]; then
    fail "无法安装 $plannotator_destination，检查同名文件和权限"
  fi
  candidate_receipt="$binary_stage/${plannotator_receipt##*/}"
  # 先登记两个校验和。中断时，原程序和新程序都能按实际文件校验接续。
  printf 'codex-init/plannotator-v1\n%s\n' "$expected" > "$candidate_receipt" || fail '无法写入 Plannotator 安装回执'
  if [ -n "$previous_hash" ]; then
    printf '%s\n' "$previous_hash" >> "$candidate_receipt" || fail '无法写入 Plannotator 安装回执'
  fi
  if is_plannotator_receipt; then
    mv -f "$candidate_receipt" "$local_bin/" || fail '无法更新 Plannotator 安装回执'
  else
    link "$candidate_receipt" "$plannotator_receipt" || fail '无法创建 Plannotator 安装回执，请检查同名文件'
  fi

  if [ -n "$previous_hash" ]; then
    mv -f "$candidate" "$local_bin/" || fail "无法替换 $plannotator_destination"
    if ! { printf 'codex-init/plannotator-v1\n%s\n' "$expected" > "$candidate_receipt" && mv -f "$candidate_receipt" "$local_bin/"; }; then
      printf '审阅工具：已更新 Plannotator，安装回执保留上一版本的校验和。\n' >&2
    fi
    printf 'Plannotator 已更新到 %s。\n' "$version"
  else
    link "$candidate" "$plannotator_destination" || fail "无法安装 $plannotator_destination，检查同名文件和权限"
    printf '已安装 %s，请确保 %s 位于发起审阅环境的 PATH。\n' "$version" "$local_bin"
  fi
)

fill_plannotator_settings() {
  data_directory=$(plannotator_data_directory "$plannotator_path") || fail 'Plannotator data-dir 未返回绝对路径'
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
    source="https://raw.githubusercontent.com/backnotprop/plannotator/$skill_version/apps/skills/core/$name"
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
plannotator_path=$(command -v plannotator || :)
if [ -z "$plannotator_path" ]; then
  version=$(latest_plannotator) || fail '无法从官方渠道获取 Plannotator 最新稳定版'
  install_plannotator "$version"
  hash -r
  plannotator_path=$(command -v plannotator)
elif is_managed_plannotator_path 2>/dev/null && previous_hash=$(managed_plannotator_hash); then
  if ! version=$(latest_plannotator); then
    printf '审阅工具：无法从官方渠道获取 Plannotator 最新稳定版，保留当前版本。\n' >&2
  elif ! plannotator_is_current "$version" && ! install_plannotator "$version" "$previous_hash"; then
    if [ "$(managed_plannotator_hash)" = "$previous_hash" ]; then
      printf '审阅工具：Plannotator 更新失败，保留当前版本。\n' >&2
    fi
  fi
fi
plannotator_compatible "$plannotator_path" || fail '现有 Plannotator 缺少所需参数，请按原安装方式更新'
printf '%s\n' "$installed_version"
fill_plannotator_settings
