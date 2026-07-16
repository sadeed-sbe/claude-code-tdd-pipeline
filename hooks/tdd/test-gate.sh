#!/usr/bin/env bash
# PreToolUse hook (matcher: Edit|Write|MultiEdit).
# Red-first enforcement: during the 'developer' stage, implementation files
# cannot be edited until at least one test file has been written/modified.
# Multi-repo: the governing pipeline is the nearest state.json above the edited file.
set -uo pipefail
. "$(dirname "$0")/_lib.sh"
input=$(cat)
file=$(jq -r '.tool_input.file_path // empty' <<<"$input")
[ -n "$file" ] || exit 0

# Pipeline's own artifacts are always writable
case "$file" in *"/.claude/pipeline/"*) exit 0 ;; esac

dir=$(find_up "$file" ".claude/pipeline/state.json") || exit 0
state="$dir/.claude/pipeline/state.json"
[ "$(jq -r '.in_flight // empty' "$state")" = "developer" ] || exit 0

pattern='(\.test\.|\.spec\.|__tests__/|/tests?/)'
cfg="$dir/.claude/pipeline.config.json"
if [ -f "$cfg" ]; then
  p=$(jq -r '.test_pattern // empty' "$cfg"); [ -n "$p" ] && pattern="$p"
fi

if echo "$file" | grep -Eq "$pattern"; then
  tmp=$(mktemp)
  jq '.stage_flags.tests_written = true' "$state" > "$tmp" && mv "$tmp" "$state"
  exit 0
fi

if [ "$(jq -r '.stage_flags.tests_written // false' "$state")" != "true" ]; then
  echo "TDD red-first gate: DENIED edit to '$file'. Write or modify a failing test (matching /$pattern/) before touching implementation code." >&2
  exit 2
fi
exit 0
