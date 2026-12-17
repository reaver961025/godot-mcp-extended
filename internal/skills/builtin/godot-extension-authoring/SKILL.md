---
name: godot-extension-authoring
description: Write a custom MCP tool suite for Godot as an MCPExtension GDScript — either as loose scripts in the project or as an installable extension pack addon. Use when the agent adds project-specific tools to godot-mcp-extended.
---

# Godot extension authoring

Every tool in this server is pluggable from GDScript. No Go changes are needed: the editor addon discovers `MCPExtension` subclasses, registers their tools, and hot-reloads them on `refresh_tools`.

## Quick start (loose script)

Create any project file with a `class_name` extending `MCPExtension`:

```gdscript
@tool
class_name MyGameplayTools
extends MCPExtension


func register(registry: MCPToolRegistry, _server: Node) -> void:
    registry.add("gameplay.spawn_wave", _spawn_wave,
        MCPToolOptions.new()
            .with_description("Spawn an enemy wave at origin.")
            .with_schema({"type": "object", "properties": {"size": {"type": "integer", "default": 5}}})
            .with_group("gameplay", "Project gameplay tools", ["enemy", "spawn"]))


func _spawn_wave(params: Dictionary) -> Dictionary:
    return {"success": true, "spawned": int(params.get("size", 5))}
```

Call `refresh_tools` — the tool appears in `search_tools` immediately. Handlers run on the editor main thread and must return JSON-serializable Dictionaries (`{"success": true/false, ...}`).

## Extension packs (addon)

Group reusable suites in an addon with an `mcp_extensions/` directory; the loader scans every `res://addons/*/mcp_extensions/**/*.gd` plus `res://mcp_extensions/**`. The reference pack lives at github.com/reaver961025/godot-mcp-extensions (Better Terrain, Dialogic, Nexus Quest Weaver suites).

## Rules of thumb

- Check addon dependencies in `register()` and return `{"success": false, "code": "UNSUPPORTED", ...}` cleanly instead of crashing (see the Better Terrain suite for the pattern).
- Put tools in an on-demand group (`with_group`) unless they are always useful — the eager catalog is small on purpose.
- Prefer `mark_read_only`/`mark_destructive`/`mark_idempotent` so clients and the editor panel can rate the action.
- Hot reload runs during editor boot storms; extensions must tolerate being re-instantiated multiple times.
