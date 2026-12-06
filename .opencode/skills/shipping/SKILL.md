---
name: shipping
description: Use when taking a justgame change from branch work to a verified commit or PR — scoping one coherent capability, running Godot verification, dispatching an independent read-only review, resolving conflicts safely, and confirming clean git hygiene.
---

# Shipping Workflow (Solo Godot Repo)

Drive a change from implementation to a verified commit/PR without skipping verification or review. Never advance a stage until the prior stage is verified with command output.

## Pipeline

```text
1. Scope & branch -> 2. Build & scoped checks -> 3. Independent review -> 4. Integrate & resolve conflicts -> 5. Authoritative verification -> 6. Commit / PR
```

### 1. Scope & Branch

- Keep **one coherent capability** per branch/PR (e.g. one screen, one core rule + its UI wiring, or one tooling change).
- Branch off the current default branch. For parallel work, isolate each branch in its own worktree under `.opencode/worktrees/<branch>` (gitignored) and assign disjoint module ownership (`src/core/`, `src/services/`+`src/state/`, individual `src/ui/screens/<screen>/`, `tools/`+`src/ui/theme/`, `docs/`).
- Confirm branch and working tree before editing.

### 2. Build & Scoped Checks

- Follow `AGENTS.md` (layer boundary `core <- services/state <- ui`, typed GDScript, no `:=` on `Variant`, `%UniqueName`, theme variations, Russian UI strings, UTF-8 no BOM).
- Never hand-edit `src/ui/theme/ui_theme.tres`; edit `tools/build_theme.gd` and regenerate it.
- Run fast `--check-only` on touched `.gd` scripts after each logical step.
- Name the main safety assumption for any behavior change (e.g. "legacy `./data` quiz JSON still parses via `QuizSet.from_variant`") and verify it.

### 3. Independent Read-Only Review

- Before finalizing non-trivial changes, dispatch the read-only `reviewer` agent with:
  - The governing requirements / acceptance criteria (pasted in full)
  - The diff range or exact changed files (not build chatter)
- Verify every reported `Critical` / `Important` finding against the actual files before fixing or dismissing it.
- Resolve all `Critical` and `Important` findings before shipping; record non-blocking `Minor` suggestions separately. Config-only or typo-only edits may skip review if noted explicitly.

### 4. Conflicts & Shared Files

If a merge/rebase hits conflicts or two branches touch the same shared file (`project.godot`, `src/services/app.gd`, `tools/build_theme.gd`):
- Snapshot a backup ref first (`git branch backup/<branch>`) so nothing can be silently lost.
- Never blanket-accept `--ours` or `--theirs`. Preserve the intent of both sides.
- Never hand-merge `src/ui/theme/ui_theme.tres` — resolve `tools/build_theme.gd` and regenerate `ui_theme.tres`.
- Confirm zero leftover conflict markers (`<<<<<<<`, `=======`, `>>>>>>>`) and inspect the diff against `backup/<branch>`.

### 5. Authoritative Verification

Run the `godot-verify` skill once on the **exact final tree** after review fixes and conflict resolution:
- Theme regeneration (if `tools/build_theme.gd` changed)
- Headless `--import` (if assets/scenes/scripts were added or renamed)
- Full `--check-only` parse loop across all `src/` and `tools/` `.gd` files
- Headless smoke run (`--headless --path . --quit-after 30`) with zero `SCRIPT ERROR`
- Manual GUI check at `960x540`, `1280x720`, `1920x1080` for UI changes (or state explicitly that interactive verification was not run)

Any code or config edit after verification invalidates the verdict — re-verify before committing/merging.

### 6. Commit, Push & PR

- Check `git status` and `git diff --stat`: confirm no `.godot/`, `*.pck`, `build/`, `testbuild/`, `data/`, or `user://` files are staged.
- Commit with Conventional Commits (`feat:`, `fix:`, `refactor:`, `chore:`, `docs:`). Never use `--no-verify`.
- If pushing, verify `HEAD == @{u}` with command output.
- In the PR / final report, include verbatim evidence: branch + SHA, files changed, `godot-verify` output, review verdict, and any unverified interactive checks. Clean up temporary backup refs and worktrees only after merge.
