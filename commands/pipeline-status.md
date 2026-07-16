---
description: Show TDD pipeline progress across all active repos (or one)
disable-model-invocation: true
allowed-tools: Bash(bash ~/.claude/hooks/tdd/pipeline-status.sh:*), Read
---
State: !`bash ~/.claude/hooks/tdd/pipeline-status.sh $ARGUMENTS`

Summarize each pipeline in ≤2 lines: repo, slug, type, completed stages, next locked stage, whether it is in flight. Nothing else.
