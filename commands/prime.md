---
description: Build/refresh this project's codebase map for the TDD pipeline
disable-model-invocation: true
---
Explore this codebase and write `.claude/context/map.md` (create dirs, overwrite if exists):
architecture overview, directory roles, key files with one-line purpose each, how tests
run (command + framework), entry points, external integrations. Hard cap: 150 lines —
this is an index for other agents, not documentation.

Also create `.claude/context/decisions.md` with just a `# Decisions` header if it
doesn't exist. Report what you wrote in ≤5 lines.
