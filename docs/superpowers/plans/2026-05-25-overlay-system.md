# Overlay System Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Implement a `CanvasLayer` overlay system to show questions instantly without full scene reloads.

**Architecture:**
- `Game.tscn` will host a `CanvasLayer` named `Overlay` (layer = 10).
- `Game.gd` (global) will manage instantiating questions into this overlay.
- `Game.gd` (local) will provide a `load_data()` method to update the board state (already exists).
- Question scenes will call `Game.next_qu()` or `Game.close_qu()` to return to the board.

**Tech Stack:** Godot 4.3 (GDScript)

---

### Task 1: Update `Game.tscn`

**Files:**
- Modify: `Game/Game.tscn`

- [ ] **Step 1: Add CanvasLayer `Overlay` to `Game.tscn`**

```tscn
[node name="Overlay" type="CanvasLayer" parent="."]
layer = 10
```

- [ ] **Step 2: Commit**

```bash
git add Game/Game.tscn
git commit -m "feat: add Overlay CanvasLayer to Game.tscn"
```

---

### Task 2: Update `global/game.gd` (The Autoload)

**Files:**
- Modify: `global/game.gd`

- [ ] **Step 1: Update `open_qu` and implement `close_qu`**

Modify `open_qu` to instantiate scenes instead of changing the whole scene. Add `close_qu`.

```gdscript
func open_qu(qtheme: int, qu: int) -> void:
	if qtheme < 0 or qtheme >= data.size():
		push_error("Invalid qtheme index: ", qtheme)
		return
	if qu < 0 or qu >= data[qtheme].questions.size():
		push_error("Invalid qu index: ", qu)
		return
		
	themeint = qtheme
	quint = qu
	qunow = data[qtheme].questions[qu]
	answered[Vector2i(qtheme, qu)] = -1
	
	var qu_scene_path: String = ""
	match qunow.type:
		0: qu_scene_path = "res://Game/QuTypes/Qu0.tscn"
		1: qu_scene_path = "res://Game/QuTypes/Qu1.tscn"
	
	if qu_scene_path != "":
		var qu_scene = load(qu_scene_path).instantiate()
		var overlay = get_tree().current_scene.get_node("Overlay")
		if overlay:
			overlay.add_child(qu_scene)
		else:
			push_error("Overlay node not found in current scene!")

func close_qu() -> void:
	var overlay = get_tree().current_scene.get_node("Overlay")
	if overlay:
		for child in overlay.get_children():
			child.queue_free()
	
	if get_tree().current_scene.has_method("load_data"):
		get_tree().current_scene.load_data()
```

- [ ] **Step 2: Update `next_qu`**

```gdscript
func next_qu(is_correct: bool) -> void:
	if(is_correct): 
		teams[teamans].score += (quint + 1) * 100
		score_updated.emit(teamans, teams[teamans].score)
		answered[Vector2i(themeint, quint)] = teamans
	
	if teamans+1 < team_count: teamans += 1 
	else: teamans = 0
	
	if answered.size() >= total_qu_count: 
		end_game()
	else:
		close_qu()
```

- [ ] **Step 3: Commit**

```bash
git add global/game.gd
git commit -m "feat: update global Game script to use overlay for questions"
```

---

### Task 3: Update Question Scripts

**Files:**
- Modify: `Game/QuTypes/Qu0.gd`
- Modify: `Game/QuTypes/Qu1.gd`

- [ ] **Step 1: Update `Qu0.gd` to ensure it works with the overlay**
- [ ] **Step 2: Update `Qu1.gd` to handle answer selection**

`Qu1.gd` needs actual logic to call `Game.next_qu`.

- [ ] **Step 3: Commit**

```bash
git add Game/QuTypes/Qu0.gd Game/QuTypes/Qu1.gd
git commit -m "feat: update question scripts for overlay compatibility"
```
