---
name: godot-debug-workflow
description: Diagnose a running Godot game through the runtime channel — ping, tree, node properties, input injection, freeze/step, screenshots and eval. Use when the agent must inspect or debug a live game.
---

# Godot debug workflow

Runtime tools reach the RUNNING game (not the editor) through a WebSocket hub. Bootstrap once, then debug live.

## Bootstrap

1. `runtime_install` — the editor addon adds the `GodotMCPRuntime` autoload agent to the project (one time per project).
2. Start the game (`scene_run` plays the main scene; `scene_run` with `path` plays a specific one).
3. `runtime_ping` — confirms the channel: godot version, pid, current scene, paused, FPS.
4. `discover_tools` with request `runtime` activates the full runtime group.

## Debug loop

1. **Frame the state.** `runtime_get_tree` (bounded by `max_depth`/`max_nodes`) or `runtime_get_node` for one node's properties.
2. **Freeze to inspect.** `runtime_freeze` pauses SceneTree (the agent keeps running), then `runtime_step` advances exactly one frame at a time. `runtime_unfreeze` resumes.
3. **Watch.** `runtime_screenshot` captures the viewport as PNG; `logs_read` (logs group) shows the game output.
4. **Poke.** `runtime_input` injects key/mouse/action events; `runtime_call_method` invokes node methods; `runtime_set_node` overrides properties live.
5. **Evaluate.** `runtime_eval` runs a GDScript snippet in the running game and returns the value — use `return` to hand data back; relative NodePaths resolve from the current scene.

## Pitfalls

- The channel dies when the game stops: re-run the game and `runtime_ping` again.
- `runtime_step` fails when the game is not frozen.
- Headless runs cannot screenshot; the tool returns a clean failure instead of a PNG.
