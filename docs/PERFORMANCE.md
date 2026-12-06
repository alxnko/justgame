# Performance Baseline & Optimization Plan

This document records the measured performance baseline for `justgame` (Godot `4.7.2-stable`, `1280x720` base viewport, `GL Compatibility`), defines per-area budgets, distinguishes **already implemented** optimizations from **proposed** work, and prioritizes next steps strictly by measured impact.

## 1. How to Run the Benchmark

All commands run from the repository root (PowerShell 5.1; override `$env:GODOT_BIN` if Godot is installed elsewhere):

```powershell
$Godot = if ($env:GODOT_BIN) { $env:GODOT_BIN } else { "C:\Godot\Godot_v4.7.2-stable_win64_console.exe" }

# 1. Ensure imported resources (.godot/imported) exist
& $Godot --headless --path . --import

# 2. Static parse check for the benchmark script
& $Godot --headless --path . --check-only --script res://tools/bench_perf.gd

# 3. Run the full headless benchmark suite
& $Godot --headless --path . --script res://tools/bench_perf.gd
```

The suite isolates all disk writes under `user://__bench__/` (with `override_legacy_dirs = true`) and deletes that directory before exiting.

### Standalone Headless Startup Measurement (PowerShell)

To measure external process wall-clock startup outside `OS.execute`:

```powershell
$Godot = if ($env:GODOT_BIN) { $env:GODOT_BIN } else { "C:\Godot\Godot_v4.7.2-stable_win64_console.exe" }
$times = @()
for ($i = 1; $i -le 3; $i++) {
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    $p = Start-Process -FilePath $Godot -ArgumentList @('--headless', '--path', (Get-Location).Path, '--quit-after', '2') -NoNewWindow -Wait -PassThru
    $sw.Stop()
    $times += [math]::Round($sw.Elapsed.TotalMilliseconds, 3)
}
$sorted = $times | Sort-Object
Write-Host ("Runs: {0} | Median: {1} ms" -f ($times -join ', '), $sorted[1])
```

## 2. Measured Baseline

### Test Environment

- **OS:** Windows 10 (`10.0.19045`)
- **Godot:** `4.7.2-stable (official)`
- **CPU:** Intel Core i5-4460 @ 3.20 GHz (4 logical cores)
- **Renderer / Mode:** Headless (`DisplayServer: headless`); project targets `GL Compatibility`

### Benchmark Results (`tools/bench_perf.gd`)

| Section | Benchmark | Status | Iters | Median (ms) | Mean (ms) | Min..Max (ms) | Notes |
|---|---|---|---:|---:|---:|---:|---|
| Theme | `ui_theme.tres` cold load | OK | 20 | 13.548 | 13.655 | 12.998..14.553 | 69,891 B, 52 types (`CACHE_MODE_IGNORE`) |
| Theme | `ui_theme.tres` warm load | OK | 200 | 0.004 | 0.004 | 0.003..0.005 | `CACHE_MODE_REUSE` hit |
| Theme | `build_theme.gd` in-process | SKIP | - | - | - | - | Preload OK; extends `SceneTree` and runs `ResourceSaver.save()` + `quit()` in `_init()` |
| QuizSet | `create_default()` (5x5) | OK | 500 | 0.110 | 0.114 | 0.109..0.274 | 25 questions |
| QuizSet | `new_blank()` (5x5) | OK | 500 | 0.090 | 0.092 | 0.089..0.190 | 25 blank questions |
| QuizSet | `clone()` (5x5) | OK | 500 | 0.115 | 0.118 | 0.113..0.257 | Deep copy |
| QuizSet | `clone()` (10x10) | OK | 200 | 0.427 | 0.458 | 0.423..0.812 | 100 questions deep copy |
| QuizSet | `validate_structure()` (10x10) | OK | 500 | 0.017 | 0.018 | 0.016..0.157 | Structural draft check |
| QuizSet | `validate()` / `is_playable()` (10x10) | OK | 200 | 0.300 | 0.313 | 0.297..0.489 | Full playability check |
| QuizSet | `to_dict` / `from_variant` (5x5) | OK | 200 | 0.217 | 0.222 | 0.215..0.421 | Dict roundtrip |
| QuizSet | `to_dict` / `from_variant` (10x10) | OK | 100 | 0.848 | 0.881 | 0.836..1.253 | Dict roundtrip |
| QuizSet | `JSON.stringify` (10x10) | OK | 200 | 0.443 | 0.462 | 0.440..0.718 | 23,204 bytes compact |
| QuizSet | `JSON.parse` (10x10) | OK | 200 | 0.822 | 0.865 | 0.801..1.381 | 23,204 bytes compact |
| QuizSet | JSON stringify+parse (10x10) | OK | 100 | 2.358 | 2.478 | 2.119..4.611 | Full `to_dict` + `stringify` + `parse` + `from_variant` |
| SaveStore | `save_quiz` (1x 5x5) | OK | 15 | 3.345 | 3.406 | 1.991..4.351 | 15 atomic disk writes |
| SaveStore | `save_quiz` (1x 10x10) | OK | 15 | 11.862 | 11.722 | 2.897..15.280 | 15 atomic disk writes |
| SaveStore | `save_quiz` (50x 5x5 batch) | OK | 3 | 95.385 | 96.252 | 91.820..101.551 | Total for 50 atomic writes (~1.91 ms/quiz) |
| SaveStore | `list_quizzes` (50, cold cache) | OK | 5 | 55.793 | 64.915 | 54.289..104.094 | `n=50`, 50 misses (~1.12 ms/quiz) |
| SaveStore | `list_quizzes` (50, warm cache) | OK | 15 | 19.164 | 19.680 | 16.430..24.877 | `n=50`, 50 hits (~0.38 ms/quiz; 2.9x faster) |
| SaveStore | `load_quiz` (5x5, cold) | OK | 30 | 1.024 | 1.081 | 0.989..1.557 | Disk read + JSON parse + clone |
| SaveStore | `load_quiz` (5x5, warm hit) | OK | 200 | 0.285 | 0.305 | 0.273..0.998 | 200/200 hits (stat + clone; 3.6x faster) |
| SaveStore | `save_settings` (actual write) | OK | 20 | 2.664 | 2.719 | 1.434..3.435 | 20 atomic writes |
| SaveStore | `save_settings` (unchanged skip) | OK | 50 | 0.674 | 0.712 | 0.643..1.525 | 50 skipped writes (read + compare) |
| SaveStore | `load_settings` | OK | 50 | 0.309 | 0.316 | 0.296..0.459 | Disk read + JSON parse |
| RichText | `parse` 2000-ch (0 tokens) | OK | 300 | 0.007 | 0.007 | 0.006..0.048 | `len=2000`, 1 run |
| RichText | `parse` 2000-ch (1 token) | OK | 300 | 0.020 | 0.021 | 0.019..0.068 | `len=2000`, 3 runs |
| RichText | `parse` 2000-ch (5 tokens) | OK | 300 | 0.067 | 0.073 | 0.065..0.405 | `len=2000`, 11 runs |
| RichText | `parse` 2000-ch (20 tokens) | OK | 300 | 0.242 | 0.264 | 0.231..0.562 | `len=2000`, 41 runs |
| RichText | `refs_from_quiz` (10x10 all imgs) | OK | 50 | 11.479 | 11.648 | 10.563..13.839 | 600 fields, 600 unique image refs |
| Session | `configure` (5 teams, 10x10) | OK | 500 | 0.024 | 0.027 | 0.023..0.148 | 5 teams initialized |
| Session | 100 answers + scoring + rank | OK | 100 | 0.994 | 1.099 | 0.939..1.966 | 100 `open_question` + `resolve_current` + `ranked_teams` |
| NodeTree | `board.tscn` instantiate (off-tree) | OK | 50 | 0.389 | 0.425 | 0.374..0.843 | 16 static nodes |
| NodeTree | `question_screen.tscn` (off-tree) | OK | 50 | 0.736 | 0.770 | 0.725..1.073 | 31 static nodes |
| NodeTree | `board`/`question` in-tree `_ready()` | SKIP | - | - | - | - | `_ready()` requires live `GameState` + `App` autoload nodes (absent under `--script` `SceneTree`) |
| NodeTree | 10x10 board dynamic nodes (off-tree) | OK | 30 | 6.463 | 6.588 | 5.692..7.797 | 148 nodes (5 `TeamScoreRow` + 10 headers + 100 buttons) |
| Startup | headless `--quit-after 2` (`OS.execute`) | OK | 3 | 878.710 | 871.514 | 848.709..887.123 | 3 runs wall-clock |

### External Startup Measurement (`Start-Process` + `Stopwatch`)

Running `godot --headless --path <worktree> --quit-after 2` via PowerShell `Start-Process` (3 runs):

- **Run 1:** `1065.421 ms`
- **Run 2:** `1009.579 ms`
- **Run 3:** `1019.061 ms`
- **Median:** **`1019.061 ms`** (`min 1009.579 ms`, `max 1065.421 ms`)

The ~140 ms delta vs `OS.execute` (`878.710 ms` median) is PowerShell `Start-Process` wrapper overhead.

## 3. Per-Area Performance Budgets

Target interactive frame time at 60 FPS is **16.67 ms**. For one-shot operations (boot, saves, fades), budgets reflect perceived responsiveness on mid-range desktop hardware (i5-4460 class).

| Area | Target Budget | Measured Baseline | Status | Notes |
|---|---:|---:|---|---|
| **Startup (headless `--quit-after 2`)** | <= 1,500 ms | 879 ms (`OS.execute`) / 1,019 ms (`Start-Process`) | Within budget | Engine + autoloads (`Saves`, `GameState`, `App`) + `ui_theme.tres` (13.5 ms) + `menu.tscn` |
| **Screen transition (CPU work during fade)** | <= 16.67 ms (1 frame) | 0.39–6.85 ms (board/question); 19.2–55.8 ms (Menu/Editor with 50 quizzes) | Watch (Menu/Editor at 50+ quizzes) | `App.goto()` adds an intentional ~253 ms fade envelope (100 ms fade-in + 2 frames + 120 ms fade-out) |
| **Board build (10x10 max, 5 teams)** | <= 16.67 ms | 6.85 ms (`0.389 ms` scene + `6.463 ms` dynamic nodes) | Within budget | 161 total nodes (16 static + 145 dynamic); runs once per return to board |
| **Question render (current plain text/choice)** | <= 8.0 ms | 0.74 ms (`question_screen.tscn`) + ~0.2 ms (4 choice buttons) | Well within budget | Will increase once inline images (`RichText` + decode) are added to `src/ui/` |
| **Save / load — single quiz** | <= 25 ms save / <= 5 ms load | 3.35 ms (5x5) / 11.86 ms (10x10) save; 1.02 ms cold / 0.29 ms warm load | Within budget | Atomic `.tmp` + flush + rename on Windows NTFS |
| **Save / load — 50-quiz library list** | <= 16.67 ms warm / <= 80 ms cold | 19.16 ms warm / 55.79 ms cold (up to 104 ms first hit) | Slightly over warm budget | Dominated by 100 Windows stat calls (`get_size` + `get_modified_time`) + 50 full `clone()`s |
| **Save / load — settings** | <= 5 ms | 2.66 ms write / 0.67 ms skipped / 0.31 ms read | Within budget | Debounced at 400 ms via `SaveStore.schedule_settings_save()` |

## 4. Biggest Observed Costs

1. **Engine + project startup (`~879–1019 ms`)**
   - Mostly fixed Godot 4.7 process startup, script/autoload loading, and `ui_theme.tres` cold parse (`13.55 ms` for 69.9 KB / 111 sub-resources). `App` also preloads all 6 screen `.tscn` files at startup (`App.SCENES`), which shifts scene parse cost from transitions into boot (good trade-off for a small 6-screen app).
2. **`SaveStore.list_quizzes()` at 50 quizzes (`55.79 ms` cold, `19.16 ms` warm)**
   - Even with a 100% cache hit rate, `list_quizzes()` takes `19.16 ms` for 50 quizzes:
     - Per file, `_load_quiz_internal()` makes two separate filesystem stat queries (`FileAccess.get_size()` + `FileAccess.get_modified_time()`), totaling 100 Win32 calls (~11–13 ms on Windows NTFS).
     - Each cache hit calls `cached_quiz.clone()` (50 x `0.115 ms` = ~5.8 ms for 5x5; ~21.4 ms if all 50 quizzes were 10x10).
     - Both `menu.gd` (`list_playable_quizzes()`) and `editor.gd` (`_refresh_quiz_list()`) then run `quiz.is_playable()` (full validation) across all 50 cloned quizzes just to render a title list!
3. **`SaveStore.save_quiz()` atomic flush on NTFS (`3.35 ms` for 5x5, `11.86 ms` for 10x10; `95.39 ms` for 50)**
   - Cost is dominated by filesystem I/O (`open` + `flush` + `close` + `rename`, plus the preceding `existing == payload` full-file read), not GDScript serialization (`to_dict` + `JSON.stringify` for 10x10 is only ~0.85 ms). Acceptable for explicit user saves; would only be a problem if called rapidly.
4. **10x10 `RichText.refs_from_quiz()` (`11.48 ms` worst case, 600 fields)**
   - Runs `_token_regex.search_all()` + `_file_regex.search()` on every field (`text`, `answer`, and all 4 `options`), allocating `RichTextRun` objects even when only filenames are needed. Still fine for occasional media-GC or preloading on quiz open, but must never be called per keystroke.
5. **10x10 Board rebuild (`6.85 ms` off-tree; 161 total nodes)**
   - `App.goto()` calls `get_tree().change_scene_to_packed()`, destroying and rebuilding `board.tscn` (`0.39 ms`) and all 145 dynamic nodes (`6.46 ms`) on every `Question -> Board` return. Well inside 16.67 ms today, but scales linearly with cell count.
6. **Code-inspected hotspot (not yet in micro-bench): `editor.gd` on 10x10 quizzes**
   - `editor.gd._load_quiz_into_editor()` eagerly instantiates all `ThemeEditor` tabs and all `QuestionEditor` cards up front. Each `QuestionEditor` is 22 nodes (including `TextEdit`, 5 `LineEdit`s, 2 `OptionButton`s), so a 10x10 quiz creates **~2,300+ live UI nodes** simultaneously even though only 1 tab is visible.
   - `editor.gd._on_editor_changed()` calls `_update_editor_state()` synchronously on **every keystroke**, which executes `_write_ui_to_working()` across all 100 `QuestionEditor` widgets plus `_working_quiz.validate()` (`0.30 ms` pure model validation + widget text reads across 600 inputs).

## 5. Prioritized Optimization Plan

### Status Summary of Key Techniques

| Technique | Status | Priority | Expected Gain | Risk |
|---|---|---|---|---|
| **Save debounce (settings)** | **Already implemented** | Done | Coalesces rapid slider/color/dropdown bursts into 1 write (`SaveStore.schedule_settings_save()`, 0.4 s + exit flush + identical-payload skip) | Low (verified by `verify_persistence.gd`) |
| **Theme caching** | **Already implemented** | Done | Loaded once at boot by Godot (`13.55 ms` cold -> `0.004 ms` warm `ResourceLoader` hit); no runtime rebuilds | None |
| **Avoiding per-frame allocations** | **Already achieved / N/A** | Done | Zero `_process()` / `_physics_process()` loops exist anywhere in `src/` | None |
| **1. Lightweight quiz list metadata & playability caching** | **Proposed** | **P1 (High)** | `list_quizzes(50)` warm: `19.2 ms` -> `< 2 ms` (~10x); avoids 50 full deep clones + 50 `validate()` calls on Menu/Editor open | Low — keep `load_quiz(id)` returning an isolated clone; cache `{id, title, summary, playable, mtime, size}` alongside the full entry in `SaveStore` |
| **2. Editor keystroke debounce + lazy theme tabs** | **Proposed** | **P1 (High)** | Eliminates 100-question widget scrape + `validate()` per keystroke; cuts 10x10 editor open nodes from ~2,300 to ~240 (1 active tab) | Medium — must preserve `_dirty` tracking, tab labels, and `_write_ui_to_working()` before save/switch |
| **3. Texture cache (LRU `ImageTexture` store)** | **Proposed (pre-emptive)** | **P2 (Required when inline media UI lands)** | Prevents repeated disk reads and 5–30 ms image decodes when reopening questions or previewing in editor (`src/core/rich_text.gd` exists, UI rendering not wired yet) | Low — cap cache size (e.g. 32–64 MB / 64 textures) and evict on quiz switch to bound VRAM on GL Compatibility |
| **4. Deferred / background image decode** | **Proposed (pre-emptive)** | **P2 (Required when inline media UI lands)** | Moves WebP/PNG `Image.load_from_file()` + resize off the main thread (`WorkerThreadPool`) or warms during board display using `RichText.refs_from_quiz()` | Medium — thread lifecycle + main-thread `ImageTexture.create_from_image()` handoff + cancellation on rapid navigation |
| **5. `RichText` fast-path for plain strings** | **Proposed** | **P3 (Low-Medium)** | Early `if not text.contains("[[img:"):` check avoids regex scan and `RichTextRun` churn in `refs_from_quiz()` / `has_images()` on plain quizzes (saves ~5–8 ms on 600-field plain scans) | Very low — pure static check in `src/core/rich_text.gd`, covered by `tools/verify_rich_text.gd` |
| **6. Board cell pooling / persistent Board screen** | **Proposed** | **P3 (Low)** | Cuts `Question -> Board` CPU rebuild on 10x10 from `6.85 ms` to `< 0.5 ms` by updating only the answered button, scoreboard scores, and turn chip | Medium — changes `App.goto()` lifecycle from stateless `change_scene_to_packed()`; keep stateless unless fade times shrink or profiler shows hitches |
| **7. `RichTextLabel` reuse** | **Proposed (pre-emptive)** | **P4 (Low / defer)** | Saves `RichTextLabel` node teardown/recreation once inline media replaces plain `Label` on `QuestionScreen` | Low-Medium — only meaningful if `QuestionScreen` is kept alive instead of recreated by `change_scene_to_packed()`; currently `question_screen.tscn` uses `Label` (`0.74 ms` total) |

### Detailed Notes on Top Proposals

#### P1.1 — Lightweight Quiz Summary Index in `SaveStore`
- **Problem:** `Menu._reload_quizzes()` and `Editor._refresh_quiz_list()` only need `id`, `title`, `summary_text()`, and `is_playable()`, yet call `list_playable_quizzes()` / `list_quizzes()`, which deep-clones every `QuizSet` on disk and re-runs `validate()` on all 50 sets (`19.2 ms` warm, `55.8 ms` cold, scaling linearly with library size and 10x10 quizzes).
- **Change:** Add a read-only summary method (e.g., `list_quiz_summaries()`) backed by `_quiz_cache` that stores precomputed `playable: bool` and `summary: String` per cache entry and skips `clone()` until the user actually clicks Play or selects a quiz in the editor. Optionally skip re-statting unchanged entries within a short TTL or rely on `SaveStore`'s own invalidation for internal writes while keeping mtime checks on explicit refresh.
- **Expected gain:** `19.2 ms` -> `< 2 ms` warm at 50 quizzes (even larger win for libraries of 10x10 quizzes where 50 clones alone cost `21.4 ms`).

#### P1.2 — Editor Keystroke Validation Debounce & Lazy Tab Population
- **Problem:** In `src/ui/screens/editor/editor.gd`, every character typed triggers `_write_ui_to_working()` across all themes/questions and full `_working_quiz.validate()`. Opening a 10x10 quiz also builds all 10 `ThemeEditor` tabs (100 `QuestionEditor`s, ~2,300+ nodes) eagerly.
- **Change:** (a) Debounce `_update_editor_state()` validation by ~150–250 ms (marking `_dirty = true` immediately so unsaved-change prompts and `Ctrl+S` stay instant, and flushing before save/tab switch); (b) populate `ThemeEditor` question widgets lazily when a tab is first selected (or sync only the active tab on edit).
- **Expected gain:** Sub-millisecond typing latency on 10x10 quizzes and ~10x fewer nodes instantiated when opening a 10x10 quiz in the editor.

#### P2.1 & P2.2 — Inline Media Pipeline (`ImageTexture` Cache + Deferred Decode)
- **Current state:** `src/core/rich_text.gd` parses `[[img:<file>|s|m|l]]` tokens and extracts quiz-wide refs (`refs_from_quiz()`), and `tools/build_theme.gd` defines `RichTextLabel` defaults, **but no UI screen renders images yet**.
- **Design when wiring inline media:**
  - Introduce a media cache service (under `src/services/`, keeping `src/ui/` free of `FileAccess`) with an LRU `ImageTexture` cache keyed by `(quiz_id, file, target_size_bucket)` and a hard memory cap (e.g., 48 MB).
  - Decode `Image` files off the main thread via `WorkerThreadPool.add_task()` and upload `ImageTexture` on the main thread when ready (showing a lightweight placeholder in the meantime).
  - Optionally warm the cache for the current quiz's refs (via `RichText.refs_from_quiz()`) asynchronously while players view the board.

## 6. What NOT to Optimize (Too Small to Matter)

Honest accounting of measurements that are already negligible and should **not** be complicated for micro-gains:

- **`GameSession` rules & scoring (`0.024 ms` configure, `0.994 ms` for an entire 100-question game):** ~10 microseconds per answer. Zero optimization needed.
- **`QuizSet` pure-model operations (`0.09–0.43 ms`):** `create_default()` (`0.11 ms`), `new_blank()` (`0.09 ms`), `clone()` 5x5 (`0.115 ms`) / 10x10 (`0.427 ms`), `validate_structure()` 10x10 (`0.017 ms`), `validate()` 10x10 (`0.300 ms`). Only worth avoiding when multiplied 50x in a loop (P1.1) or per keystroke (P1.2).
- **Single-field `RichText.parse()` (`0.007–0.242 ms` for 2,000 chars):** Even a 2,000-character question with 20 inline image tokens parses in a quarter of a millisecond.
- **`question_screen.tscn` instantiation (`0.736 ms`, 31 static nodes):** Already < 5% of one frame.
- **Ad-hoc `StyleBoxFlat.new()` overrides in `board.gd`, `question_screen.gd`, `team_score_row.gd`, `toast.gd`:** Run once per screen load or toast (< 0.05 ms each). Only worth cleaning up for visual/theme consistency, not for performance.
- **`ui_theme.tres` loading (`13.55 ms` once at startup, `0.004 ms` warm):** Already cached by Godot for the lifetime of the process.
- **Per-frame CPU work:** No `_process()` or `_physics_process()` methods exist in `src/`; idle frame cost is effectively zero outside short UI `Tween`s.

## 7. Remaining Measurement Gaps & Risks

- **Headless vs GPU frame profiling:** `tools/bench_perf.gd` runs under `DisplayServer: headless`, so it does not measure GL Compatibility draw calls, font atlas glyph rasterization (Cyrillic `Ubuntu-Regular.ttf` at multiple sizes), `ScrollContainer` clip/layout passes, or `GradientTexture2D` (512x512 radial backdrop) upload/fill cost on low-end GPUs.
- **In-tree `_ready()` & layout cost:** Because `--script` `SceneTree` runs without mounted `GameState`/`App` autoload nodes, `board.tscn` and `question_screen.tscn` were measured off-tree (plus off-tree construction of the 148 dynamic 10x10 board nodes). Actual first-frame `GridContainer` layout + text shaping for 10x10 headers/buttons should be spot-checked in the Godot profiler with a real window (`960x540`, `1280x720`, `1920x1080`).
- **Media decode timings are unmeasured until assets exist:** Once real WebP/PNG/JPEG quiz attachments are supported in `src/ui/`, extend `tools/bench_perf.gd` with a media decode + texture upload benchmark using representative image dimensions (e.g. 512px, 1080px, 4K).
- **Windows antivirus / Defender variance:** Notice cold `list_quizzes(50)` maxed at `104.09 ms` (and earlier `422.7 ms` on cold OS cache) while steady median was `55.79 ms`. Real-world save/list latency on Windows can spike 2–5x under real-time file scanning, reinforcing the value of P1.1 (minimizing per-file touches on warm lists).
