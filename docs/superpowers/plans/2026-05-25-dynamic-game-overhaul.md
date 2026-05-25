# Dynamic & Optimized Game System Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Transform the hardcoded project into a fully dynamic, signal-driven game with built-in test data, optimized for low-end PCs and Web.

**Architecture:** A "Manager-Overlay" model where the main game board remains in memory while question UIs are loaded as instant overlays. UI generation is fully programmatic (GridContainers).

**Tech Stack:** Godot 4.6 (GDScript), GL Compatibility Renderer.

---

### Task 1: Foundation & Data Structure

**Files:**
- Modify: `global/game.gd`
- Modify: `global/saves.gd`

- [ ] **Step 1: Refactor `Game.gd` for dynamic data.**
Replace the hardcoded limits with a flexible array structure and Vector2i tracking.

```gdscript
# global/game.gd (partial)
var data: Array = [] # Array of Themes (Dictionaries)
var teams: Array = [] # Array of Team Dictionaries
var answered: Dictionary = {} # Key: Vector2i(theme_idx, qu_idx), Value: team_idx

signal score_updated(team_idx, new_score)
signal game_started
```

- [ ] **Step 2: Update `Saves.gd` to handle the new format.**
Ensure it can load the dynamic array of dictionaries correctly.

- [ ] **Step 3: Commit.**
`git commit -m "refactor: foundation for dynamic data structures"`

---

### Task 2: Built-in Demo Datasets

**Files:**
- Create: `global/DefaultData.gd` (Static Resource)
- Modify: `Menu/Menu.gd`

- [ ] **Step 1: Create `DefaultData.gd` with built-in quiz arrays.**
Include at least one robust dataset (e.g., "Classic Quiz") as a constant.

- [ ] **Step 2: Add "Start Demo" button to the Menu.**
Modify `Menu.tscn` and `Menu.gd` to allow starting with `DefaultData.classic_quiz`.

- [ ] **Step 3: Commit.**
`git commit -m "feat: add built-in test datasets"`

---

### Task 3: Dynamic Game Board (The Grid)

**Files:**
- Modify: `Game/Game.gd`
- Create: `Game/ThemeColumn.tscn`
- Create: `Game/QuButton.tscn`

- [ ] **Step 1: Rewrite `Game.gd` load logic.**
Instead of `theme1.text = ...`, loop through `Game.data` and instantiate `ThemeColumn` nodes into a `GridContainer`.

- [ ] **Step 2: Implement Responsive Grid.**
Set `GridContainer.columns = Game.data.size()`.

- [ ] **Step 3: Commit.**
`git commit -m "feat: dynamic grid generation for game board"`

---

### Task 4: The Overlay System

**Files:**
- Modify: `Game/Game.tscn`
- Modify: `global/game.gd`

- [ ] **Step 1: Add `Overlay` CanvasLayer to `Game.tscn`.**
- [ ] **Step 2: Update `openQu` to use overlays.**
Instead of `change_scene_to_file`, instantiate the question scene and add it as a child of the `Overlay` node.

- [ ] **Step 3: Commit.**
`git commit -m "perf: implement overlay system for instant question loading"`

---

### Task 5: Dynamic Teams & Editor

**Files:**
- Modify: `Game/Teams.gd`
- Modify: `Editor/Editor.gd`

- [ ] **Step 1: Refactor Teams UI.**
Instantiate `LineEdit` nodes based on `Game.TeamCount`.
- [ ] **Step 2: Refactor Editor.**
Use a `ScrollContainer` and `VBoxContainer` to allow adding/removing themes and questions dynamically.

- [ ] **Step 3: Commit.**
`git commit -m "feat: dynamic teams and editor UI"`

---

### Task 6: Final Polish & Optimization

**Files:**
- Modify: `project.godot`
- Modify: `Menu/Menu.gd`

- [ ] **Step 1: Update Project Settings.**
Set stretch mode to `canvas_items` and aspect to `expand`.
- [ ] **Step 2: Clean up `_process` calls.**
Ensure all UI updates are triggered by signals, not every frame.

- [ ] **Step 3: Commit.**
`git commit -m "perf: project settings and signal-driven UI optimization"`
