# TDD Pipeline — How It Works

A gated, multi-stage, multi-repo TDD workflow built from **slash commands** (`~/.claude/commands/`),
**subagents** (`~/.claude/agents/`), and **shell hooks** (`~/.claude/hooks/tdd/`), wired together
through `~/.claude/settings.json`. Every stage requires explicit user approval before it runs, and
hooks *mechanically* enforce the rules — the model cannot skip ahead even if it wants to.

---

## 1. The pieces

### Slash commands (`~/.claude/commands/`)

| Command | What it does |
|---|---|
| `/pipeline <repo> <bug\|feature> <slug> <description>` | Initializes a pipeline in the target repo (runs `pipeline-init.sh`), turns the session into the **orchestrator**. First stage starts LOCKED. |
| `/approve <repo> [steering notes]` | Unlocks the next stage (runs `pipeline-approve.sh`), records optional steering notes, then tells Claude to delegate to the stage's subagent NOW. |
| `/revise <repo> <feedback>` | Reopens the **last completed** stage with mandatory feedback and auto-approves a re-run (runs `pipeline-revise.sh`). |
| `/pipeline-status [repo]` | Prints state of one or all registered pipelines (runs `pipeline-status.sh`). |
| `/prime` | Explores the **current** repo and writes `.claude/context/map.md` (≤150-line codebase index: architecture, directory roles, key files, test commands, entry points) and creates `.claude/context/decisions.md`. This is the context-priming step agents read first, so they don't re-explore the codebase every stage. |

All pipeline commands have `disable-model-invocation: true` — only the user can trigger them; Claude cannot self-approve.

### Subagents (`~/.claude/agents/`)

| Agent | Model | Tools | Role |
|---|---|---|---|
| `tdd-debugger` | opus-4-8 | Read, Grep, Glob, Bash | Root-cause isolation only (bug pipelines). Reproduces, traces to file:line, notes blast radius. **Never fixes.** Writes `artifacts/debugger.md`. |
| `tdd-architect` | fable-5 | Read, Grep, Glob (read-only) | ADR-style plan: approach + rejected alternative, exhaustive file list, **test plan the developer must write first**, risks, out-of-scope. Writes `artifacts/architect.md`. |
| `tdd-developer` | opus-4-8 | Read, Write, Edit, Bash, Grep, Glob | Strict red-green-refactor against the architect's plan. Must paste RED failure output. Writes `artifacts/developer.md`. |
| `tdd-reviewer` | opus-4-8 | Read, Grep, Glob, Bash (read-only edits) | Reviews diff vs plan: correctness, test quality, slop scan, conventions. Verdict APPROVE / REQUEST_CHANGES. Writes `artifacts/reviewer.md`. |

Every pipeline agent's prompt says: read `.claude/context/map.md` + `decisions.md` FIRST, only grep for what they don't cover, and report stale-map fixes under **Map corrections** in its artifact.

### Hooks (`~/.claude/hooks/tdd/`, wired in `~/.claude/settings.json`)

| Hook | Event / matcher | Enforces |
|---|---|---|
| `gate-subagent.sh` | **PreToolUse** on `Task\|Agent` | The hard gate. Blocks any `tdd-*` delegation unless: the prompt contains `PIPELINE_TARGET: <abs repo>`, that repo has a `state.json`, the stage is the next-in-sequence, AND `approved_stage` matches. On success it *consumes* the approval and marks the stage `in_flight`. Exit 2 = denied, with a message telling Claude why. |
| `test-gate.sh` | **PreToolUse** on `Edit\|Write\|MultiEdit` | Red-first: while the `developer` stage is in flight in the repo owning the edited file, implementation edits are DENIED until at least one **test file** was written (default pattern `(\.test\.|\.spec\.|__tests__/|/tests?/)`, overridable per repo). With `test_cmd` configured, the first implementation edit additionally requires the suite to **demonstrably fail** (proven RED — a passing test proves nothing); the failing run is recorded once in `stage_flags.red_confirmed`. Pipeline artifacts are always writable. |
| `lint-format.sh` | **PostToolUse** on `Edit\|Write\|MultiEdit` | Runs the repo's `lint_cmd` (from `.claude/pipeline.config.json`) on every edited file; non-zero output is fed back to Claude to fix immediately. No config = no-op. |
| `advance.sh` | **SubagentStop** (any) | Completion detector. Scans every registered pipeline; if a stage is `in_flight` and its artifact file exists and is non-empty, it marks the stage completed, clears flags/feedback, and announces the next LOCKED stage. Two extra checks: the **developer** stage cannot complete while the suite fails (`test_cmd` is run; on failure the hook exits 2, blocking the agent from stopping and feeding the failures back — GREEN is machine-verified), and the **reviewer** stage's verdict is machine-read from its artifact (REQUEST_CHANGES → pipeline announced as NOT closed; missing verdict → manual-inspect warning). Artifact-as-signal makes it idempotent and safe across parallel pipelines. |
| `pipeline-init/approve/revise/status.sh` | Run by the slash commands (not events) | State mutation: create state, approve next stage + store feedback, pop last completed stage + re-approve with feedback, print state. To keep artifact-as-signal sound, `init` archives any previous pipeline in the repo to `pipeline/history/<slug>-<ts>/`, and `revise` renames the reopened stage's stale artifact to `<stage>.md.prev` — otherwise `advance.sh` would see the old artifact and complete the redo prematurely. |
| `_lib.sh` | sourced by all | `resolve_repo` (abs path / `.` / sibling-repo name), `find_up`, `register_repo` (appends to `~/.claude/tdd/registry`). |

### State & storage

**Global (`~/.claude/`):**
- `tdd/registry` — newline list of absolute repo roots that have pipelines. `advance.sh` and `pipeline-status.sh` iterate this.
- `settings.json` — hook wiring (see §5).

**Per repo (`<repo>/.claude/`):**
- `pipeline/state.json` — the single source of truth: `{repo, slug, type, stages, completed, approved_stage, in_flight, stage_flags, feedback}`.
- `pipeline/artifacts/<stage>.md` — one artifact per stage; each stage reads all prior ones. Doubles as the completion signal. A revised stage's old artifact is kept as `<stage>.md.prev`.
- `pipeline/history/<slug>-<ts>/` — previous pipelines in this repo, archived automatically by `pipeline-init.sh`.
- `pipeline.config.json` *(optional)* — per-repo overrides: custom `stages` per type, `test_pattern`, `test_cmd`, `lint_cmd`.
- `context/map.md` — codebase map written by `/prime`; read first by every agent.
- `context/decisions.md` — append-only log; after each reviewer APPROVE the orchestrator adds a ≤12-line entry (slug, date, root cause, approach, files, gotchas) and folds **Map corrections** back into `map.md`. Compacted when >200 lines.

---

## 2. Flow — feature pipeline (3 stages)

```
/pipeline <repo> feature <slug> <description>
        │  pipeline-init.sh writes state.json {stages:[architect,developer,reviewer]}
        │  orchestrator restates task, checks map.md exists (suggests /prime if not), STOPS
        ▼
   ── LOCKED ──  user: /approve <repo> [steering notes]
        │  approve.sh sets approved_stage=architect, feedback=notes
        │  Claude delegates Task→tdd-architect (prompt must carry PIPELINE_TARGET)
        │  gate-subagent.sh verifies order+approval, consumes it, sets in_flight=architect
        ▼
   ARCHITECT  reads map.md/decisions.md → writes artifacts/architect.md
        │  SubagentStop → advance.sh sees artifact → completed+=[architect]
        │  orchestrator relays ≤10-line summary, STOPS
        ▼
   ── LOCKED ──  user: /approve  (or /revise <repo> <feedback> to redo architect)
        ▼
   DEVELOPER  reads architect.md → RED (test-gate.sh blocks impl edits until a
        │     test file is touched — and, with test_cmd, until the suite provably
        │     FAILS) → GREEN (with test_cmd, advance.sh refuses to complete the
        │     stage until the suite passes) → REFACTOR → writes developer.md
        │     every edit also runs lint-format.sh (PostToolUse)
        ▼
   ── LOCKED ──  user: /approve
        ▼
   REVIEWER   diffs code vs plan → verdict → writes reviewer.md
        │
        ├─ REQUEST_CHANGES → user typically /revise (reopen developer with the findings)
        └─ APPROVE → orchestrator appends entry to context/decisions.md,
                     folds Map corrections into map.md, declares pipeline closed
```

### Scenario (feature)
> `/pipeline payments-api feature PAY-142-fx-limits "Add per-user FX daily limit checks"`
1. State created; architect LOCKED. Orchestrator restates the task and stops.
2. `/approve payments-api use the existing limits table, no new migration` — steering notes stored in `feedback`, injected **verbatim** into the architect's prompt.
3. Architect writes plan incl. the failing tests to write first. Summary relayed.
4. `/approve payments-api` — developer starts. It tries to edit `src/service/fx.js` first → **test-gate DENIES** → it writes `src/tests/fx.spec.js`, shows the RED run, then implements, runs the suite.
5. `/approve payments-api` — reviewer checks the diff against the plan. If it flags a blocker, `/revise payments-api fix finding 2, the limit check misses same-day timezone edge` reopens the developer stage. On APPROVE the decision is logged and the pipeline closes.

---

## 3. Flow — bug pipeline (4 stages)

Same machinery with **debugger** prepended: `debugger → architect → developer → reviewer`.

```
/pipeline <repo> bug <slug> <description>
   ── LOCKED ── /approve ──▶ DEBUGGER  reproduce → root cause file:line → blast radius
                                → writes debugger.md (NO fix proposals)
   ── LOCKED ── /approve ──▶ ARCHITECT plan MUST address debugger's root cause, not symptoms
   ── LOCKED ── /approve ──▶ DEVELOPER regression test first (red) → minimal fix (green)
   ── LOCKED ── /approve ──▶ REVIEWER  "would these tests have caught the original bug?"
                                → APPROVE → decisions.md entry (includes root cause) → closed
```

### Scenario (bug)
> `/pipeline notification-service bug NOTIF-77-dup-push "Users receive duplicate push notifications on retry"`
1. `/approve notification-service` — debugger reproduces, traces the duplicate to a missing idempotency key at `src/queue/consumer.js:88`, notes blast radius (all retried jobs), suggests where the regression test lives.
2. `/approve notification-service` — architect designs the smallest fix around that root cause and specifies the failing regression test.
3. If you disagree with the plan: `/revise notification-service use the message id as the key, not a new uuid column` — pops architect from `completed`, re-approves it, feedback quoted verbatim at the top of the re-delegation, old artifact archived as `.prev`.
4. `/approve` → developer (red-first enforced) → `/approve` → reviewer → APPROVE → closed.

---

## 4. Steering — the three levers

1. **`/approve <repo> <notes>`** — steer *forward*: notes are saved in `state.json.feedback` and the orchestrator must quote them **verbatim** as "User steering notes" in the subagent's prompt. Agents treat them as constraints, not suggestions. Cleared automatically when the stage completes.
2. **`/revise <repo> <feedback>`** — steer *backward*: reopens the last completed stage (feedback mandatory), auto-approves the re-run, and archives the previous artifact as `<stage>.md.prev`. Chain it to go further back (each call pops one stage) — but note feedback is a single field that each call **replaces**, so put everything relevant in the last call. Only revise between stages, never while one is in flight.
3. **Abandon** — just stop approving. State is never destroyed on a stop; a killed/incomplete stage is recovered by re-approving (the approval was consumed, so `/approve` again re-arms it).

Caveat baked into the commands: notes/feedback pass through the shell — avoid apostrophes/quotes ("do not", not "don't").

Why you can trust the gates: the model *cannot* start a stage early (gate-subagent), *cannot* write implementation before tests during the developer stage (test-gate), *cannot* leave lint errors behind (lint-format), and stage completion is detected from the artifact file, not from the model's claims (advance). With `test_cmd` configured the enforcement tightens further: RED must be *proven* by an actually-failing suite before implementation edits are allowed, GREEN must be *proven* by a passing suite before the developer stage can complete, and the reviewer's verdict is read from the artifact — a REQUEST_CHANGES cannot silently "finish" the pipeline.

---

## 5. Configuration & how to modify it

**Hook wiring — `~/.claude/settings.json`:**
```json
"hooks": {
  "PostToolUse": [{ "matcher": "Edit|Write|MultiEdit", "hooks": [lint-format.sh] }],
  "PreToolUse":  [{ "matcher": "Task|Agent",          "hooks": [gate-subagent.sh] },
                  { "matcher": "Edit|Write|MultiEdit", "hooks": [test-gate.sh] }],
  "SubagentStop":[{ "matcher": "",                     "hooks": [advance.sh] }]
}
```
Remove an entry to disable that enforcement globally (e.g. drop the `test-gate.sh` block to stop red-first enforcement). Changes to settings.json need a session restart to take effect.

**Per-repo overrides — `<repo>/.claude/pipeline.config.json`** (optional):
```json
{
  "stages": {
    "bug":     ["debugger", "architect", "developer", "reviewer"],
    "feature": ["architect", "developer", "reviewer"]
  },
  "test_pattern": "(\\.test\\.|\\.spec\\.|__tests__/|/tests?/)",
  "test_cmd": "npm test --silent",
  "lint_cmd": "npx eslint --fix"
}
```
- `stages.<type>` — reorder/add/remove stages per repo (stage names must match `tdd-<name>` agents).
- `test_pattern` — what test-gate counts as "a test file" (extended regex).
- `test_cmd` — enables **proven-RED** (test-gate runs it and requires failure before the first implementation edit) and **verified-GREEN** (advance runs it and blocks developer-stage completion until it passes). Run from the repo root; keep it fast and quiet (the hooks time out at 600s). Without it, enforcement falls back to file-pattern + artifact-only (the pre-`test_cmd` behaviour).
- `lint_cmd` — enables the PostToolUse lint hook; run per edited file from the repo root.

**Behaviour changes:**
- Stage behaviour / models / tools → edit `~/.claude/agents/tdd-*.md` frontmatter and body.
- Orchestrator protocol (approval etiquette, decisions.md logging) → `~/.claude/commands/pipeline.md`.
- Gate logic itself → the scripts in `~/.claude/hooks/tdd/` (shared helpers in `_lib.sh`).
- New stage: create `~/.claude/agents/tdd-<stage>.md`, add the stage name to `pipeline-init.sh`'s defaults (or a repo's `pipeline.config.json`), and add it to the allowlist in `gate-subagent.sh` (line ~16).
- Deregister a repo: delete its line from `~/.claude/tdd/registry` and remove `<repo>/.claude/pipeline/`.

**Recommended session start in a new repo:** run `/prime` once (and re-run when the map goes stale) — pipelines work without it, but every agent then re-explores the codebase from scratch.
