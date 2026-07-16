#!/usr/bin/env bash
# Usage: pipeline-approve.sh <repo> [steering notes...]
set -euo pipefail
. "$(dirname "$0")/_lib.sh"
repo_arg="${1:-}"
[ -n "$repo_arg" ] || { echo "usage: /approve <repo> [notes]"; exit 1; }
shift || true
repo=$(resolve_repo "$repo_arg") || { echo "Cannot resolve repo '$repo_arg'."; exit 1; }
state="$repo/.claude/pipeline/state.json"
[ -f "$state" ] || { echo "No active pipeline in $repo. Run /pipeline first."; exit 1; }
next=$(jq -r '(.stages - .completed)[0] // empty' "$state")
[ -n "$next" ] || { echo "Pipeline in $repo already complete."; exit 0; }
notes="${*:-}"
tmp=$(mktemp)
jq --arg s "$next" --arg n "$notes" '.approved_stage=$s | .feedback=$n' "$state" > "$tmp" && mv "$tmp" "$state"
echo "APPROVED stage '$next' for $repo.${notes:+ Steering notes recorded (inject verbatim into the subagent prompt).}"
echo "Delegate tdd-$next now. The Task prompt MUST contain a line: PIPELINE_TARGET: $repo"
