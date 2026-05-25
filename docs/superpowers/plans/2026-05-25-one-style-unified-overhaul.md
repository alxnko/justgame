# 'One Style' Unified System Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Create a 100% consistent, professional, and functional UI/UX across all screens using a unified "Clean Framework" design.

**Architecture:** A "Base Scene" model where every screen inherits a standard hierarchy (Background -> MainLayout -> Header -> Content -> Footer). Global settings (color/scale) are managed by a singleton and reflected via signals.

**Tech Stack:** Godot 4.6 (GDScript), GL Compatibility Renderer.

---

### Task 1: Global Header & Signal Infrastructure

**Files:**
- Create: `global/Header.tscn`
- Create: `global/Header.gd`
- Modify: `global/GlobalSettings.gd`

- [ ] **Step 1: Build the `Header.tscn` component.**
A professional top bar with:
- Left: Title Label.
- Center: Status Label (for game info).
- Right: ColorPickerButton, Scale Group (Minus, Value, Plus), Fullscreen Button.

- [ ] **Step 2: Implement `Header.gd` logic.**
Connect buttons to `GlobalSettings` methods. Listen to `GlobalSettings.settings_updated` to refresh the Scale label.

- [ ] **Step 3: Update `GlobalSettings.gd` for persistence.**
Ensure color and scale are saved to/loaded from `user://settings.cfg`.

- [ ] **Step 4: Commit.**
`git commit -m "feat: unified global header and signal infrastructure"`

---

### Task 2: Standardized Main Menu

**Files:**
- Modify: `Menu/Menu.tscn`
- Modify: `Menu/Menu.gd`

- [ ] **Step 1: Refactor `Menu.tscn` hierarchy.**
Background -> VBoxContainer -> GlobalHeader (Instantiated) -> MarginContainer (Content).
Move the "JUST GAME" title and config card into the Content area.

- [ ] **Step 2: Clean up `Menu.gd`.**
Remove local scale/color logic (now in Header). Ensure `_ready` finds nodes in the new hierarchy.

- [ ] **Step 3: Commit.**
`git commit -m "ui: refactor main menu to one-style architecture"`

---

### Task 3: Pro Tabbed Editor Rewrite

**Files:**
- Modify: `Editor/Editor.tscn`
- Modify: `Editor/Editor.gd`
- Modify: `Editor/theme.tscn`
- Modify: `Editor/theme.gd`
- Modify: `Editor/qu.tscn`
- Modify: `Editor/qu.gd`

- [ ] **Step 1: Refactor `Editor.tscn` to use `TabContainer`.**
Hierarchy: Background -> VBox -> Header -> Margin -> TabContainer.
Left sidebar with a simple "Add Theme" button.

- [ ] **Step 2: Fix `theme.gd` & `qu.gd` inheritance.**
Ensure both are `PanelContainer` scripts. Clean up node discovery using `find_child`.

- [ ] **Step 3: Implement Tab Logic in `Editor.gd`.**
Loading data instantiates `theme.tscn` as a child of `TabContainer`. Tab names = Theme names.

- [ ] **Step 4: Commit.**
`git commit -m "feat: complete rewrite of editor with tabbed navigation"`

---

### Task 4: Unified Game & Results Screens

**Files:**
- Modify: `Game/Game.tscn`
- Modify: `Game/Game.gd`
- Modify: `Game/Teams.tscn`
- Modify: `Game/Result.tscn`

- [ ] **Step 1: Apply 'One Style' to Teams, Game, and Result scenes.**
Standardize hierarchy. Ensure `GlobalHeader` is present and functional.

- [ ] **Step 2: Fix Game Dashboard overlap.**
Move the "Leaderboard" to a clean sidebar panel that respects the new Header.

- [ ] **Step 3: Commit.**
`git commit -m "ui: unify game, teams, and result screens"`

---

### Task 5: Final Polish & Signal Validation

**Files:**
- Modify: `global/GlobalSettings.gd`
- Project-wide cleanup.

- [ ] **Step 1: Global Color Sync.**
Ensure EVERY scene's Background ColorRect reacts to `GlobalSettings.settings_updated`.

- [ ] **Step 2: Absolute Cleanup.**
Remove redundant `SizeSettings.tscn` from individual scenes (now in Header).

- [ ] **Step 3: Commit.**
`git commit -m "perf: final polish and global signal validation"`

---

### 📋 Plan Self-Review
1. **Spec coverage:** Covers Header, Hierarchy, Tabbed Editor, and Global Sync.
2. **Placeholder scan:** No TBDs. All steps are actionable.
3. **Consistency:** Uses the 'Base Scene' model consistently across all tasks.
