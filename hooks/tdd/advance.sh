#!/usr/bin/env bash
# SubagentStop hook: completes any in-flight stage whose artifact now exists.
# SubagentStop carries no agent identity and can fire on intermediate yields, so we
# do NOT try to identify "the" agent. Instead we scan every registered pipeline and
# treat the stage artifact as the completion signal (agents write it LAST):
#   - in_flight set AND artifacts/<stage>.md present & non-empty => complete + announce.
#   - otherwise leave the pipeline untouched (not done yet, or killed — recover by
#     re-approving). State is never destroyed on a stop.
# This is idempotent and lets independent pipelines run in parallel.
set -uo pipefail
. "$(dirname "$0")/_lib.sh"
cat >/dev/null  # drain stdin

[ -f "$REGISTRY" ] || exit 0

while IFS= read -r repo; do
  [ -n "$repo" ] || continue
  state="$repo/.claude/pipeline/state.json"
  [ -f "$state" ] || continue
  inflight=$(jq -r '.in_flight // empty' "$state")
  [ -n "$inflight" ] || continue
  artifact="$repo/.claude/pipeline/artifacts/$inflight.md"
  [ -s "$artifact" ] || continue

  tmp=$(mktemp)
  jq '.completed += [.in_flight] | .in_flight="" | .stage_flags={} | .feedback=""' "$state" > "$tmp" && mv "$tmp" "$state"

  slug=$(jq -r '.slug // ""' "$state")
  next=$(jq -r '(.stages - .completed)[0] // empty' "$state")
  if [ -n "$next" ]; then
    echo "TDD pipeline [$slug @ $repo]: stage '$inflight' complete. Artifact: $artifact — next stage '$next' is LOCKED until the user runs /approve $repo (or /revise $repo <feedback> to redo '$inflight')."
  else
    echo "TDD pipeline [$slug @ $repo]: final stage '$inflight' complete. Pipeline finished."
  fi
done < "$REGISTRY"
exit 0
