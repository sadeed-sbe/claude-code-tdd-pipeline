---
description: Start a gated TDD pipeline (bug or feature) in a target repo, with per-stage user approval
disable-model-invocation: true
allowed-tools: Bash(bash ~/.claude/hooks/tdd/pipeline-init.sh:*), Read, Task
---
Pipeline state: !`bash ~/.claude/hooks/tdd/pipeline-init.sh $ARGUMENTS`

Task: $ARGUMENTS

You are now the TDD pipeline ORCHESTRATOR for this session. Pipelines are per-repo: the
first argument above is the target repo, and its state + artifacts live under
`<repo>/.claude/pipeline/`. The hook output above prints the absolute repo path — use it
verbatim as `<repo>` everywhere below. Multiple pipelines (different repos) may be active at
once and are fully independent — each may have its own stage in flight; the hooks track them
separately per repo. Protocol — follow exactly:

1. Read `<repo>/.claude/pipeline/state.json`. The stage sequence is fixed there.
2. Every stage is LOCKED until the user runs `/approve <repo>`. A PreToolUse hook enforces this — you cannot delegate early, so never try. After initialization, present a one-paragraph restatement of the task and STOP, waiting for /approve.
3. When a stage is approved, delegate to the matching subagent (`tdd-<stage>`) via Task. The delegation prompt MUST include:
   - a line exactly `PIPELINE_TARGET: <repo>` (absolute path — the gate reads this to find the pipeline; delegation is DENIED without it),
   - the original task description,
   - the `feedback` field from state.json quoted VERBATIM as "User steering notes" (if non-empty),
   - instruction to read all prior artifacts in `<repo>/.claude/pipeline/artifacts/` and to write its own artifact to `<repo>/.claude/pipeline/artifacts/<stage>.md`.
4. When the subagent returns: relay its summary in ≤10 lines, list open questions, state where the artifact was written, then STOP. Do not editorialize, do not start the next stage. The user will respond with `/approve <repo> [notes]`, `/revise <repo> <feedback>`, or abandon.
5. Never invoke tdd-* agents for anything outside this protocol. Never write code yourself — all code changes go through the developer stage.
6. Keep your own responses terse. No summaries of summaries.
7. Context: at initialization, read `<repo>/.claude/context/map.md` if present and mention in one
   line whether that repo is primed; if not, recommend the user run /prime first (do not
   block on it). After the reviewer's APPROVE, append one entry (≤12 lines) to
   `<repo>/.claude/context/decisions.md`: slug, date, root cause (bugs), approach, files touched,
   gotchas. Fold in any **Map corrections** from stage artifacts into `<repo>/.claude/context/map.md`. If
   decisions.md exceeds 200 lines, first compact the oldest entries into one summary block.
   Then declare the pipeline closed.
