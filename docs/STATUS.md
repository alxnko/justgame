# Status Ledger

Single page that answers "is it done, and how do we know?". Update it at the end
of every wave. Anything not listed here is not being tracked.

Branch: `rewrite/godot-4-7` · Draft PR: [#2](https://github.com/alxnko/justgame/pull/2)

## Verified on the current tree

Every line is a command that was actually run on the integrated tree, not a
subagent's claim.

| Check | Result |
| --- | --- |
| `--headless --path . --import` | exit 0, no errors |
| `--headless --path . --quit-after 30` | exit 0, zero `SCRIPT ERROR` / `ERROR` |
| `tools/verify_persistence.gd` | 82/82 |
| `tools/verify_dynamic.gd` | 56/56 |
| `tools/verify_rich_text.gd` | 74/74 |
| `tools/verify_media.gd` | 92/92 |
| `tools/verify_media_e2e.gd` | 108/108 (images in question, answer and every option survive save → bundle → delete → import → render) |
| `tools/verify_theme.gd` | 38/38 |
| `tools/verify_components.gd` | 40/40 |
| `tools/ui_smoke.tscn` | 103/103 at 960x540, 1280x720, 1920x1080 (2 environment skips, repeated runs stable) |

Test roots are now unique per process (`user://__*_<pid>`). All git worktrees
share one `user://justgame` folder, so fixed roots let parallel agents delete
each other's fixtures; that produced fake failures and fake passes.

## Requirement ledger

Status values: **done** (implemented and verified here), **in flight** (slice
running), **open** (known, not started), **blocked** (needs something external).

### Migration and architecture

| Requirement | Status | Evidence |
| --- | --- | --- |
| Godot 3 project migrated to 4.7.2 | done | Full layered rewrite, legacy scenes removed |
| Modular layers, no UI file/window access | done | `core` → `services`/`state` → `ui`; `App`/`Saves` own I/O and windows |
| Typed GDScript, no `:=` on Variant | done | `--check-only` on pure scripts + full boot compile |
| Legacy saves still load and upgrade | done | 82/82 persistence, legacy in-place upgrade |
| No legacy bugs carried over | done | Double scoring, cell locking, hardcoded 25, duplicate names, dropped redirects fixed |

### Gameplay

| Requirement | Status | Evidence |
| --- | --- | --- |
| 2-5 teams | done | 56/56 dynamic, UI smoke with 2 and 5 teams |
| Dynamic quiz size 1-10 x 1-10, ragged | done | 56/56 dynamic |
| Scoring 100-1000, turn order, ties | done | 56/56 dynamic; adversarial audit findings folded into core |
| Undo / host score adjust / early finish | in flight | `GameSession` API lands; board wiring is the board slice |
| Resume an unfinished game | done | Session snapshot in `Saves`; menu shows "Продолжить" when resumable |

### Content

| Requirement | Status | Evidence |
| --- | --- | --- |
| Images in question, answer, every option | done | `RichText` grammar + 108/108 e2e incl. rendering |
| Image at start/middle/end, mixed, image-only | done | 74/74 rich text + 108/108 e2e |
| Image size variants s/m/l | done | 74/74, 40/40 components |
| Media dedupe, downscale, WebP, cache | done | 92/92 media |
| Media survives rename/duplicate/delete | done | 92/92 media |
| Share one quiz as `.justquiz` | done | 92/92 media + bundle roundtrip |
| Bundle import security | done | zip-slip, bare names, hidden names rejected |
| Editor image insertion UI | in flight | editor slice |

### Portability and appearance

| Requirement | Status | Evidence |
| --- | --- | --- |
| Portable `data/` beside the game, `user://` fallback | done | media/persistence suites |
| Quizzes, images and settings travel together | done | portable layout + bundle |
| Adaptive theming: auto/dark/light, accent, opacity | done | `ThemeFactory.build_for_settings`, verified contrast |
| Custom background image with dimming | done | app shell, media store copy |
| Readable on any background | done | contrast assertions in `verify_theme` |
| Window size/position memory | done | `App` geometry memory |

### Presentation

| Requirement | Status | Evidence |
| --- | --- | --- |
| Combined single-screen mode preserved | done | default path, all smoke cases |
| Dual-window presenter (players see only game) | in flight | `PresentationService` + presenter scene slice |
| Host sees answers, players only after reveal | in flight | question slice `set_host_mode` + `reveal_answer`; presenter mirrors |
| Presenter independent scale, screen choice | in flight | settings fields exist; wiring in presenter slice |
| Keyboard navigation across screens | in flight | per-screen slices |

### Quality and polish

| Requirement | Status | Evidence |
| --- | --- | --- |
| Quiet Stage design system | done | 38/38 theme, `docs/DESIGN.md` |
| All six screens restyled | in flight | question + menu + team setup merged; board/results/editor running |
| Visual + usability verdict | in flight | independent review running with screenshots |
| Design v2 fixes from that verdict | open | starts the moment the verdict lands |
| Performance budgets | done | `tools/bench_perf.gd`, `docs/PERFORMANCE.md` |
| Low CPU at idle | done | `low_processor_mode`, Dummy physics |
| Independent final review before merge | open | last gate |
| PR ready for review | open | after the gate |

## In flight

| Slice | Model | Owns |
| --- | --- | --- |
| results + menu fit polish | deepseek-v4.1-flash | `src/ui/screens/results`, `src/ui/screens/menu` |

## Merged slices (this wave)

Question, menu, team setup, board, results, editor, presenter and the real demo
quiz are integrated and verified. The independent UI/UX audit produced a
blocker list; the fixed items so far: invisible turn chip, 90px team inputs,
10x10 board scrolling at 1280x720, Russian plural in the menu, and placeholder
demo content.

## Open integration work (mine)

1. Verify the presenter against a live session in the merged tree (`F10`, screen
   choice, fullscreen, reveal gating, single-monitor preview) and check the
   settings dialog controls end to end.
2. Visual pass on the merged screens at three resolutions with screenshots;
   fix what the geometry gate cannot see.
3. Reconcile the smoke harness with lazy editor tabs and the presenter preview.
4. Final independent review, then mark PR #2 ready.

## Merge plan

The PR already targets `main` (`baseRefName: main`, `headRefName: rewrite/godot-4-7`,
currently `MERGEABLE`, draft). Nothing merges until every gate below is green on
the final tree.

1. **All slices merged into the branch.** Verified by a worktree audit that hashes
   every file in each worktree against the integrated tree: the only differences
   allowed are slices still marked in flight. Last audit: board, editor and
   presenter only.
2. **Full suite on the merged branch**: import, boot, persistence, dynamic, rich
   text, media, media e2e, theme, components, UI smoke at three resolutions.
3. **Presenter exercised against a live session** (open, sync, reveal gating,
   close), plus the single-monitor preview path.
4. **Visual pass** on every screen at three resolutions, with the design-v2
   blockers fixed.
5. **Independent read-only review** of the final diff, findings closed.
6. **Mark PR ready and merge into `main`** with a single squashed commit
   describing the rewrite. The branch history stays on `rewrite/godot-4-7` for
   archaeology.
7. **Post-merge check on `main`**: re-run the suite from a fresh checkout of
   `main` so the merge result is verified, not just the branch.

Rollback: the merge commit on `main` can be reverted as a unit; the branch is
kept, so no work is lost by reverting.

## Blocked on this machine

| Item | Why | What would unblock it |
| --- | --- | --- |
| Real Windows export | Godot export templates not installed | install templates, then export and launch the `.exe` |
| True dual-monitor placement | one display | run on the user's two-screen setup |
| Readability from 3-5 m on a projector | no projector | check on the real venue hardware |
| Automated PR checks | no CI configured | add a workflow running the suite above |

These are environmental, not ignored: each has a named verification step for the
first machine that can run it.
