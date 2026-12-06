# Save Format & Persistence Architecture

All persistence in `justgame` is owned by the `Saves` autoload (`src/services/save_store.gd`, `class_name SaveStore`). UI screens never access `FileAccess` or `DirAccess` directly.

## Storage Layout

```text
user://
├── settings.json           # Application preferences (compact JSON)
└── quizzes/
    └── <id>.json           # User quizzes (compact schema-2 JSON)
```

- Encoding: UTF-8 without BOM, compact JSON (`JSON.stringify(data)` — no indentation, `sort_keys = true`, no trailing newline).
- Quiz IDs are sanitized by `SaveStore.make_id(title)` (which delegates to `_safe_id()`): strips whitespace, optional `.json` suffix, forbidden Windows/POSIX path characters (`< > : " / \ | ? * \n \r \t`), `..`, trailing dots/spaces, and caps length at 80 characters (falling back to `"набор"` if empty).

## Current Schema (Schema 2)

### Quiz File (`user://quizzes/<id>.json`)

Formatted below for readability; stored on disk as a single compact line with keys in deterministic alphabetical order:

```json
{
  "schema": 2,
  "title": "Демо-набор",
  "version": "1.0.0",
  "themes": [
    {
      "name": "Тема 1",
      "questions": [
        {
          "type": "text",
          "text": "Сколько всего вопросов?",
          "answer": "25"
        },
        {
          "type": "choice",
          "text": "Какая это тема?",
          "options": ["1", "2", "3", "4"],
          "correct": 0
        }
      ]
    }
  ]
}
```

- Structure constraints (`QuizSet.validate_structure()`): non-empty `title`, `1..10` themes (`QuizSet.MIN_THEMES..MAX_THEMES`), and `1..10` questions per theme (`QuizTheme.MIN_QUESTIONS..MAX_QUESTIONS`; ragged counts across themes are allowed). Unfinished drafts (including drafts with duplicate theme names or empty questions) that satisfy structure validation can be saved and edited; `Saves.list_playable_quizzes()` restricts the main menu to quizzes passing full content validation (`QuizSet.is_playable()`, which also requires non-empty case-insensitively unique theme names and valid questions). New blank quizzes and the built-in demo default to 5×5.
- The quiz `id` is derived from the filename (`<id>.json`) and is not duplicated inside the JSON payload.

### Settings File (`user://settings.json`)

```json
{
  "background": "141722ff",
  "fullscreen": false,
  "last_quiz_id": "",
  "team_count": 2,
  "ui_scale": 1.0
}
```

- `background`: 8-digit RGBA hex (`Color.to_html(true)`).
- `ui_scale`: clamped to `[0.8, 1.4]`.
- `team_count`: clamped to `[2, 5]`.

## Legacy Formats & Conversion Matrix

All legacy formats remain readable. When a valid legacy (or pre-optimization pretty-printed) file is opened, `SaveStore` converts it **in place** to compact schema-2 JSON on a best-effort basis without emitting `quizzes_changed` during load.

| Source | Input Shape | Loaded By | In-Place / Migration Action |
| :--- | :--- | :--- | :--- |
| Legacy array quiz | `[version, [theme_name, q1..q5] ×5]` or `[[theme_name, q1..q5] ×5]` | `QuizSet.from_variant()` | Rewritten in place as compact schema-2 dict (`title` defaults to filename basename) |
| Legacy dict quiz | Dictionary missing `"schema"`, `schema != 2`, or extra `"id"` key | `QuizSet.from_variant()` | Rewritten in place as compact schema-2 dict |
| Legacy question shapes | `{"type": 0, "text", "answer": "..."}` or `{"type": 1, "text", "answer": [...], "correct": N}` or `{"type": 1, "options": [...], "correct": N}` | `QuestionData.from_variant()` | Rewritten as `"type": "text"` or `"type": "choice"` with `"options"` + `"correct"` |
| Pre-optimization pretty schema-2 | Tab/newline-formatted schema-2 JSON | `load_quiz()` / `load_settings()` | Compacted in place on first open; subsequent opens perform 0 writes |
| Legacy settings | `{"color": {"r": f, "g": f, "b": f}}` or partial settings dict | `AppSettings.from_variant()` | Rewritten in place as compact 5-key settings JSON |
| Legacy `./data` directory | `data/settings`, `data/settings.json`, `data/*.json` (executable dir, project dir, `res://data` in editor) | `_migrate_legacy_data()` on startup | Converted to compact schema-2 in `user://`; never overwrites existing `user://` files; idempotent; `settings.json` is never imported as a quiz |
| Corrupt JSON / invalid structure | Syntax error, empty file, wrong theme/question count | `load_quiz()` / `load_settings()` | **Never rewritten** — left untouched on disk; skipped by `list_quizzes()` |

## Compact JSON vs. Binary / Compression

We intentionally use **compact UTF-8 JSON** (`JSON.stringify(data)`) instead of zstd/gzip or Godot binary serialization (`ConfigFile`, `Resource`, `var_to_bytes`) for these reasons:

1. **Filesystem block floor**: A full 25-question quiz is **2,249 bytes** in compact JSON (down from **3,508 bytes** pretty-printed, **-35.9%**) and `settings.json` is **111 bytes** (down from **127 bytes**, **-12.6%**). Standard NTFS/ext4/APFS allocation units are **4,096 bytes (4 KB)**, so compressing a ~2.2 KB file to ~900 bytes saves **0 bytes on disk** while adding codec framing overhead and breaking direct inspection.
2. **Human-readability, shareability, and safety**: Players and educators share and inspect `.json` quiz packs directly. Plain UTF-8 JSON avoids binary format lock-in, Godot version coupling, and untrusted `Object` deserialization risks.
3. **Deterministic diffing and skip-identical writes**: `JSON.stringify(data)` sorts keys deterministically, enabling an exact string comparison against the existing file to skip no-op writes completely.

### Measured Storage Sizes (`tools/verify_persistence.gd`)

| Payload | Pretty (`\t`) | Compact | Delta |
| :--- | ---: | ---: | ---: |
| Default 25-question quiz (`QuizSet.create_default()`) | 3,508 B | 2,249 B | **-35.9%** |
| Legacy pretty array quiz → compact schema-2 | 3,852 B | 3,187 B | **-17.3%** |
| App settings (`AppSettings`) | 127 B | 111 B | **-12.6%** |

## Atomic Write Guarantees & Write Amplification

### Atomic Write Flow (`SaveStore._write_json`)

1. Ensure the target directory exists.
2. Serialize once via `JSON.stringify(data)`.
3. **Skip identical writes**: if the target file already exists and its text equals the serialized payload, increment `save_stats["skipped"]` and return `OperationResult.success()` with **0 disk writes**.
4. Write the full payload to `<path>.tmp`, call `flush()`, check `file.get_error()`, and `close()`.
5. Replace `<path>` via `DirAccess.rename_absolute(<path>.tmp, <path>)`.
   - Verified on Windows (Godot 4.7.2): `DirAccess.rename_absolute` atomically overwrites an existing target file with exit code `OK`.
   - Defense-in-depth fallback: if a filesystem rejects rename-over-existing, `_replace_file_atomically()` moves the existing file to `<path>.bak`, renames `<path>.tmp` into place, removes `.bak`, and restores `.bak` if the replacement fails.
6. On any failure, `<path>.tmp` is deleted via `_cleanup_temp_file()` so partial temp files are never left behind, and `OperationResult.failure(...)` is returned with a Russian diagnostic message.

### Case-Only Rename on Windows

When `save_quiz(quiz, previous_id)` detects a case-only rename (`previous_id.to_lower() == target_id.to_lower()` and `previous_id != target_id`), it renames the file to the new casing before writing, skips deleting `previous_id` (which would delete the renamed file on case-insensitive NTFS), and rolls back the rename if the write fails. Creating a *new* quiz whose ID collides case-insensitively with an existing file is rejected.

### Settings Write Debouncing

High-frequency UI controls (`App.set_ui_scale()`, `App.set_background_color()`, and `menu.gd`'s `_on_quiz_selected()`) call `Saves.schedule_settings_save()`, which arms a one-shot `0.4s` timer (`PROCESS_MODE_ALWAYS`) to coalesce bursts (e.g., 25 slider drag events → 1 disk write). Discrete actions (`App.set_fullscreen()`, `App.reset_settings()`, menu play/team-slider drag end) call `Saves.save_settings()` immediately, which cancels any pending timer. Pending debounced writes are flushed automatically via `Saves.flush_settings()` on `NOTIFICATION_WM_CLOSE_REQUEST`, `_exit_tree()`, and `NOTIFICATION_PREDELETE`.

## Read Cache Decision & Measured Benchmarks

We benchmarked `list_quizzes()` on 100 generated 25-question compact quizzes on Windows (Godot 4.7.2 console, headless, `tools/verify_persistence.gd`):

| Operation (100 quizzes) | Measured Time | Notes |
| :--- | ---: | :--- |
| Atomic compact save ×100 | **194.7 – 222.8 ms** | ~1.9–2.2 ms/quiz |
| `list_quizzes()` uncached (warm OS FS cache) | **112.4 – 143.2 ms** | 100 reads + JSON parses + validations |
| `list_quizzes()` cached (`mtime + size` + `clone()`) | **33.0 – 39.7 ms** | **3.3x – 3.6x faster** (~78–103 ms saved) |

Because the cache saves **>80 ms** (well above the 10 ms threshold) on 100 quizzes, `SaveStore` keeps an in-memory `(mtime, size, path, id) -> QuizSet` cache with airtight invalidation:

- **Independent clones**: every cache hit returns `cached_quiz.clone()`, so caller mutations never corrupt cached state.
- **Explicit invalidation**: `save_quiz()`, `delete_quiz()`, `_migrate_legacy_data()`, and `set_storage_root()` explicitly invalidate affected entries (case-insensitively for Windows safety); `list_quizzes()` prunes entries for files no longer on disk.
- **Racy-second guard (Git's racy-clean rule)**: `FileAccess.get_modified_time()` has 1-second resolution. `SaveStore` only inserts an entry into `_quiz_cache` when `mtime < int(Time.get_unix_time_from_system())`. If an external tool overwrites a file within the same second with the exact same byte length, it is never served stale from cache.

## Failure Behavior & Diagnostics

- **Corrupt quiz files**: left untouched on disk, skipped by `list_quizzes()`, error recorded in `Saves.last_error`.
- **Corrupt `settings.json`**: left untouched on disk; `load_settings()` returns default `AppSettings.new()`.
- **Failed in-place legacy upgrade** (e.g., read-only file): logs a `push_warning(...)`, leaves the file intact, and still returns the successfully loaded `QuizSet` / `AppSettings` (best-effort).
- **Failed `save_quiz()` / `save_settings()`**: cleans up `.tmp`, rolls back any case-only rename, preserves the previous file intact, and returns `OperationResult.failure(russian_message)`.
- **Diagnostics**: `Saves.save_stats` tracks `writes`, `skipped`, `bytes_written`, `upgraded`, `cache_hits`, and `cache_misses`.
- **Verification**: run `godot --headless --path . --script res://tools/verify_persistence.gd` (isolated in `user://__persistence_test__/`, automatically cleaned up).
