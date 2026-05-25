# Code Quality Fixes Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Fix answered tracking inconsistency, add type safety, and ensure naming consistency and crash prevention.

**Architecture:** 
- Standardize `Game.answered` keys as `Vector2i`.
- Apply GDScript 2.0 type hints across key files.
- Align function naming to `snake_case` per GDScript conventions.
- Add bounds checking for theme loading in `Game.gd`.

**Tech Stack:** Godot 4 (GDScript)

---

### Task 1: Refactor global/game.gd

**Files:**
- Modify: `global/game.gd`

- [ ] **Step 1: Update Game.gd with type hints and snake_case naming**
Change `openGame` to `open_game`, `resetGame` to `reset_game`, etc. Ensure `answered` dictionary uses `Vector2i`.

```gdscript
# global/game.gd snippets
var TeamCount: int = 2 # Renaming to team_count later if possible
var data: Array = []
var teams: Array = []
var answered: Dictionary = {}

func open_game(datac: Variant, teamc: int) -> void:
    reset_game()
    # ...
```

- [ ] **Step 2: Commit changes to global/game.gd**

### Task 2: Update Game/qu.gd

**Files:**
- Modify: `Game/qu.gd`

- [ ] **Step 1: Update answered check to use Vector2i**
```gdscript
func _ready() -> void:
	if Game.answered.has(Vector2i(qtheme, qu)):
		self.hide()
	self.text = str(qu) + "00"
```

- [ ] **Step 2: Update function calls to Game singleton**
Call `Game.open_qu(qtheme, qu)` instead of `openQu`.

### Task 3: Refactor Menu/Menu.gd and Menu.tscn

**Files:**
- Modify: `Menu/Menu.gd`
- Modify: `Menu/Menu.tscn`

- [ ] **Step 1: Add type hints and rename functions in Menu.gd**
Rename `setAutoScale` to `set_auto_scale`, etc.

- [ ] **Step 2: Update Menu.tscn signal connections**
Replace `method="reloadDataList"` with `method="reload_data_list"`, etc.

### Task 4: Refactor Game/Game.gd and Game.tscn

**Files:**
- Modify: `Game/Game.gd`

- [ ] **Step 1: Add safety check for theme loading and fix indexing**
```gdscript
func load_data() -> void:
	teamans.text = Game.teams[Game.teamans].name
	
	var themes = [theme1, theme2, theme3, theme4, theme5]
	for i in range(themes.size()):
		if i < Game.data.size():
			themes[i].get_child(0).text = Game.data[i].name
			themes[i].show()
		else:
			themes[i].hide()
    # ...
```

- [ ] **Step 2: Update Game.tscn signal connections if needed**

### Task 5: Update all callers of Game singleton methods

**Files:**
- Modify: `Game/Teams.gd`
- Modify: `Game/QuTypes/Qu0.gd`
- Modify: `Game/QuTypes/Qu1.gd`
- Modify: `Game/QuTypes/Option1.gd`

- [ ] **Step 1: Update Game calls**
e.g., `Game.nextQu` -> `Game.next_qu`.

### Task 6: Verification

- [ ] **Step 1: Verify all files for syntax errors**
- [ ] **Step 2: Verify signal connections match function names**
