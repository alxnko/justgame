# Design Spec: 'One Style' Unified System (justgame)

**Date:** 2026-05-25  
**Goal:** Create a 100% consistent, professional, and functional UI/UX across all screens using a unified "Clean Framework" design.

---

## 1. Global Components

### A. The Control Header (`res://global/Header.tscn`)
A persistent bar at the top of every screen to house global controls and prevent content overlap.
*   **Layout**: `PanelContainer` -> `MarginContainer` -> `HBoxContainer`.
*   **Left**: Page Title (Label).
*   **Center**: Dynamic Info (e.g., "TEAM 1 IS ANSWERING").
*   **Right**:
    *   Color Picker Button (Local color selection).
    *   Scale Group: [ - ] `100%` [ + ] buttons.
    *   Fullscreen Toggle.

### B. Global Settings & Style (`res://global/GlobalSettings.gd`)
*   **State**: `bg_color`, `ui_scale`, `current_theme_data`.
*   **Signals**: `settings_updated` (emitted when color or scale changes).
*   **Persistence**: Saves settings to `user://settings.cfg`.

---

## 2. Standardized Scene Architecture
Every scene in the game will follow this exact hierarchy:
1.  **NodeRoot** (`Control`)
    *   **Background** (`ColorRect` - Fullscreen, z-index lowest)
    *   **MainLayout** (`VBoxContainer` - Fullscreen, separation=0)
        *   **GlobalHeader** (Instantiated scene)
        *   **ContentArea** (`MarginContainer` - Expand/Fill)
            *   *(Specific page content goes here)*
        *   **NavigationFooter** (`MarginContainer` - Fixed height, optional)
            *   [ BACK ] / [ NEXT ] buttons.

---

## 3. The "Pro Max" Editor
*   **Navigation**: `TabContainer` with `tab_alignment = Left`.
*   **Theme Tab**: Each tab is an instance of `res://Editor/theme.tscn` (`PanelContainer`).
*   **Theme Content**:
    *   Header: Theme Name (LineEdit) and [ + QUESTION ] button.
    *   ScrollContainer: Holds the list of Question cards.
*   **Question Card**: `res://Editor/qu.tscn` (`PanelContainer`).
    *   Clean layout with explicit Question #, Type selection, and Answer inputs.

---

## 4. UI/UX "Pro Max" Aesthetics
*   **Palette**: Primary Slate (`#0f141f`), Accent Gold (`#e6cc33`), Danger Red (`#ff4d4d`).
*   **Consistency**: All buttons will have the same height, padding, and corner radius defined in `UI.theme`.
*   **Responsiveness**: Use `SIZE_EXPAND_FILL` and Containers (`Grid`, `Box`, `Flow`) instead of hardcoded offsets.

---

## 5. Implementation Roadmap
1.  **Phase 1: Component Building.** Create `GlobalSettings` (done) and the new `GlobalHeader`.
2.  **Phase 2: Base Scene Conversion.** Update `Menu`, `Teams`, `Game`, and `Result` to the new standardized hierarchy.
3.  **Phase 3: Editor Overhaul.** Fully rewrite the Editor to use the TabContainer model and fix the inheritance bugs.
4.  **Phase 4: Global Integration.** Connect the Color Picker and Scale controls to the new `GlobalSettings` signals.

---

## 6. Success Criteria
*   Zero overlapping buttons on any screen resolution.
*   Changing color or scale on one page updates all pages immediately.
*   Adding 10+ themes in the Editor is organized (tabs) and scrollable.
*   Consistent "Look and Feel" across every single interaction.
