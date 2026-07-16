#!/usr/bin/env bash
# Uninstaller for the TDD Pipeline harness.
# Removes the installed commands, agents, hooks and docs, and strips the
# harness's hook entries from settings.json (other settings and hooks are kept).
#
# Left in place on purpose:
#   - ~/.claude/tdd/registry            (your list of repos with pipelines)
#   - <repo>/.claude/pipeline/          (per-repo state, artifacts, history)
#
# Usage:
#   ./uninstall.sh              # uninstall from ~/.claude
#   CLAUDE_DIR=/path ./uninstall.sh
#   ./uninstall.sh --dry-run    # show what would happen, change nothing
set -euo pipefail

CLAUDE_DIR="${CLAUDE_DIR:-$HOME/.claude}"
DRY_RUN=0
[ "${1:-}" = "--dry-run" ] && DRY_RUN=1

say() { printf '%s\n' "$*"; }
run() { if [ "$DRY_RUN" = 1 ]; then say "  [dry-run] $*"; else eval "$*"; fi; }

say "TDD Pipeline harness uninstaller"
say "  target: $CLAUDE_DIR"
[ "$DRY_RUN" = 1 ] && say "  mode:   DRY RUN (no changes)"
say ""

# --- 1. remove installed files --------------------------------------------------
say "Removing files..."
for c in pipeline approve revise pipeline-status prime; do
  [ -f "$CLAUDE_DIR/commands/$c.md" ] && run "rm '$CLAUDE_DIR/commands/$c.md'"
done
# Only the four shipped agents — never glob tdd-*.md, which would also delete
# a user's own tdd-prefixed agents.
for a in tdd-debugger tdd-architect tdd-developer tdd-reviewer; do
  [ -f "$CLAUDE_DIR/agents/$a.md" ] && run "rm '$CLAUDE_DIR/agents/$a.md'"
done
[ -d "$CLAUDE_DIR/hooks/tdd" ] && run "rm -rf '$CLAUDE_DIR/hooks/tdd'"
[ -f "$CLAUDE_DIR/PIPELINE.md" ] && run "rm '$CLAUDE_DIR/PIPELINE.md'"

# --- 2. strip harness hook entries from settings.json ---------------------------
SETTINGS="$CLAUDE_DIR/settings.json"
if [ -f "$SETTINGS" ] && command -v jq >/dev/null 2>&1; then
  say ""
  say "Stripping harness hooks from $SETTINGS ..."
  if [ "$DRY_RUN" = 1 ]; then
    say "  [dry-run] would remove hook entries whose command references hooks/tdd/"
  else
    cp "$SETTINGS" "$SETTINGS.bak.$(date +%s)"
    tmp="$(mktemp)"
    # Strip only the tdd commands INSIDE each entry (a user may have merged
    # their own hook into the same matcher block), then drop entries and
    # events left empty.
    jq '
      if .hooks then
        .hooks |= (
          with_entries(
            .value |= (
              map(.hooks |= map(select((.command // "" | contains("hooks/tdd/")) | not)))
              | map(select((.hooks | length) > 0))
            )
          )
          | with_entries(select(.value | length > 0))
        )
        | if (.hooks | length) == 0 then del(.hooks) else . end
      else . end
    ' "$SETTINGS" > "$tmp" && mv "$tmp" "$SETTINGS"
    say "  done (backup written to $SETTINGS.bak.*)"
  fi
elif [ -f "$SETTINGS" ]; then
  say "WARNING: jq not found — remove the hooks/tdd/ entries from $SETTINGS manually."
fi

say ""
say "Uninstalled. Restart Claude Code so settings.json changes take effect."
say "Note: $CLAUDE_DIR/tdd/registry and per-repo .claude/pipeline/ state were kept;"
say "delete them yourself if you want a full wipe."
