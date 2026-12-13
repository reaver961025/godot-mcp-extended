# Extending godot-mcp-extended with GDScript

Adding your own tools requires **no changes to the Go server**: drop a GDScript file with a `class_name` that extends `MCPExtension` anywhere in your project. The addon discovers it via Godot's global class list on startup (and on every `refresh_tools` call, which gives you hot reload).

## Minimal example

`my_gameplay_tools.gd`:

```gdscript
@tool
class_name MyGameplayTools
extends MCPExtension


func register(registry: MCPToolRegistry, _server: Node) -> void:
	registry.add("gameplay.spawn_wave", _spawn_wave,
		MCPToolOptions.new() \
			.with_description("Spawn an enemy wave of the given size at origin.") \
			.with_schema({
				"type": "object",
				"properties": {
					"size": {"type": "integer", "default": 5},
				},
			}) \
			.with_group("gameplay", "Project-specific gameplay tools", ["enemy", "wave", "spawn"]))
	# ...more registry.add() calls


func _spawn_wave(params: Dictionary) -> Dictionary:
	var size := int(params.get("size", 5))
	# Call your own game systems here.
	return {"success": true, "spawned": size}
```

After adding (or editing) the file, call `refresh_tools` from your AI client; the extension's tools appear in `search_tools` / `tools/list` immediately.

## Reference

### `MCPExtension`

| Member | Meaning |
| --- | --- |
| `register(registry: MCPToolRegistry, server: Node)` | Override. Register every tool here. `server` is the editor-side MCP server node (for advanced uses). |
| `MCPExtension.load_all(registry, server)` (static) | What the addon calls; you normally never call it yourself. |

### `MCPToolRegistry.add(method, handler, options) -> bool`

- `method` — the dotted tool id, e.g. `"gameplay.spawn_wave"`. Exposed to MCP clients as `gameplay_spawn_wave`. Avoid the built-in prefixes (`scene.`, `node.`, `script.`, `editor.`, `terrain.`, `dialogic.`, `quest.`) unless you are replacing one.
- `handler` — `func(params: Dictionary) -> Dictionary`. Params arrive as plain JSON types (floats for numbers; arrays of `[x, y]` for vectors). Return a Dictionary; `"success"` is forced to `true` if absent. On failure return `{"success": false, "error": "...", "code": "..."}`.
- `options` — `MCPToolOptions` (below). Returns `false` (and warns) on duplicate method names — first registered wins.

### `MCPToolOptions` (all chainable, return `self`)

| Method | Effect |
| --- | --- |
| `with_description(text)` | Shown to the model in `tools/list` and `search_tools`. |
| `with_schema(json_schema)` | JSON Schema for the params object. |
| `with_group(name, desc, keywords)` | Put the tool in an on-demand group (hidden until `discover_tools` activates it). Keywords also feed `search_tools`. Omit for an always-visible tool. |
| `mark_read_only()` | Sets the MCP `readOnlyHint` annotation. |
| `mark_destructive()` | Sets the `destructiveHint` annotation. |
| `mark_idempotent()` | Sets the `idempotentHint` annotation. |

### Handler conventions

- Handlers run on the **editor main thread** — you can safely use `EditorInterface`, the scene tree and resources. Keep them fast; slow handlers block the editor frame.
- Return values must be JSON-serializable: dictionaries, arrays, strings, numbers, booleans. Convert Godot types yourself (e.g. `{"x": v.x, "y": v.y}` for a Vector2).
- If your extension depends on another addon, check for it in `register()` (or at call time, like the builtin suites do) and return a clean `UNSUPPORTED` envelope instead of failing to parse — see `addons/godot_mcp_extended/extensions/builtin/better_terrain_suite.gd` for the pattern.

## The builtin suites as templates

| File | Shows |
| --- | --- |
| `extensions/builtin/better_terrain_suite.gd` | Tool suite over another addon's autoload: terrains, categories, peering rules, symmetry and terrain painting. |
| `extensions/builtin/tileset_suite.gd`, `tilemap_suite.gd`, `autotile_suite.gd` | TileSet resources, TileMapLayer drawing and Godot terrain painting as three on-demand groups. |
| `extensions/builtin/dialogic_suite.gd` | Text-file tools (`.dtl`), resource tools (`.dch`), project-settings variables. |
| `extensions/builtin/quest_weaver_suite.gd` | Binary resources (`.quest`) via `load`/`ResourceSaver`; graph node/connection editing. |

## Testing your extension

```gdscript
# From the editor: run in the Output panel or via script.run_snippet
var reg := MCPToolRegistry.new()
var loaded := MCPExtension.load_all(reg, null)
print(loaded)
for t in reg.tool_meta_list():
    print(t)
```

Or headless:

```bash
godot --headless --path /your/game --script - <<'EOF'
extends SceneTree
func _init():
    var reg := MCPToolRegistry.new()
    print(MCPExtension.load_all(reg, null))
    quit()
EOF
```
