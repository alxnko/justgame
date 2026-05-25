# Design Spec: Dynamic & Optimized Game System (justgame)

**Date:** 2026-05-25  
**Goal:** Transform the rigid, hardcoded Godot 4.6 project into a fully dynamic, scalable, and high-performance game optimized for Low-end PCs and Web.

---

## 1. Architectural Vision
The project will move from a "Scene-Swapping" model to a "Manager-Overlay" model. The core game loop will stay within a single scene to prevent loading hitches, and all UI elements will be generated programmatically based on data rather than being pre-placed in the editor.

## 2. Core Systems

### A. Data & State (Global Autoload: `Game.gd`)
*   **Data Structure:**
    *   Themes will be an `Array` of `Dictionaries`.
    *   Each theme dictionary: `{ "name": String, "questions": Array }`.
    *   This removes the hard limit of 5 themes/5 questions.
*   **Robust Tracking:**
    *   `answered_questions` will be a `Dictionary` where keys are `Vector2i(theme_idx, question_idx)`.
    *   Value will be a boolean or a struct containing which team answered.
*   **Signal-Driven Logic:**
    *   `signal team_score_updated(index, new_score)`
    *   `signal game_reset`
    *   `signal question_opened(theme_idx, question_idx)`

### B. Dynamic UI Generation
*   **The Game Board (`Game.tscn`):**
    *   A `GridContainer` will be the root of the board.
    *   At runtime, the script will instantiate `ThemeHeader` and `QuestionButton` nodes.
    *   The `GridContainer.columns` property will be set to the number of themes.
*   **The Editor (`Editor.tscn`):**
    *   Uses a `ScrollContainer` with a `VBoxContainer`.
    *   "Add Theme" and "Add Question" buttons will allow infinite expansion.
*   **Teams Selection (`Teams.tscn`):**
    *   Instead of hiding/showing 5 LineEdits, it will instantiate as many as `Game.TeamCount` requires.

### C. Scene Transitions (The Overlay System)
*   **Overlay Node:** `Game.tscn` will have a CanvasLayer named `Overlay`.
*   **Instant Loading:** When a question is clicked, the corresponding `QuX.tscn` is instantiated and added to `Overlay`.
*   **State Persistence:** Because the `Game.tscn` is never closed, we don't need to pass complex state back and forth; we just update the global `Game.gd` and hide the overlay.

## 3. Optimization Strategy

### A. Performance (Low-End & Web)
*   **Zero-Polling:** Remove all logic from `_process`. Labels update ONLY when signals fire.
*   **Texture Import:** Ensure all UI textures use `Lossless` compression but `vram_compression` is enabled for Web.
*   **30 FPS vs 60 FPS:** We will keep the 30 FPS cap as a default for extreme low-end compatibility but move it to a `Config` setting that the user can toggle.

### B. UI/UX (Responsive Design)
*   **Stretch Mode:** `canvas_items` + `expand`.
*   **Aspect Ratio:** Use `Control` anchors and containers (`MarginContainer`, `CenterContainer`) to ensure the UI doesn't distort on wide or square screens.

### D. Built-in Content (The "Demo" Datasets)
*   **Embedded Data:** The game will include multiple high-quality test datasets (e.g., "General Knowledge", "Science & Nature") embedded directly in the binary.
*   **Accessibility:** Users can select these "Demo" sets from the Main Menu or Data Selection screen without needing to create or import external JSON files.
*   **Format:** These will be stored as `.json` files in a `res://data/builtin/` directory or as a static `Dictionary` within a `DefaultData.gd` resource for maximum compatibility.

## 4. Implementation Steps
1.  **Phase 1: Foundation.** Refactor `Game.gd` and `Saves.gd` to handle dynamic arrays and robust question tracking.
2.  **Phase 2: Built-in Data.** Create the `DefaultData` resource and the selection logic for demo datasets.
3.  **Phase 3: Game Board.** Rewrite `Game.gd` (scene script) to generate the grid and handle the overlay system.
4.  **Phase 4: Editor & Teams.** Update the UI to be fully dynamic (GridContainers, VBoxContainers).
5.  **Phase 5: Polish.** Project settings, signals, and responsive UI fixes.

---

## 5. Success Criteria
*   The game can load a JSON with 1 theme or 20 themes without crashing.
*   The UI remains legible and centered on any screen resolution.
*   Zero "black screen" flashes between the game board and questions.
*   Score updates are instant and trigger only once per change.
