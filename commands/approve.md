---
description: Approve the next TDD pipeline stage in a repo, optionally with steering notes
disable-model-invocation: true
allowed-tools: Bash(bash ~/.claude/hooks/tdd/pipeline-approve.sh:*), Read, Task
---
!`bash ~/.claude/hooks/tdd/pipeline-approve.sh $ARGUMENTS`

Usage: `/approve <repo> [steering notes]`. The hook output above names the target repo (absolute path) and approved stage.

Read `<repo>/.claude/pipeline/state.json` and delegate NOW to the subagent for the approved stage (`tdd-<approved_stage>`), following the orchestrator protocol. The Task prompt MUST include a line `PIPELINE_TARGET: <repo>` (absolute path), the task, the `feedback` field verbatim as user steering notes, and instructions to read prior artifacts in and write to `<repo>/.claude/pipeline/artifacts/`.

Note: steering notes are passed through the shell — avoid apostrophes/quotes in them (e.g. write "do not" not "don't"), or they will break the command.
