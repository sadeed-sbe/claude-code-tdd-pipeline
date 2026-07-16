#!/usr/bin/env bash
# PostToolUse hook: runs the project's lint_cmd on the edited file.
# Multi-repo: config is the nearest .claude/pipeline.config.json above the edited file.
# Non-zero lint => exit 2, output fed back to Claude to fix immediately.
set -uo pipefail
. "$(dirname "$0")/_lib.sh"
input=$(cat)
file=$(jq -r '.tool_input.file_path // empty' <<<"$input")
[ -n "$file" ] && [ -f "$file" ] || exit 0

dir=$(find_up "$file" ".claude/pipeline.config.json") || exit 0
cfg="$dir/.claude/pipeline.config.json"
lint=$(jq -r '.lint_cmd // empty' "$cfg")
[ -n "$lint" ] || exit 0

out=$(cd "$dir" && eval "$lint \"$file\"" 2>&1)
if [ $? -ne 0 ]; then
  { echo "Lint failed for $file — fix before proceeding:"; echo "$out"; } >&2
  exit 2
fi
exit 0
