---
description: Ship the current justgame change — review, verify, commit, push, and open/merge the PR
---

Use the `shipping` skill (load it with the `skill` tool, id: `shipping`) and execute its full pipeline on the current working tree.

Scope: $ARGUMENTS

Start by establishing facts with command output: `git status --short`, `git branch --show-current`, `git log --oneline -5`, and `git diff --stat`. If no scope is given, infer one coherent capability from the diff and state it before proceeding.

Requirements:
- Never claim green without verbatim verification output.
- Run an independent read-only review before the final verification.
- Resolve every Critical/Important finding, or explain why it is invalid with file evidence.
- Do not bypass hooks (`--no-verify`) and do not stage generated/runtime data.
- If the scope is ready and checks pass, commit with a Conventional Commit, push, and open the PR (or merge only when explicitly requested). Include the PR URL and head SHA in the final report.
