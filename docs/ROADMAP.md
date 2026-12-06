# Rewrite Roadmap and Requirement Tracker

Living checklist for the Godot 4.7 rewrite of `justgame`. Every item from the
original briefs is listed here with its status and the slice that owns it, so
work cannot silently disappear between waves.

Status legend: `done` (implemented and verified), `wip` (in flight), `todo`,
`blocked` (needs something external), `dropped` (explicitly decided against,
with reason).

## 1. Architecture and code quality

| Item | Status | Notes |
| --- | --- | --- |
| Layered `core` → `services`/`state` → `ui` split | done | Autoloads `Saves`, `GameState`, `App`; UI never touches `FileAccess`/`Window`. |
| Typed GDScript everywhere, no `:=` on `Variant` | done | Enforced by `--check-only` loop. |
| Legacy screens removed, all six rewritten | done | menu, team_setup, board, question, results, editor. |
| Theme generated from source of truth | done | `tools/build_theme.gd` → `src/ui/theme/ui_theme.tres`. |
| AGENTS/CLAUDE instructions, skills, commands | done | `.opencode/skills/{godot-verify,shipping}`, commands `godot-verify`, `shipping-to-merge`. |

## 2. Game rules

| Item | Status | Notes |
| --- | --- | --- |
| Dynamic quiz size 1-10 themes x 1-10 questions | done | Ragged boards allowed; defaults stay 5x5. |
| Scoring 100-1000 by column, no double scoring | done | Covered by `tools/verify_dynamic.gd`. |
| Duplicate team names disambiguated | done | Legacy bug fixed. |
| Locking answered cells, single reveal | done | Legacy bug fixed. |
| Adversarial re-audit of rules vs legacy behavior | done | `rules-audit` found 11 bugs (F1–F11) queued for hardening in Wave 2. |

## 3. Persistence and portability

| Item | Status | Notes |
| --- | --- | --- |
| Compact schema-2 JSON, atomic writes | done | Readable, diffable, ~2 KB per quiz. |
| Non-destructive legacy migration | done | `mtime+size` cache, skip identical writes. |
| Portable `data/` root beside the project/executable | done | `SaveStore` portable `data/` + `user://justgame_data` fallback. |
| Settings fields for appearance, presenter, window | done | `AppSettings` 16-key compact schema. |
| Resume of an unfinished game | wip | Wave 2 (`data/session.json` + menu button). |
| Window size/position memory | wip | Settings fields landed; wiring in `App` in Wave 2. |

## 4. Media and rich content

| Item | Status | Notes |
| --- | --- | --- |
| Inline image grammar `[[img:file\|s\|m\|l]]` | done | `src/core/rich_text.gd`; 74 assertions in `tools/verify_rich_text.gd`. |
| Images in question text, answer text, every option | wip | Grammar + 4.7.2 probe done; UI widget + screens in Wave 2. |
| Image at start/middle/end, mixed or image-only | wip | Grammar + 4.7.2 probe done; UI widget in Wave 2. |
| Media store: dedupe, downscale, WebP, LRU cache | done | `src/services/media_store.gd` (92/92 tests). |
| Media survives quiz rename/duplicate/delete | done | Transactional rename/merge/rollback + duplicate copy. |
| Single-quiz sharing as `.justquiz` bundle | done | `src/services/quiz_bundle.gd` (ZIPPacker/ZIPReader). |
| Bundle import security (zip-slip, bare names) | done | Verified in `tools/verify_media.gd`. |
| Editor UI for inserting images | todo | Wave 2. |
| Import/export UI for bundles | todo | Wave 2. |

## 5. Design system

| Item | Status | Notes |
| --- | --- | --- |
| Quiet Stage palette, tokens, type scale | done | `DesignPalette`, `DesignTokens`, `docs/DESIGN.md`. |
| Golos Text with Cyrillic, real weights | done | `GolosText-Variable.ttf` (6 weights 400–900 + Russian/Kyrgyz/Ext Cyrillic). |
| Icon set (Lucide-style, tintable) | done | 23 white-stroke 24×24 SVG icons in `assets/icons/`. |
| Theme factory buildable at runtime from settings | done | `ThemeFactory.build_for_settings` + regenerated `ui_theme.tres` (38/38). |
| Screen restyle (all six + dialogs) | todo | Wave 2, depends on design system. |
| Adaptive theming: auto/dark/light, accent, opacity | todo | Palette exists in design slice; wiring in wave 2. |
| Optional custom background image with dimming | todo | Media store + `App` backdrop. |
| Readability over any background | todo | `panel_opacity`, `background_dim`, contrast checks. |

## 6. Presentation and flow

| Item | Status | Notes |
| --- | --- | --- |
| Combined single-screen mode preserved | done | Current default behavior. |
| Operator window with controls and correct answers | todo | Wave 2 (`App` + presenter scene). |
| Player/presenter window shows only visible state | todo | Wave 2; reveal driven by host action. |
| Screen selection, presenter fullscreen | todo | Settings fields in `backend`. |
| Keyboard navigation and focus order | todo | Wave 2, informed by UI audit. |
| Clear empty/loading/error states | todo | Wave 2. |
| Russian copy consistency | todo | Wave 2 copy pass. |

## 7. Quality gates

| Item | Status | Notes |
| --- | --- | --- |
| Persistence suite | done | 82/82. |
| Dynamic quiz suite | done | 56/56. |
| Rich text suite | done | 74/74. |
| Portable/media/bundle suite | done | 92/92 (`tools/verify_media.gd`). |
| Theme verification suite | done | 38/38 (`tools/verify_theme.gd`). |
| Headless UI smoke harness | done | `tools/ui_smoke.tscn` (103 checks; 5 baseline layout bugs to fix in Wave 2). |
| Performance baseline and budgets | done | `tools/bench_perf.gd` (34 OK) + `docs/PERFORMANCE.md`. |
| Independent read-only review before merge | todo | Final gate. |
| PR to `main` | wip | Draft PR #2 on `rewrite/godot-4-7`. |

## 8. Blocked or externally constrained

| Item | Status | Reason |
| --- | --- | --- |
| Real Windows export validation | blocked | Godot export templates are not installed on this machine. |
| True dual-monitor placement test | blocked | Single display available; presenter logic is verified by viewport/state instead. |
| Automated PR checks | blocked | No CI configuration in the repository. |
