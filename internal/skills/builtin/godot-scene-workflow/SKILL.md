---
name: godot-scene-workflow
description: Build a Godot scene end-to-end with the godot-mcp-extended editor tools — open, add nodes, wire signals, save, verify. Use when the agent must create or restructure gameplay scenes.
---

# Godot scene workflow

Build or restructure scenes through the editor bridge (the Godot editor must be running with the `godot_mcp_extended` addon enabled; call `refresh_tools` first if the tool list is stale).

## Steps

1. **Find the scene.** `scene_list` lists every `.tscn` (flags the main scene and the open tabs). Open the target with `scene_open`, or create one with `scene_create` (`root_type`: Node2D for 2D, Node3D for 3D, Node for pure logic).
2. **Inspect before writing.** `scene_get_tree` dumps the node tree; `node_list_properties` shows what a node exposes. Never set properties blindly.
3. **Build top-down.** Add containers first (`node_create` with `parent`), then leaf nodes. Set transforms via `node_set_property` — vector values as `{"x":..,"y":..}` (Vector2) or `{"x":..,"y":..,"z":..}` (Vector3).
4. **Attach behavior.** `script_create`/`script_write` for new scripts, `node_set_script` to attach, `node_connect_signal` to wire events (connections persist with the scene).
5. **Save and verify.** `scene_save` writes the `.tscn`; `scene_get_changes` reports unsaved tabs. Validate the tree again with `scene_get_tree`.
6. **Mistakes are recoverable.** `mcp_history` lists the file-level journal of MCP edits; `mcp_undo`/`mcp_redo` roll files back. Node-tree edits made through the MCP also land in Godot's own Ctrl+Z history.

## Pitfalls

- Node paths in tool params are relative to the scene root (`"Player/HUD/Bar"`), not absolute.
- `node_delete` refuses the scene root; use `scene_close`/`scene_open` to swap scenes instead.
- Instantiate an existing PackedScene with `scene_instantiate` instead of rebuilding it node by node.
