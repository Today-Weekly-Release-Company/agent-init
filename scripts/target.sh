# Sourced by the installer and verification scripts.
select_paths() {
  case "$1" in
    codex)
      config_dir="${CODEX_HOME:-$HOME/.codex}"
      rules_file="$config_dir/AGENTS.md"
      ;;
    claude)
      config_dir="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
      rules_file="$config_dir/CLAUDE.md"
      ;;
    universal)
      config_dir="$HOME/.agents"
      rules_file="$config_dir/AGENTS.md"
      ;;
    *) printf '错误：请选择 codex、claude 或 universal。\n' >&2; return 1 ;;
  esac
  case "$config_dir" in
    /*) ;;
    *) printf '错误：全局配置目录必须是绝对路径：%s\n' "$config_dir" >&2; return 1 ;;
  esac
}

rule_targets() {
  select_paths "$1" || return 1
  if [ "$1" = universal ]; then
    shared_rules=$rules_file
    select_paths codex || return 1
    printf 'codex\n'
    if [ "$shared_rules" != "$rules_file" ]; then printf 'universal\n'; fi
  else
    printf '%s\n' "$1"
  fi
}
