# Shared by the shell installer and the read-only verifier.
tool_error() { printf '%s\n' "$*" >&2; return 1; }

run_official_installer() (
  installer_shell=$1
  installer_url=$2
  shift 2
  installer_file=$(mktemp)
  trap 'rm -f "$installer_file"' EXIT
  trap 'exit 1' HUP INT TERM
  curl -fsSL --max-time 120 -o "$installer_file" "$installer_url" ||
    { tool_error "无法下载安装入口：$installer_url"; return 1; }
  "$installer_shell" "$installer_file" "$@" ||
    tool_error "官方安装器执行失败：$installer_url"
)

agent_cli() {
  case "$1" in claude) printf 'claude\n' ;; *) printf 'codex\n' ;; esac
}

check_agent_cli() {
  cli_path=$(command -v "$1") || { tool_error "当前 PATH 找不到 $1，请按 INSTALL.md 安装或重新打开客户端。"; return 1; }
  cli_version=$("$cli_path" --version) || { tool_error "$cli_path 无法执行 --version。"; return 1; }
  case "$1:$cli_version" in
    codex:codex-cli\ [0-9]*|claude:[0-9]*\ \(Claude\ Code\)*) printf 'PASS  %s (%s)，登录由使用者完成。\n' "$cli_version" "$cli_path" ;;
    *) tool_error "检测到不兼容的 $1：$cli_path，请按官方安装说明修复。" ;;
  esac
}

prepare_agent_cli() {
  cli=$(agent_cli "$1")
  if ! command -v "$cli" >/dev/null 2>&1; then
    case "$cli" in
      codex) CODEX_NON_INTERACTIVE=1 run_official_installer sh https://chatgpt.com/codex/install.sh ;;
      claude) run_official_installer bash https://claude.ai/install.sh ;;
    esac
    hash -r
  fi
  check_agent_cli "$cli"
}

check_rtk_cli() {
  rtk_path=$(command -v rtk) || { tool_error '当前 PATH 找不到 RTK，请按 INSTALL.md 安装或重新打开客户端。'; return 1; }
  rtk_version=$("$rtk_path" --version) || rtk_version=''
  case "$rtk_version" in
    'rtk '[0-9]*)
      rtk_help=$("$rtk_path" gain --help) || rtk_help=''
      if printf '%s\n' "$rtk_help" | grep -Fq 'Usage: rtk gain'; then
        printf 'PASS  %s (%s)\n' "$rtk_version" "$rtk_path"
        return 0
      fi
      ;;
  esac
  tool_error "检测到不兼容的 Rust Token Killer：$rtk_path，请按 RTK 官方渠道修复。"
}

prepare_rtk() {
  if command -v rtk >/dev/null 2>&1; then check_rtk_cli || return 1; fi
  rtk_bin="${RTK_INSTALL_DIR:-$HOME/.local/bin}"
  (unset RTK_VERSION; run_official_installer sh https://raw.githubusercontent.com/rtk-ai/rtk/refs/heads/master/install.sh) || return 1
  PATH="$rtk_bin:$PATH"
  export PATH
  hash -r
  check_rtk_cli || return 1
  # Run from the personal directory so project-specific filters do not need trust.
  case "$1" in
    claude) (cd "$HOME" && rtk init --global --auto-patch --no-trust-filters) ;;
    *) (cd "$HOME" && rtk init --global --codex --no-trust-filters) ;;
  esac
}

check_rtk_integration() {
  case "$1" in
    claude)
      status=$(cd "$HOME" && rtk init --global --show) || return 1
      if printf '%s\n' "$status" | grep -Fxq '[ok] Hook: rtk hook claude (native binary command)' &&
        ! printf '%s\n' "$status" | grep -Eq '^\[(warn|--)\] settings\.json:'; then
        return 0
      fi
      ;;
    *)
      status=$(cd "$HOME" && rtk init --global --codex --show) || return 1
      if printf '%s\n' "$status" | grep -Fq '[ok] Global hook:'; then return 0; fi
      ;;
  esac
  tool_error "RTK 尚未在 $1 完成全局 Hook 初始化，请重跑全局安装。"
}
