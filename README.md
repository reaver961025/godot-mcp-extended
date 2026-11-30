# godot-mcp-extended

An MCP (Model Context Protocol) server for **Godot 4.7+** that lets AI coding agents open, inspect and edit your game project — including first-class tool suites for the **Better Terrain**, **Dialogic 2** and **Nexus Quest Weaver** addons.

It combines the best of two reference servers:

| Idea | From |
| --- | --- |
| GDScript extension system — add tools by dropping a `.gd` file in your project | [NPGameDev/godot-mcp-toolkit](https://github.com/NPGameDev/godot-mcp-toolkit) |
| On-demand tool groups: a small always-on surface, everything else activated when needed | [NPGameDev/godot-mcp-toolkit](https://github.com/NPGameDev/godot-mcp-toolkit) |
| Broad tool catalog + `search_tools` keyword ranking so the model can find the right tool | [yanhuifair/Godot-MCP](https://github.com/yanhuifair/Godot-MCP) |
| File tools that work with the editor closed, editor tools when it is open | hybrid of both |

Everything here is **clean-room**: the protocol, the Go code and the GDScript were written from scratch; only the design ideas were borrowed (see [NOTICE](NOTICE.md)).

---

## Architecture

```
┌──────────────┐   MCP (stdio or streamable HTTP)   ┌─────────────────────┐
│  AI client   │ ◄─────────────────────────────────► │   Go MCP server     │
│ Claude, pi,  │                                    │  godot-mcp-extended │
│ OpenCode...  │                                    └─────────┬───────────┘
└──────────────┘                          local file tools    │ WebSocket, JSON-RPC 2.0,
                                          (no editor needed)  │ per-instance token auth
                                                              ▼
                                                 ┌─────────────────────────┐
                                                 │  Godot editor addon     │
                                                 │  addons/godot_mcp_ext…  │
                                                 │  • 23 built-in commands │
                                                 │  • GDScript extensions  │
                                                 │    (terrain / dialogic / │
                                                 │     quest suites…)      │
                                                 └─────────────────────────┘
```

- The **Go server** speaks MCP to your AI client and JSON-RPC 2.0 over WebSocket to the editor.
- The **addon** runs inside the editor, executes tools on the main thread (they touch `EditorInterface`) and publishes its address + token to a machine-wide registry (`~/.local/share/godot-mcp-extended/projects.json` on Linux).
- Socket I/O lives on a dedicated thread in the addon, so the bridge stays responsive even in headless/low-processor mode.

## Tool layers

| Layer | Tools | Editor needed? |
| --- | --- | --- |
| **Meta** (always visible) | `search_tools`, `discover_tools`, `refresh_tools`, `get_status` | no |
| **Local file tools** (always visible) | `list_project_files`, `read_file`, `write_file`, `delete_file`, `search_in_project`, `read_project_config`, `detect_addons`, `get_godot_version` | no |
| **Editor tools** (always visible while connected) | `scene_*` (open/save/create/run), `node_*` (create/delete/properties/call_method), `script_*` (read/write/check/run_snippet), `editor_*` (info/settings/autoloads/screenshot/class introspection) | yes |
| **Addon suites** (on-demand groups) | `terrain_*` (11), `dialogic_*` (11), `quest_*` (11) | yes + the addon installed |

Editor tool count: **60** with all suites installed.

### On-demand groups

Only the meta + local + editor tools are visible at startup. Suite tools live in groups that the model activates when needed:

```
> discover_tools {"request": ["dialogic"]}
Groups: 3
- better_terrain (11 tools) [inactive] — keywords: terrain, tilemap, autotile, tiles
- dialogic (11 tools) [inactive] — keywords: dialogue, dialog, conversation, vn...
- quest_weaver (11 tools) [active] ...

> search_tools {"query": "quest objective"}
- quest_add_node(path, node_type, node_id) — Add a flow node: branch, random, parallel...
```

Activation emits `tools/list_changed`, so supporting clients update their tool list live. `detect_addons` tells the model which suites are available in the project.

## Install

### 1. The server (Go 1.23+)

```bash
go install github.com/reaver961025/godot-mcp-extended@latest
```

Or build from source:

```bash
git clone https://github.com/reaver961025/godot-mcp-extended
cd godot-mcp-extended && go build -o godot-mcp-extended ./cmd/godot-mcp-extended
```

### 2. The addon

Copy `addons/godot_mcp_extended/` into your Godot project, then enable **Godot MCP Extended** in *Project → Project Settings → Plugins*. The Output panel shows:

```
MCP: godot-mcp-extended listening on 127.0.0.1:6650
```

### 3. Point your client at the server

Quick reference (full copy-paste configs for 12 clients in [docs/clients.md](docs/clients.md)):

```json
{
  "mcpServers": {
    "godot": {
      "command": "godot-mcp-extended",
      "args": ["--project", "/path/to/your/game"]
    }
  }
}
```

Run the server from your project root and you can omit `--project` (it walks up to the nearest `project.godot`).

### Server flags

| Flag | Default | Meaning |
| --- | --- | --- |
| `--project` | cwd | Godot project path |
| `--transport` | `stdio` | `stdio` \| `http` \| `all` |
| `--http-addr` | `127.0.0.1:8642` | HTTP listen address (with `http`/`all`) |
| `--token` | — | Bearer token for HTTP (required for non-loopback binds) |
| `--read-only` | off | Disable every mutating tool |

Environment: `GODOT_BIN` (Godot binary for `get_godot_version`), `GODOT_MCP_PROJECT` (= `--project`), `GODOT_MCP_EDITOR_PORT` (pin the addon port, default band 6650-6669), `GODOT_MCP_REGISTRY_DIR` (override the registry dir).

## Addon suites

The three suites are **GDScript extensions** shipped with the addon (see [docs/EXTENDING.md](docs/EXTENDING.md) to write your own). They register only if their addon is installed, and every tool degrades to a clean `UNSUPPORTED` error when the addon is missing — the rest of the server keeps working.

<details><summary><b>Better Terrain</b> (group <code>better_terrain</code>, 11 tools)</summary>

`terrain_list`, `terrain_add`, `terrain_get`, `terrain_set`, `terrain_remove`, `terrain_set_tile_type`, `terrain_get_cell`, `terrain_paint_cells`, `terrain_update`, `terrain_fill` (flood fill), `terrain_save_tileset`.

Operates on TileSet resources (`res://...tres`) and on TileMapLayer nodes of the open scene; painting runs the addon's autotile solver.
</details>

<details><summary><b>Dialogic 2</b> (group <code>dialogic</code>, 11 tools)</summary>

`dialogic_list_timelines`, `dialogic_read_timeline`, `dialogic_write_timeline`, `dialogic_list_characters`, `dialogic_read_character`, `dialogic_create_character`, `dialogic_get_variables`, `dialogic_set_variable`, `dialogic_list_styles`, `dialogic_list_glossary`, `dialogic_add_glossary_entry`.

Timelines (`.dtl`) are edited as plain text; characters (`.dch`) and glossaries through the addon's resource classes; default variables via project settings.
</details>

<details><summary><b>Nexus Quest Weaver</b> (group <code>quest_weaver</code>, 11 tools)</summary>

`quest_list`, `quest_read`, `quest_create`, `quest_set_info`, `quest_add_task`, `quest_add_node`, `quest_connect`, `quest_remove_node`, `quest_set_rewards`, `quest_save`, `quest_get_state` (runtime state when the game is running).

Quest blueprints (`.quest`) are edited through the addon's resource classes: create graphs, add task nodes with objectives, connect the flow, set rewards.
</details>

## Extending with GDScript

Drop a script with a `class_name` that extends `MCPExtension` anywhere in your project:

```gdscript
@tool
class_name MyGameplayTools
extends MCPExtension

func register(registry: MCPToolRegistry, _server: Node) -> void:
    registry.add("gameplay.spawn_wave",
        func(params: Dictionary) -> Dictionary:
            var wave := int(params.get("wave", 1))
            # ... call your game systems ...
            return {"success": true, "wave": wave},
        MCPToolOptions.new() \
            .with_description("Spawn an enemy wave.") \
            .with_schema({"type": "object", "properties": {"wave": {"type": "integer"}}}) \
            .with_group("my_game", "Project-specific tools", ["wave", "enemy"]))
```

It is discovered automatically; call `refresh_tools` from the client to hot-reload. Full guide: [docs/EXTENDING.md](docs/EXTENDING.md).

## Security

- The addon listens on `127.0.0.1` only, with a per-instance random token (the Go server reads it from the registry).
- HTTP transport requires a token for any non-loopback bind.
- `--read-only` disables all mutating tools; `delete_file` refuses `.git`, `.godot` and `project.godot`.
- The wire protocol is documented in [docs/PROTOCOL.md](docs/PROTOCOL.md).

## Verifying your setup

```bash
godot-mcp-extended --project /path/to/game
```

then in your client run `get_status` — it should report `"editor_connected": true` with the Godot version. If not: open the project in Godot (addon enabled), then call `refresh_tools`.

## Development

```bash
go build ./... && go test ./...    # includes a protocol-level simulator test
```

The addon was smoke-tested against Godot **4.7.2-stable** headless: plugin load with zero script errors, 60 editor tools catalogued, tool calls round-tripped (see `test/`).

## License & credits

MIT — see [LICENSE](LICENSE). Design references credited in [NOTICE](NOTICE.md); the companion addons (Better Terrain, Dialogic, Quest Weaver) are **not bundled** — the suites only call their APIs when you have them installed.
