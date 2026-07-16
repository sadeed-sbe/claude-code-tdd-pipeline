#!/usr/bin/env bash
# Usage: pipeline-revise.sh <repo> <feedback...> — reopen the last completed stage and approve a re-run.
set -euo pipefail
. "$(dirname "$0")/_lib.sh"
repo_arg="${1:-}"
[ -n "$repo_arg" ] || { echo "usage: /revise <repo> <feedback>"; exit 1; }
shift || true
repo=$(resolve_repo "$repo_arg") || { echo "Cannot resolve repo '$repo_arg'."; exit 1; }
state="$repo/.claude/pipeline/state.json"
[ -f "$state" ] || { echo "No active pipeline in $repo."; exit 1; }
last=$(jq -r '.completed[-1] // empty' "$state")
[ -n "$last" ] || { echo "No completed stage to revise in $repo."; exit 1; }
[ -n "${*:-}" ] || { echo "usage: /revise <repo> <feedback> — feedback is required."; exit 1; }
tmp=$(mktemp)
jq --arg n "$*" '.completed=.completed[:-1] | .approved_stage=(.stages-.completed)[0] | .feedback=$n' "$state" > "$tmp" && mv "$tmp" "$state"
# Archive the stale artifact: advance.sh treats artifact-exists as the completion
# signal, so leaving the old one in place would complete the redo prematurely
# (SubagentStop can fire on intermediate yields before the agent rewrites it).
artifact="$repo/.claude/pipeline/artifacts/$last.md"
[ -f "$artifact" ] && mv "$artifact" "$artifact.prev"
echo "Stage '$last' reopened and APPROVED for re-run in $repo. Feedback recorded — inject verbatim."
echo "Re-delegate tdd-$last now. The Task prompt MUST contain a line: PIPELINE_TARGET: $repo"
