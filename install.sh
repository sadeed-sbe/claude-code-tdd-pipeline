#!/usr/bin/env bash
# Installer for the TDD Pipeline harness.
# Copies the pipeline commands, subagents, hooks and docs into your Claude Code
# config dir, and MERGES the hook wiring into settings.json without clobbering
# your existing settings (theme, model, other hooks, etc.).
#
# Usage:
#   ./install.sh              # install into ~/.claude
#   CLAUDE_DIR=/path ./install.sh   # install into a custom config dir
#   ./install.sh --dry-run    # show what would happen, change nothing
set -euo pipefail

SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CLAUDE_DIR="${CLAUDE_DIR:-$HOME/.claude}"
DRY_RUN=0
[ "${1:-}" = "--dry-run" ] && DRY_RUN=1

say()  { printf '%s\n' "$*"; }
run()  { if [ "$DRY_RUN" = 1 ]; then say "  [dry-run] $*"; else eval "$*"; fi; }

say "TDD Pipeline harness installer"
say "  source: $SRC"
say "  target: $CLAUDE_DIR"
[ "$DRY_RUN" = 1 ] && say "  mode:   DRY RUN (no changes)"
say ""

# --- jq is a hard dependency: every hook and command script uses it ------------
if ! command -v jq >/dev/null 2>&1; then
  say "ERROR: 'jq' is not installed but is required by the pipeline hooks."
  say "  macOS:  brew install jq"
  say "  Debian: sudo apt-get install jq"
  exit 1
fi

# --- 1. copy commands, agents, hooks, docs -------------------------------------
say "Installing files..."
run "mkdir -p '$CLAUDE_DIR/commands' '$CLAUDE_DIR/agents' '$CLAUDE_DIR/hooks/tdd' '$CLAUDE_DIR/tdd'"
run "cp '$SRC/commands/'*.md '$CLAUDE_DIR/commands/'"
run "cp '$SRC/agents/'tdd-*.md '$CLAUDE_DIR/agents/'"
run "cp '$SRC/hooks/tdd/'*.sh '$CLAUDE_DIR/hooks/tdd/'"
run "cp '$SRC/PIPELINE.md' '$CLAUDE_DIR/PIPELINE.md'"
run "chmod +x '$CLAUDE_DIR/hooks/tdd/'*.sh"

# registry is created on first use by the hooks; just ensure the dir exists.
run "touch '$CLAUDE_DIR/tdd/registry'"

# --- 2. merge hook wiring into settings.json -----------------------------------
SETTINGS="$CLAUDE_DIR/settings.json"
ADD="$SRC/settings.hooks.json"
say ""
say "Merging hook wiring into $SETTINGS ..."

if [ "$DRY_RUN" = 1 ]; then
  say "  [dry-run] would merge $ADD into $SETTINGS (existing keys preserved)"
else
  [ -f "$SETTINGS" ] || echo '{}' > "$SETTINGS"
  # back up first
  cp "$SETTINGS" "$SETTINGS.bak.$(date +%s)"
  tmp="$(mktemp)"
  # Deep-merge: for each hook event, append this harness's entries, then dedupe
  # by (matcher + the set of commands) so re-running the installer is idempotent
  # and never drops the user's own hooks.
  jq -s '
    def dedupe:
      unique_by((.matcher // "") + "|" + ((.hooks // []) | map(.command) | join(",")));
    def mergehooks($a; $b):
      reduce ($b | keys_unsorted[]) as $evt ($a;
        .[$evt] = (((.[$evt] // []) + $b[$evt]) | dedupe));
    (.[0]) as $cur | (.[1]) as $add
    | $cur
    | .hooks = mergehooks(($cur.hooks // {}); ($add.hooks // {}))
  ' "$SETTINGS" "$ADD" > "$tmp" && mv "$tmp" "$SETTINGS"
  say "  merged (backup written to $SETTINGS.bak.*)"
fi

say ""
say "Done. Restart Claude Code so settings.json changes take effect."
say "Then, in any repo:  /pipeline <repo> <bug|feature> <slug> <description>"
say "See PIPELINE.md for the full workflow."
