---
description: Redo the last completed TDD pipeline stage in a repo with feedback
disable-model-invocation: true
allowed-tools: Bash(bash ~/.claude/hooks/tdd/pipeline-revise.sh:*), Read, Task
---
!`bash ~/.claude/hooks/tdd/pipeline-revise.sh $ARGUMENTS`

Usage: `/revise <repo> <feedback>`. The hook output above names the target repo (absolute path) and the reopened stage.

Read `<repo>/.claude/pipeline/state.json` and re-delegate NOW to the reopened stage's subagent. The Task prompt MUST include a line `PIPELINE_TARGET: <repo>` (absolute path). The `feedback` field contains the user's revision notes — quote them VERBATIM at the top of the delegation prompt, and instruct the subagent to overwrite its previous artifact in `<repo>/.claude/pipeline/artifacts/`.

Note: feedback is passed through the shell — avoid apostrophes/quotes (write "do not" not "don't"), or the command will break.
