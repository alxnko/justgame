---
description: Run the authoritative Godot 4.7 verification suite for justgame
---

Use the `godot-verify` skill (load it with the `skill` tool, id: `godot-verify`) and run the authoritative verification suite on the current working tree.

Scope: $ARGUMENTS

Report every command with its verbatim result and exit code. If any step fails, stop and report the first real error rather than claiming success. Note explicitly any check that could not be run (for example interactive GUI or a real export without templates).
