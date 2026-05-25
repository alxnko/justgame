# Code Quality Fixes Design

## Goal
Improve code quality, safety, and performance in `global/game.gd` and `global/saves.gd` following GDScript 2.0 best practices.

## Architecture & Changes

### global/game.gd
1. **Safety Guards**:
    - In `openQu(qtheme, qu)`, add checks:
        - `qtheme` is within `data` array bounds.
        - `qu` is within `data[qtheme].questions` array bounds.
2. **Performance**:
    - Add `total_qu_count: int` variable.
    - Calculate `total_qu_count` once in `openGame`.
    - Use `total_qu_count` in `nextQu` instead of recalculating.
3. **Idiomatic Branching**:
    - Replace `if qunow.type == 0` and `if qunow.type == 1` with `match qunow.type:`.
4. **Type Safety**:
    - Add type hints to all variables (e.g., `var TeamCount: int = 2`).
    - Add type hints to function signatures (e.g., `func openGame(datac: Variant, teamc: int) -> void`).

### global/saves.gd
1. **Safety**:
    - In `isValidSave(fname)`, check `FileAccess.file_exists(dataDir + fname + ".json")` before calling `FileAccess.get_file_as_string`.
2. **Redundancy**:
    - Remove `DirAccess.remove_absolute` calls in `Save` and `saveSettings` as `FileAccess.WRITE` mode overwrites existing files.
3. **Idiomatic Discovery**:
    - Update `getSaves` to use `file.ends_with(".json")`.

## Testing Strategy
- Since it's a Godot project, we'll use a test script that can be run via `godot --headless -s tests/test_runner.gd`.
- Create unit tests for `game.gd` and `saves.gd` logic.
- Verify bounds checking by passing invalid indices.
- Verify save/load logic remains intact.
