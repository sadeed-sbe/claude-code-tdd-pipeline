#!/usr/bin/env bash
# PreToolUse hook (matcher: Task|Agent).
# Hard gate: blocks delegation to tdd-* subagents unless the target pipeline's
# stage is next-in-sequence AND explicitly approved via /approve. Multi-repo:
# the target pipeline is named by a `PIPELINE_TARGET: <abs repo>` line in the prompt.
# Pipelines are independent — multiple may be in flight at once.
set -uo pipefail
. "$(dirname "$0")/_lib.sh"

input=$(cat)
tool=$(jq -r '.tool_name // empty' <<<"$input")
case "$tool" in Task|Agent) ;; *) exit 0 ;; esac

agent=$(jq -r '.tool_input.subagent_type // empty' <<<"$input")
case "$agent" in
  tdd-debugger|tdd-architect|tdd-developer|tdd-reviewer) ;;
  *) exit 0 ;;  # not a pipeline agent — allow
esac
stage="${agent#tdd-}"

prompt=$(jq -r '.tool_input.prompt // empty' <<<"$input")
target=$(printf '%s\n' "$prompt" | sed -n 's/.*PIPELINE_TARGET:[[:space:]]*\([^[:space:]]*\).*/\1/p' | head -1)
if [ -z "$target" ]; then
  echo "TDD gate: DENIED. A tdd-$stage delegation must include a line 'PIPELINE_TARGET: <abs repo path>' in the Task prompt so the gate resolves the right pipeline." >&2
  exit 2
fi

repo=$(resolve_repo "$target" 2>/dev/null || true)
state="$repo/.claude/pipeline/state.json"
if [ -z "$repo" ] || [ ! -f "$state" ]; then
  echo "TDD gate: DENIED. No pipeline state found for PIPELINE_TARGET '$target'." >&2
  exit 2
fi

expected=$(jq -r '(.stages - .completed)[0] // empty' "$state")
approved=$(jq -r '.approved_stage // empty' "$state")
if [ -z "$expected" ]; then
  echo "TDD gate: DENIED. Pipeline in $repo already complete." >&2; exit 2
fi
if [ "$stage" != "$expected" ]; then
  echo "TDD gate: DENIED. Next stage in $repo is '$expected', not '$stage'. Stages run in order." >&2; exit 2
fi
if [ "$approved" != "$stage" ]; then
  echo "TDD gate: DENIED. Stage '$stage' in $repo not approved. Tell the user to run /approve $target (optionally with steering notes)." >&2; exit 2
fi

# Consume the approval and mark the stage in-flight. advance.sh (SubagentStop) will
# complete it once its artifact exists — no global pointer, so pipelines run independently.
tmp=$(mktemp)
jq --arg s "$stage" '.approved_stage="" | .in_flight=$s' "$state" > "$tmp" && mv "$tmp" "$state"
exit 0
