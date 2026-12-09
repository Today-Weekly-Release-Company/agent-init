#!/usr/bin/env sh

set -eu
PROJECT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
. "$PROJECT_DIR/scripts/host-tools.sh"
. "$PROJECT_DIR/scripts/target.sh"
target="${1:-codex}"

rule_entries=$(rule_targets "$target")
for entry in $rule_entries; do
  "$PROJECT_DIR/scripts/sync-agents.sh" "$entry" --check
done
check_agent_cli "$(agent_cli "$target")"
check_rtk_cli
check_rtk_integration "$target"
sh "$PROJECT_DIR/scripts/sync-review-tools.sh" "$target" --check
