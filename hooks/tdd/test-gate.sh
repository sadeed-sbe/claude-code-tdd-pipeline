#!/usr/bin/env bash
# PreToolUse hook (matcher: Edit|Write|MultiEdit).
# Red-first enforcement: during the 'developer' stage, implementation files
# cannot be edited until at least one test file has been written/modified —
# and, when test_cmd is configured, until the suite demonstrably FAILS (proven
# red, not just a test file touched). The failing run is recorded once in
# stage_flags.red_confirmed so the suite isn't re-run on every edit.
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

# Proven-RED gate: with a configured test_cmd, the first implementation edit
# requires the suite to actually fail. A test that already passes proves nothing.
if [ "$(jq -r '.stage_flags.red_confirmed // false' "$state")" != "true" ]; then
  test_cmd=""
  [ -f "$cfg" ] && test_cmd=$(jq -r '.test_cmd // empty' "$cfg")
  if [ -n "$test_cmd" ]; then
    if out=$(cd "$dir" && eval "$test_cmd" 2>&1); then
      echo "TDD red gate: DENIED edit to '$file'. The test suite PASSES ('$test_cmd') — your new test does not fail, so it proves nothing. Make it fail against current code first." >&2
      exit 2
    fi
    tmp=$(mktemp)
    jq '.stage_flags.red_confirmed = true' "$state" > "$tmp" && mv "$tmp" "$state"
  fi
fi
exit 0
