#!/usr/bin/env bash
# Usage: pipeline-status.sh [repo]
# With a repo arg: print that pipeline's state. Without: print every registered pipeline.
set -uo pipefail
. "$(dirname "$0")/_lib.sh"

show() {
  local state="$1"
  [ -f "$state" ] || return 0
  jq -r '"repo=\(.repo // "?") slug=\(.slug) type=\(.type) completed=\(.completed|join(",")) next=\((.stages-.completed)[0] // "DONE") in_flight=\(.in_flight // "")"' "$state"
}

repo_arg="${1:-}"
if [ -n "$repo_arg" ]; then
  repo=$(resolve_repo "$repo_arg") || { echo "Cannot resolve repo '$repo_arg'."; exit 1; }
  show "$repo/.claude/pipeline/state.json"
  exit 0
fi

[ -f "$REGISTRY" ] || { echo "no active pipelines"; exit 0; }
found=0
while IFS= read -r repo; do
  [ -n "$repo" ] || continue
  state="$repo/.claude/pipeline/state.json"
  [ -f "$state" ] || continue
  show "$state"; found=1
done < "$REGISTRY"
[ "$found" = 1 ] || echo "no active pipelines"
