---
name: godot-runtime-testing
description: Repeatable smoke tests for a Godot game — run, verify scene state via runtime tools, capture screenshots, collect logs, then stop. Use after gameplay or scene changes to prove the game still works.
---

# Godot runtime testing

A tight verify loop after edits. Assumes `runtime_install` has run once for the project (check with `detect_addons` + `runtime_ping`).

## Test recipe

1. **Start.** `scene_run` (main scene) or `scene_run` with `path`. Wait a beat, then `runtime_ping` — a stale pid means the previous game is still exiting.
2. **Assert structure.** `runtime_get_tree` from the expected scene root; confirm the nodes your change touches exist (e.g. a new `Enemy` under `Spawner`).
3. **Drive it.** Inject inputs (`runtime_input`) or call methods (`runtime_call_method`, `runtime_eval`) to reach the state under test (menu → gameplay → pause).
4. **Capture evidence.** `runtime_screenshot` (optionally `output_path` under `res://test_artifacts/`) and `logs_read` for errors; `engine_suite`'s `logs_read` covers editor output.
5. **Tear down.** `scene_stop`. Report pass/fail with the evidence paths.

## Regression matrix

Keep the list short and meaningful; extend per project:

- Boot: game starts, main scene present, no script errors in logs.
- Core loop: one full player action cycle via injected input.
- Pause: `runtime_freeze`/`runtime_unfreeze` while animations run.
- Stop: `scene_stop` exits cleanly (no orphan processes).
