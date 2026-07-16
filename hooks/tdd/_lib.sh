#!/usr/bin/env bash
# Shared helpers for the multi-repo TDD pipeline hooks.
# Sourced by every tdd hook. No side effects on source.

TDD_HOME="$HOME/.claude/tdd"
REGISTRY="$TDD_HOME/registry"   # newline-delimited abs repo roots with pipelines

# resolve_repo <arg> [base] -> prints absolute repo root on stdout, empty + rc1 if not found.
# Accepts: absolute path, ".", or a name resolved as a sibling of base then base/<name>.
resolve_repo() {
  local arg="$1" base="${2:-$PWD}" cand
  [ -n "$arg" ] || return 1
  case "$arg" in
    /*) cand="$arg" ;;
    .)  cand="$base" ;;
    *)
      if [ -d "$(dirname "$base")/$arg" ]; then cand="$(dirname "$base")/$arg"
      elif [ -d "$base/$arg" ]; then cand="$base/$arg"
      else cand="$arg"; fi
      ;;
  esac
  [ -d "$cand" ] || return 1
  (cd "$cand" && pwd)
}

# find_up <file> <needle_relpath> -> prints nearest ancestor dir containing needle.
find_up() {
  local dir; dir="$(cd "$(dirname "$1")" 2>/dev/null && pwd)" || return 1
  while [ -n "$dir" ] && [ "$dir" != "/" ]; do
    [ -e "$dir/$2" ] && { echo "$dir"; return 0; }
    dir="$(dirname "$dir")"
  done
  return 1
}

register_repo() {
  mkdir -p "$TDD_HOME"; touch "$REGISTRY"
  grep -qxF "$1" "$REGISTRY" 2>/dev/null || echo "$1" >> "$REGISTRY"
}
