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

  # GREEN gate: the developer stage cannot complete while the test suite fails.
  # Requires test_cmd in .claude/pipeline.config.json; without it, artifact-only
  # completion (previous behaviour) applies. exit 2 blocks the subagent from
  # stopping and feeds the failures back to it to fix.
  if [ "$inflight" = "developer" ]; then
    cfg="$repo/.claude/pipeline.config.json"
    test_cmd=""
    [ -f "$cfg" ] && test_cmd=$(jq -r '.test_cmd // empty' "$cfg")
    if [ -n "$test_cmd" ]; then
      if ! out=$(cd "$repo" && eval "$test_cmd" 2>&1); then
        { echo "TDD green gate: developer stage in $repo cannot complete — test suite is FAILING ('$test_cmd'):"
          echo "$out" | tail -20
          echo "Fix the failures. The stage completes when the suite passes and the artifact exists."
        } >&2
        exit 2
      fi
    fi
  fi

  tmp=$(mktemp)
  jq '.completed += [.in_flight] | .in_flight="" | .stage_flags={} | .feedback=""' "$state" > "$tmp" && mv "$tmp" "$state"

  slug=$(jq -r '.slug // ""' "$state")
  next=$(jq -r '(.stages - .completed)[0] // empty' "$state")
  if [ -n "$next" ]; then
    echo "TDD pipeline [$slug @ $repo]: stage '$inflight' complete. Artifact: $artifact — next stage '$next' is LOCKED until the user runs /approve $repo (or /revise $repo <feedback> to redo '$inflight')."
  elif [ "$inflight" = "reviewer" ]; then
    # Machine-read the reviewer's verdict instead of trusting "final stage done".
    if grep -qiE 'REQUEST_CHANGES' "$artifact"; then
      echo "TDD pipeline [$slug @ $repo]: reviewer verdict is REQUEST_CHANGES — pipeline NOT closed. Relay the findings, then the user runs /revise $repo <feedback> to reopen the developer stage."
    elif grep -qiE '\bAPPROVED?\b' "$artifact"; then
      echo "TDD pipeline [$slug @ $repo]: reviewer verdict APPROVE. Pipeline finished — append the decisions.md entry and fold in Map corrections."
    else
      echo "TDD pipeline [$slug @ $repo]: reviewer stage complete but NO explicit verdict (APPROVE/REQUEST_CHANGES) found in $artifact — inspect it manually before closing."
    fi
  else
    echo "TDD pipeline [$slug @ $repo]: final stage '$inflight' complete. Pipeline finished."
  fi
done < "$REGISTRY"
exit 0
