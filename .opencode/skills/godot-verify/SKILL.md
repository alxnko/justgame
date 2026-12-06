---
name: godot-verify
description: Use when verifying Godot 4.7 changes in justgame — resource import, per-script --check-only parse loop, headless smoke run, theme regeneration, and UI quality checks.
---

# Godot Verification Workflow

Verify changes with actual command output before claiming completion. Never skip failing checks or soften assertions.

## Setup

Use PowerShell 5.1 from the repository root (`project.godot` directory):

```powershell
$Godot = if ($env:GODOT_BIN) { $env:GODOT_BIN } else { "C:\Godot\Godot_v4.7.2-stable_win64_console.exe" }
```

## Steps

### 1. Theme regeneration (only if `tools/build_theme.gd` changed)

Never hand-edit `src/ui/theme/ui_theme.tres`. Regenerate it first:

```powershell
& $Godot --headless --path . --script res://tools/build_theme.gd
```

Expect exit code `0` and `Тема сохранена: res://src/ui/theme/ui_theme.tres`.

### 2. Headless import (after adding/renaming assets, `.tscn`, or on a fresh checkout)

```powershell
& $Godot --headless --path . --import
```

Expect exit code `0` and no resource import errors.

### 3. Per-script `--check-only` parse loop (pure scripts)

Godot's `--script` mode does not register project autoloads (`Saves`, `GameState`, `App`), so run `--check-only` across pure scripts (`src/core/`, `src/ui/theme/`, `src/services/{save_store,media_store,quiz_bundle}.gd`, `tools/`) and verify autoload-dependent screens via Steps 4 & 5:

```powershell
$failed = @()
Get-ChildItem -Path src/core, src/ui/theme, tools -Recurse -Filter *.gd | ForEach-Object {
    $rel = $_.FullName.Substring((Get-Location).Path.Length + 1).Replace('\', '/')
    & $Godot --headless --path . --check-only --script "res://$rel"
    if ($LASTEXITCODE -ne 0) { $failed += $rel }
}
if ($failed.Count -gt 0) { throw "Parse failed: $($failed -join ', ')" }
Write-Host "All pure scripts parsed cleanly."
```

Expect zero failures and zero `SCRIPT ERROR` lines.

### 4. Headless smoke run (required before finishing)

Boots the main scene (`res://src/ui/screens/menu/menu.tscn`) and autoloads (`Saves`, `GameState`, `App`), compiles every preloaded screen, ticks 30 frames, and quits:

```powershell
& $Godot --headless --path . --quit-after 30
```

Inspect both stdout and stderr:
- Exit code must be `0`.
- Must contain zero `SCRIPT ERROR`, `Parse Error`, or missing preload errors.

### 5. Automated verification suites & UI smoke harness

```powershell
& $Godot --headless --path . --script res://tools/verify_persistence.gd
& $Godot --headless --path . --script res://tools/verify_dynamic.gd
& $Godot --headless --path . --script res://tools/verify_rich_text.gd
& $Godot --headless --path . --script res://tools/verify_media.gd
& $Godot --headless --path . --script res://tools/verify_theme.gd
& $Godot --headless --path . res://tools/ui_smoke.tscn
```

- All suites exit `0` with zero `[FAIL]` lines.
- `ui_smoke.tscn` exercises all six screens, dialogs, and components at `960x540`, `1280x720`, and `1920x1080`.

## Report Format

Report verbatim evidence only:
- Commands executed and exit codes
- Count of `.gd` scripts checked and any errors/warnings
- Smoke-run verdict (clean vs exact error lines)
- Interactive/visual check status (verified resolutions or explicitly "not run")
