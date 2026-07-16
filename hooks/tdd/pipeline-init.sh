#!/usr/bin/env bash
# Usage: pipeline-init.sh <repo> <bug|feature> <slug> [description...]
set -euo pipefail
. "$(dirname "$0")/_lib.sh"
repo_arg="${1:-}"; type="${2:-}"; slug="${3:-}"
if [ -z "$repo_arg" ] || [ -z "$type" ] || [ -z "$slug" ]; then
  echo "usage: /pipeline <repo> <bug|feature> <slug> <description>"; exit 1
fi
repo=$(resolve_repo "$repo_arg") || { echo "Cannot resolve repo '$repo_arg' (pass an abs path or a sibling repo name)."; exit 1; }
case "$type" in
  bug)     stages='["debugger","architect","developer","reviewer"]' ;;
  feature) stages='["architect","developer","reviewer"]' ;;
  *) echo "type must be 'bug' or 'feature'"; exit 1 ;;
esac
cfg="$repo/.claude/pipeline.config.json"
if [ -f "$cfg" ]; then
  o=$(jq -c --arg t "$type" '.stages[$t] // empty' "$cfg" 2>/dev/null || true)
  [ -n "$o" ] && [ "$o" != "null" ] && stages="$o"
fi
# Archive any previous pipeline in this repo: stale artifacts would otherwise be
# read by advance.sh as instant completion signals for the new pipeline's stages.
pdir="$repo/.claude/pipeline"
if [ -f "$pdir/state.json" ]; then
  oldslug=$(jq -r '.slug // "unknown"' "$pdir/state.json")
  hist="$pdir/history/$oldslug-$(date +%s)"
  mkdir -p "$hist"
  mv "$pdir/state.json" "$hist/"
  [ -d "$pdir/artifacts" ] && find "$pdir/artifacts" -maxdepth 1 -type f -exec mv {} "$hist/" \;
fi
mkdir -p "$repo/.claude/pipeline/artifacts"
jq -n --arg repo "$repo" --arg slug "$slug" --arg type "$type" --argjson stages "$stages" \
  '{repo:$repo, slug:$slug, type:$type, stages:$stages, completed:[], approved_stage:"", in_flight:"", stage_flags:{}, feedback:""}' \
  > "$repo/.claude/pipeline/state.json"
register_repo "$repo"
first=$(jq -r '.stages[0]' "$repo/.claude/pipeline/state.json")
echo "Pipeline '$slug' ($type) initialized."
echo "Repo: $repo"
echo "State: $repo/.claude/pipeline/state.json"
echo "Stages: $stages. First stage '$first' is LOCKED until user runs /approve $repo_arg."
