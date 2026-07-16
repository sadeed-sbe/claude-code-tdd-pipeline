# TDD Pipeline Harness for Claude Code

A gated, multi-stage, multi-repo **test-driven development workflow** for
[Claude Code](https://claude.com/claude-code), built from slash commands,
subagents, and shell hooks. Every stage requires explicit user approval before it
runs, and hooks *mechanically* enforce the rules — the model cannot skip ahead,
cannot write implementation before a failing test exists, and cannot mark a stage
"done" without producing its artifact.

> Full design write-up: **[PIPELINE.md](PIPELINE.md)**.

---

## What it does

A pipeline moves a bug or feature through ordered, human-gated stages:

```
feature:  architect → developer → reviewer
bug:      debugger → architect → developer → reviewer
```

Each stage is a specialized subagent. Between stages the pipeline is **LOCKED** —
nothing happens until you run `/approve`. Hooks enforce the guarantees:

- **Stage gate** — a stage can only start when it's next in sequence *and* you've
  approved it.
- **Red-first gate** — during the developer stage, implementation edits are blocked
  until a test file has been written; with a per-repo `test_cmd` configured, the
  suite must additionally be **proven to fail** (a passing test proves nothing).
- **Green gate** — with `test_cmd`, the developer stage cannot complete while the
  suite fails; the hook blocks the agent from stopping and feeds the failures back.
- **Completion by artifact** — a stage is only "done" when its artifact file exists,
  not when the model claims it is.
- **Verdict enforcement** — the reviewer's APPROVE / REQUEST_CHANGES is machine-read
  from its artifact; a REQUEST_CHANGES cannot silently close the pipeline.
- **Lint on every edit** — optional per-repo lint command runs after each edit.

## Layout

```
├── PIPELINE.md            # full workflow documentation
├── install.sh             # installer (copies files + merges hook wiring)
├── uninstall.sh           # removes the harness, keeps your other settings
├── settings.hooks.json    # the hooks block merged into ~/.claude/settings.json
├── commands/              # slash commands  → ~/.claude/commands/
├── agents/                # tdd-* subagents → ~/.claude/agents/
└── hooks/tdd/             # enforcement + state scripts → ~/.claude/hooks/tdd/
```

## Requirements

- [Claude Code](https://claude.com/claude-code)
- [`jq`](https://jqlang.github.io/jq/) — required by every hook and command script
  (`brew install jq` / `apt-get install jq`)
- `bash`

## Install

```bash
git clone <this-repo> pipeline-harness
cd pipeline-harness
./install.sh
```

The installer:

1. Copies `commands/`, `agents/`, `hooks/tdd/`, and `PIPELINE.md` into `~/.claude/`.
2. **Merges** the hook wiring into `~/.claude/settings.json` — your existing
   `theme`, `model`, and any other hooks are preserved (a timestamped `.bak` is
   written first). Re-running is idempotent.
3. Ensures `~/.claude/tdd/` exists (the repo registry is created on first use).

Options:

```bash
./install.sh --dry-run           # show what would happen, change nothing
CLAUDE_DIR=/path ./install.sh    # install into a non-default config dir
```

Restart Claude Code afterward so the `settings.json` changes take effect.

## Usage

```bash
# start a pipeline in a target repo
/pipeline <repo> <bug|feature> <slug> <description>

# unlock the next stage (optionally with steering notes)
/approve <repo> [steering notes]

# reopen the last completed stage with mandatory feedback
/revise <repo> <feedback>

# inspect state of one or all pipelines
/pipeline-status [repo]

# prime a repo's context map first (recommended once per repo)
/prime
```

See **[PIPELINE.md](PIPELINE.md)** for the full flow, scenarios, steering levers,
per-repo config (`.claude/pipeline.config.json`), and how to modify each piece.

## Per-repo configuration (optional but recommended)

Drop a `.claude/pipeline.config.json` in a target repo to unlock the strongest
enforcement:

```json
{
  "test_cmd": "npm test --silent",
  "lint_cmd": "npx eslint --fix"
}
```

With `test_cmd` set, RED must be *proven* (the suite actually fails before
implementation edits are allowed) and GREEN is *verified* (the developer stage
cannot complete until the suite passes). Without it, enforcement falls back to
file-pattern + artifact checks. See PIPELINE.md §5 for all keys.

## Uninstall

```bash
./uninstall.sh              # or --dry-run first
```

Removes the installed commands, agents, hooks and docs, and strips the harness's
hook entries from `settings.json` (your other settings and hooks are kept, with a
timestamped backup). Per-repo pipeline state is left untouched.

## Notes

- The harness is machine-agnostic: every script resolves paths from `$HOME/.claude`
  and its own location, so nothing is hardcoded to a particular user.
- The repo **registry** (`~/.claude/tdd/registry`) is per-machine runtime state
  listing your local repo paths — it is intentionally **not** shipped here.
