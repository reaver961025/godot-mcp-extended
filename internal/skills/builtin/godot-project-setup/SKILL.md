---
name: godot-project-setup
description: Bootstrap a fresh Godot 4 project for agentic work — verify project.godot, wire the MCP addon, install the runtime agent, set the main scene. Use when the agent starts in a new or half-configured project.
---

# Godot project setup

First-contact checklist before touching gameplay code.

## Checklist

1. **Locate the project.** `list_project_files` at `res://` and read `project.godot` (`read_file`) to learn autoloads, main scene and input map.
2. **Editor bridge.** Confirm the Godot editor is running with the `godot_mcp_extended` addon enabled (`get_status` reports `editor_connected`). Call `refresh_tools` after starting the editor.
3. **Installable extension packs.** `detect_addons` reports which addon suites are present (Better Terrain, Dialogic, Nexus Quest Weaver). Missing packs come from the `godot-mcp-extensions` repository — drop them under `addons/` and refresh.
4. **Runtime agent.** If the workflow needs to inspect the running game, `runtime_install` once, then `get_status` to confirm the runtime hub.
5. **Main scene.** `scene_list` flags `main`; create one with `scene_create` + `scene_set_main_scene` if the project is empty.
6. **Verify.** `scene_run` + `runtime_ping` + `logs_read` to prove the loop works end to end.

## Conventions to set early

- Put agent-authored scripts in a dedicated folder (e.g. `res://src/`) — `mcp_history` rollback and diffs stay reviewable.
- Enable `scene_get_changes`-driven saves: save the scene right after node edits so the file journal captures them.
- Keep heavy asset imports out of agent loops: run `godot --headless --import` once after adding large assets manually.
