# godot-mcp-extended

An MCP (Model Context Protocol) server for **Godot 4.7+** that lets AI coding agents open, inspect and edit your game project — including first-class tool suites for the **Better Terrain**, **Dialogic 2** and **Nexus Quest Weaver** addons.

- **130 tools** in total: file tools that work with the editor closed, live editor tools (scenes, nodes, scripts, settings, signals, animations) when it is open, on-demand addon suites, and runtime tools that control the RUNNING game.
- **Small always-on surface**: only meta + file + core editor tools are visible at startup; suite tools are activated in one call when needed, so the tool list stays readable.
- **Extensible in GDScript**: drop one `.gd` file in your project and its tools appear in the server — no Go code, no rebuild.
- **Safe by default**: the addon listens on loopback with per-instance token auth; file operations are sandboxed to the project directory and `.git`/`.godot`/`project.godot` are protected.

```
┌──────────────┐   MCP (stdio or streamable HTTP)   ┌──────────────────────┐
│  AI client   │ ◄────────────────────────────────► │  Go MCP server       │
│ (see below)  │                                    │  godot-mcp-extended  │
└──────────────┘                          12 tools  └─────────┬────────────┘
                                          (no editor needed)  │ WebSocket + JSON-RPC 2.0,
                                                              │ per-instance token auth
                                                              ▼
                                                 ┌─────────────────────────┐
                                                 │  Godot editor addon      │
                                                 │  addons/godot_mcp_ext…  │
                                                 │  • 51 built-in commands │
                                                 │  • GDScript extensions  │
                                                 │    (terrain / dialogic / │
                                                 │     quest suites…)      │
                                                 └─────────────────────────┘

    ┌──────────────────────┐   WebSocket (runtime hub, band 6670-6689)   ┌──────────────────┐
    │  Go MCP server       │ ◄──────────────────────────────────────────  │  RUNNING GAME    │
    │  (runtime tools)     │        autoload agent dials in               │  GodotMCPRuntime │
    └──────────────────────┘                                              └──────────────────┘
```

The **Go server** speaks MCP to your AI client and JSON-RPC 2.0 over WebSocket to the editor. The **addon** runs inside the editor, executes tools on the main thread (they touch `EditorInterface`) and publishes its address + token to a machine-wide registry that the server picks up automatically. Socket I/O lives on a dedicated thread in the addon, so the bridge stays responsive even in headless/low-processor mode.

Supported clients (copy-paste configs in [docs/clients.md](docs/clients.md)): OpenCode, pi, Claude Desktop, Claude Code, Cursor, VS Code (GitHub Copilot), Zed, Cline, Windsurf, Continue and Gemini CLI.

---

## Install

### 1. The server (Go 1.23+)

```bash
go install github.com/reaver961025/godot-mcp-extended@latest
```

Or build from source:

```bash
git clone https://github.com/reaver961025/godot-mcp-extended
cd godot-mcp-extended
go build -o godot-mcp-extended ./cmd/godot-mcp-extended
```

### 2. The addon (Godot 4.7+)

Copy `addons/godot_mcp_extended/` into your Godot project, then enable **Godot MCP Extended** in *Project → Project Settings → Plugins*. The editor Output panel shows:

```
MCP: godot-mcp-extended listening on 127.0.0.1:6650
```

### 3. Point your client at the server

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

Run the server from your project root and you can omit `--project` (it walks up to the nearest `project.godot`). Full configs for every supported client: [docs/clients.md](docs/clients.md).

### Verify your setup

```bash
godot-mcp-extended --project /path/to/game
```

Then in your client call `get_status` — it should report the bridge as connected with the Godot version. If not, open the project in Godot (addon enabled) and call `refresh_tools`.

---

## Server reference

### Flags

| Flag | Default | Meaning |
| --- | --- | --- |
| `--project` | cwd | Godot project path (walks up to the nearest `project.godot`) |
| `--transport` | `stdio` | `stdio` \| `http` \| `all` |
| `--http-addr` | `127.0.0.1:8642` | HTTP listen address (with `http`/`all`) |
| `--token` | — | Bearer token for HTTP (required for non-loopback binds) |
| `--read-only` | off | Disable every mutating tool |
| `--version` | — | Print version and exit |

### Environment

| Variable | Meaning |
| --- | --- |
| `GODOT_BIN` | Godot binary for `get_godot_version` (default: `godot` on `PATH`) |
| `GODOT_MCP_PROJECT` | Same as `--project` |
| `GODOT_MCP_EDITOR_PORT` | Pin the addon's WebSocket port (default band: 6650–6669) |
| `GODOT_MCP_REGISTRY_DIR` | Override the machine registry dir (default: `~/.local/share/godot-mcp-extended` on Linux, `~/Library/Application Support/godot-mcp-extended` on macOS, `%APPDATA%\godot-mcp-extended` on Windows) |

---

## Tool reference — all 130 tools

Tools are grouped by layer. **Meta and file tools never need the editor.** **Editor tools** appear automatically while the editor is connected. **Suite tools** live in on-demand groups that must be activated first. Names use `_` on the wire (e.g. the addon registers `node.create`, your client sees `node_create`).

### Meta tools (4) — always visible

| Tool | Description |
| --- | --- |
| `search_tools(query, limit?)` | Search the whole catalog by keyword; returns ranked tool names with their parameters and group. |
| `discover_tools(request?, activate?, reset?)` | Activate on-demand groups by name or keyword, or list all groups. Emits `tools/list_changed`. |
| `refresh_tools()` | Re-pull the catalog from the editor (after installing or hot-reloading a GDScript extension). |
| `get_status()` | Bridge connection state, visible/total tool counts, active groups, project path. |

### File tools (8) — always visible, no editor needed

| Tool | Description |
| --- | --- |
| `list_project_files(path?, pattern?, recursive?)` | List files and directories under a path (default `res://`), with optional glob filter. |
| `read_file(path, line_start?, line_count?)` | Read a text file (scripts, scenes, resources, configs), paged by lines. |
| `write_file(path, content)` | Create or overwrite a text file; parent directories are created as needed. |
| `delete_file(path)` | Delete a file. Refuses `.git`, `.godot` and `project.godot`. |
| `search_in_project(query, pattern?, is_regex?, max_results?)` | Regex or literal text search across project files; skips binaries. |
| `read_project_config()` | Read `project.godot` with all its sections. |
| `detect_addons()` | Report which companion addons are installed and which groups they unlock. |
| `get_godot_version()` | Version of the Godot binary this server will use. |

### Editor tools (51) — visible while the editor is connected

**Scenes (10)**

| Tool | Description |
| --- | --- |
| `scene_get_tree()` | Node tree of the open scene (name, class, children). |
| `scene_open(path)` | Open a scene as the active editor tab. |
| `scene_save()` | Save the currently open scene. |
| `scene_create(path, root_type?, root_name?)` | Create a new scene with a root node (default `Node2D` named `Root`). |
| `scene_run(path?)` | Play the current (or given) scene in the editor. |
| `scene_stop()` | Stop the running game. |
| `scene_list(dir?)` | List all scenes in the project, which is the main scene and which are open. |
| `scene_instantiate(scene_path, parent?, name?)` | Instantiate a PackedScene into the currently open scene. |
| `scene_set_main_scene(path)` | Set the project main scene. |
| `scene_get_changes()` | Report open scenes, unsaved changes and the playing state. |

**Nodes (14)**

| Tool | Description |
| --- | --- |
| `node_create(name, type, parent?, properties?)` | Add a node to the open scene under a parent (default root). |
| `node_delete(path)` | Remove a node by NodePath. Destructive. |
| `node_get_property(path, property)` | Read a property of a node. |
| `node_set_property(path, property, value)` | Write a property of a node. |
| `node_list_properties(path)` | List property names (and values where serializable). |
| `node_call_method(path, method, args?)` | Call a method on a node with JSON arguments. |
| `node_set_script(path, script_path)` | Attach a script to a node. |
| `node_duplicate(path, new_name?, parent?)` | Duplicate a node (children, scripts and signals included). |
| `node_rename(path, new_name)` | Rename a node (sanitized, sibling collisions get a suffix). |
| `node_reparent(path, new_parent, keep_global_transform?)` | Move a node to a new parent, keeping its global transform. |
| `node_move_child(path, index)` | Reorder a node among its siblings. |
| `node_list_signals(path)` | List a node's signals and their connections inside the scene. |
| `node_connect_signal(path, signal, target, method, deferred?)` | Connect a signal to a method of another node (saved with the scene). |
| `node_disconnect_signal(path, signal, target, method)` | Disconnect a signal connection. |

**Scripts (5)**

| Tool | Description |
| --- | --- |
| `script_read(path, line_start?, line_count?)` | Read a GDScript file with line numbers, paged. |
| `script_write(path, content)` | Write a GDScript file (create or overwrite). |
| `script_check(path)` | Parse a GDScript file and report errors with line numbers. |
| `script_list(dir?)` | List GDScript files under a directory. |
| `script_run_snippet(code)` | Evaluate a short GDScript expression in the editor context (an `EditorInterface` binding is in scope). |

**Editor (15)**

| Tool | Description |
| --- | --- |
| `editor_get_info()` | Godot version, project path, playing state, open scene. |
| `editor_refresh_filesystem()` | Trigger a filesystem rescan (after adding files externally). |
| `editor_get_setting(key)` | Read a project setting. |
| `editor_set_setting(key, value)` | Write a project setting and save `project.godot`. String values are parsed with `str_to_var`, so pass e.g. `Vector2(10, 5)` for typed values. |
| `editor_list_autoloads()` | List autoload singletons. |
| `editor_add_autoload(name, path)` | Register an autoload singleton. |
| `editor_remove_autoload(name)` | Remove an autoload singleton. Destructive. |
| `editor_screenshot(output_path?)` | Capture the editor viewport as PNG (base64, optionally saved to `res://`). |
| `editor_get_class_info(class_name)` | ClassDB introspection: methods, properties, signals, inheritance. |
| `editor_undo()` | Undo the last action tracked by the editor undo history. |
| `editor_redo()` | Redo the last undone action. |
| `editor_save_all()` | Save all currently open scenes. |
| `editor_get_selection()` | Get the currently selected nodes in the editor. |
| `editor_set_selection(nodes)` | Select nodes in the editor (replaces the selection). |
| `editor_reload_scene()` | Reload the open scene from disk, discarding unsaved changes. |

**Project (5)**

| Tool | Description |
| --- | --- |
| `project_get_input_map()` | List the project input map: actions, deadzones and bound events. |
| `project_add_input_action(action, event)` | Add an input action (key/mouse/joypad) and save `project.godot` in native format. |
| `project_remove_input_action(action)` | Remove an input action. Destructive. |
| `project_read_export_presets()` | Read `export_presets.cfg`: preset names, platforms and options. |
| `project_find_missing_resources(dir?)` | Scan `.tscn`/`.tres`/`.gd` for `res://` references that point to missing files. |

**Runtime agent (2)**

| Tool | Description |
| --- | --- |
| `runtime_agent_install()` | Add the `GodotMCPRuntime` autoload (the agent ships inside the addon). One-time bootstrap. |
| `runtime_agent_uninstall()` | Remove the autoload. Destructive. |

### Suite tools (53) — on-demand groups

Only the tools above are visible at startup. Suite tools live in groups that the model (or you) activates with `discover_tools` when needed — this keeps the tool list small and relevant:

```
> discover_tools {"request": ["dialogic"]}      (editor not running in this example)
Groups: 7
- animation (8 tools) [inactive] — keywords: animation, anim, keyframe, track, tween
- audio (6 tools) [inactive] — keywords: audio, bus, sound, volume, effect, mixer
- better_terrain (11 tools) [inactive] — keywords: terrain, tilemap, autotile, tiles
- dialogic (11 tools) [active] — keywords: dialogue, dialog, conversation, vn...
- quest_weaver (11 tools) [inactive] — keywords: quest, objective, mission, task, rpg
- resources (6 tools) [inactive] — keywords: resource, material, theme, tres, curve, gradient
- runtime (14 tools) [inactive] — keywords: runtime, game, playing, input, pause, screenshot, debug

Activated: dialogic
Visible tools now: 23 (12 base + 11 dialogic; with the editor connected, 74)
```

Activation emits `tools/list_changed`, so supporting clients update their tool list live. `{"request": [], "reset": true}` deactivates everything. `detect_addons` tells the model which suites are actually installed in the project.

**`better_terrain` group (11)** — requires the Better Terrain addon

| Tool | Description |
| --- | --- |
| `terrain_list(tileset_path)` | List terrains defined in a TileSet (index, name, color, type). |
| `terrain_add(tileset_path, name, color, type?, categories?)` | Add a terrain (type: match_tiles=0, match_vertices=1, category=2, decoration=3). |
| `terrain_get(tileset_path, index)` | Get one terrain definition by index. |
| `terrain_set(tileset_path, index, name?, color?, type?)` | Update a terrain's name/color/type. |
| `terrain_remove(tileset_path, index)` | Remove a terrain by index. Destructive. |
| `terrain_set_tile_type(tileset_path, source_id, x, y, terrain_index, alt_id?)` | Assign a tile (source + coords + alt) to a terrain type. |
| `terrain_get_cell(node_path, x, y)` | Read the terrain type painted at a cell of a TileMapLayer in the open scene. |
| `terrain_paint_cells(node_path, cells, type, update?)` | Paint terrain on `[[x,y],…]` cells and run the autotile solver; type `-1` erases. Batch with `update=false` then call `terrain_update`. |
| `terrain_update(node_path?, cells?)` | Run the solver on given cells (or the whole used area when omitted). |
| `terrain_fill(node_path, x, y, type, max_cells?)` | Flood-fill terrain from a cell. |
| `terrain_save_tileset(tileset_path)` | Save a TileSet resource to disk after terrain edits. |

**`dialogic` group (11)** — requires the Dialogic 2 addon

| Tool | Description |
| --- | --- |
| `dialogic_list_timelines(dir?)` | List Dialogic timelines (`.dtl` files). |
| `dialogic_read_timeline(path)` | Read a timeline's text with line numbers. |
| `dialogic_write_timeline(path, content)` | Write a timeline (`.dtl`): one event per line, choices indented with tabs. |
| `dialogic_list_characters(dir?)` | List Dialogic characters (`.dch` files). |
| `dialogic_read_character(path)` | Read a character: display name, color, portraits, description. |
| `dialogic_create_character(path, display_name, color?, portrait_image?)` | Create a character (`.dch`). |
| `dialogic_get_variables()` | Read the Dialogic variables dictionary from project settings. |
| `dialogic_set_variable(name, value)` | Set a default Dialogic variable (a dotted path creates nested dictionaries). |
| `dialogic_list_styles()` | List Dialogic styles (`.tres` with a `dialogic_style` script). |
| `dialogic_list_glossary()` | List glossary files and their entries. |
| `dialogic_add_glossary_entry(path, key, name, text)` | Add an entry to a glossary (`.tres`). |

**`quest_weaver` group (11)** — requires the Nexus Quest Weaver addon

| Tool | Description |
| --- | --- |
| `quest_list(dir?)` | List quest blueprints (`.quest` files) with ids and titles. |
| `quest_read(path)` | Read a blueprint: context node (id, title, description, rewards, type), graph nodes and connections. |
| `quest_create(path, quest_id, title, description?, main?)` | Create a blueprint with a context node (MAIN or SIDE) and a Start node. |
| `quest_set_info(path, title?, description?, quest_id?)` | Update a quest's id, title or description. |
| `quest_add_task(path, task_id, description?, objectives?)` | Add a Task node with objectives (triggers: MANUAL=0, ITEM_COLLECT=1, LOCATION_ENTER=2, INTERACT=3, KILL=4). |
| `quest_add_node(path, node_type, node_id, properties?)` | Add a flow node: branch, random, parallel, synchronize, event_listener, set_variable, jump, anchor, comment. |
| `quest_connect(path, from, to, from_port?, to_port?)` | Connect two nodes (output port → input port). |
| `quest_remove_node(path, node_id)` | Remove a node and its connections. Destructive. |
| `quest_set_rewards(path, rewards)` | Set the quest's rewards array (list of `{label, amount}` or free-form dictionaries). |
| `quest_save(path)` | Save a blueprint after edits (also rescans so the editor graph updates). |
| `quest_get_state()` | Live quest state while the game runs with a QuestController: available/active/completed/failed. |

**`animation` group (8)** — engine-native, no addon required

| Tool | Description |
| --- | --- |
| `animation_list(player_path)` | List animations, libraries, autoplay and current of an AnimationPlayer in the open scene. |
| `animation_read(player_path, animation)` | Read one animation: length, loop mode, step and every track with its keys and values. |
| `animation_create(player_path, animation, library?, length?, loop?)` | Create an empty animation in a library (default library when omitted). |
| `animation_add_track(player_path, animation, track_type, node_path, property?)` | Add a track: value, position_3d, rotation_3d, scale_3d, blend_shape, method, bezier, audio or animation. |
| `animation_set_keyframe(player_path, animation, track_index, time, value?/method?)` | Insert a keyframe (value tracks take `value`, method tracks take `method` + `args`). |
| `animation_remove_track(player_path, animation, track_index)` | Remove a track and its keys. Destructive. |
| `animation_set_param(player_path, animation, length?, loop_mode?, step?)` | Update animation settings (loop_mode: 0=none, 1=linear, 2=pingpong). |
| `animation_remove(player_path, animation)` | Remove an animation from its library. Destructive. |

**`audio` group (6)** — engine-native, no addon required

| Tool | Description |
| --- | --- |
| `audio_get_buses()` | List audio buses with volume, solo/mute/bypass flags, sends and effects. |
| `audio_add_bus(name?, at?, send?)` | Add an audio bus (optionally at a given index). |
| `audio_set_bus(bus, name?, volume_db?, solo?, mute?, bypass_fx?, send?)` | Update a bus (by name or index). |
| `audio_add_effect(bus, effect)` | Add an audio effect by class name (e.g. `AudioEffectReverb`, `AudioEffectDelay`). |
| `audio_remove_effect(bus, effect_index)` | Remove an effect from a bus. Destructive. |
| `audio_save_layout(path?)` | Persist the current bus layout to `default_bus_layout.tres`. |

**`resources` group (6)** — engine-native, no addon required

| Tool | Description |
| --- | --- |
| `resources_list(dir?, limit?)` | List resource files (.tres/.res) with their resource class. |
| `resources_read(path)` | Read a resource: class, script and every storage-serializable property. |
| `resources_write(path, properties)` | Set properties on a resource and save it (string values parsed with `str_to_var`). |
| `resources_create(path, class_name)` | Create a new resource file from a class name (materials, themes, curves, gradients, shapes…). |
| `resources_set_material_param(path, param, value)` | Set a shader/base material parameter and save. |
| `resources_read_theme(path)` | Read a Theme: types with their colors, fonts, sizes, icons and styles. |

### Runtime tools (14) — on-demand group "runtime"

Control the **running game** through a WebSocket hub the game dials into (band 6670-6689, pin with `GODOT_MCP_RUNTIME_PORT`). The game connects via the `GodotMCPRuntime` autoload agent (`runtime_agent_install`, one time per project); it authenticates with the same machine registry tokens as the editor and idles harmlessly when the MCP server is off. The agent never runs inside the editor and keeps serving while the game is frozen, so freeze/step work. Once the game is up, no editor is needed — the channel is game ⇄ server directly.

| Tool | Description |
| --- | --- |
| `runtime_ping()` | Live game status: godot version, pid, current scene, paused state, FPS. |
| `runtime_get_tree(from?, max_depth?, max_nodes?)` | Serialize the live scene tree of the running game. |
| `runtime_get_node(path, properties?)` | Read properties of a live node (all simple-typed ones by default). |
| `runtime_set_node(path, property, value)` | Set a property live (Vector/color as `{"x":..}` / `{"r":..}` dicts). |
| `runtime_call_method(path, method, args?)` | Call a method on a live node and return its result. |
| `runtime_emit_signal(path, signal, args?)` | Emit a signal on a live node. |
| `runtime_input(event)` | Inject input: key, mouse button/motion, or named action (press/release). |
| `runtime_freeze()` / `runtime_unfreeze()` | Pause / resume the game (`SceneTree.paused`). |
| `runtime_step()` | Advance a frozen game exactly one frame and re-freeze. |
| `runtime_screenshot(output_path?)` | Capture the game viewport as PNG (base64; fails with a clear error in headless runs). |
| `runtime_eval(code)` | Run a GDScript snippet inside the game (body of `_run()` on a temp node under the current scene; `return` a result). |
| `runtime_install()` / `runtime_uninstall()` | Bootstrap: add/remove the autoload via the editor bridge. |

Notes: `runtime_eval` compiles at runtime, so it needs debug builds (editor runs); the agent prints one `[godot-mcp-runtime]` line when it attaches. Every `runtime_*` call fails with a descriptive error when no game is attached or the token no longer matches.

---

## Typical workflow

```
You:      "Add a static body platform to the main scene and make it 64px tall."
Agent →   get_status()
          ← editor connected, Godot 4.7.2
Agent →   scene_get_tree()                       ← find the parent node
Agent →   node_create("Platform", "StaticBody2D", "World")
Agent →   node_set_property("World/Platform", "scale", "Vector2(1, 4)")
Agent →   scene_save()

You:      "Now write the intro dialogue for that character."
Agent →   discover_tools {"request": ["dialogic"]}
          ← group activated, 11 dialogic tools now visible
Agent →   dialogic_write_timeline("res://dialogue/intro.dtl", "…")
```

The pattern is always the same: `search_tools` finds the right tool, `discover_tools` unlocks a suite when needed, and the file tools work even with the editor closed.

## Writing your own tools (GDScript extensions)

Any script with a `class_name` that extends `MCPExtension` anywhere in your project is discovered automatically — call `refresh_tools` to hot-reload:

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

Full guide with all options (`mark_read_only`, `mark_destructive`, schemas, groups, keywords): [docs/EXTENDING.md](docs/EXTENDING.md). Wire protocol: [docs/PROTOCOL.md](docs/PROTOCOL.md).

## Security

- The addon listens on `127.0.0.1` only, with a per-instance random token (the Go server reads it from the machine registry, never from the network).
- File tools are sandboxed to the project root; `delete_file` refuses `.git`, `.godot` and `project.godot`, and `write_file` refuses to overwrite `project.godot`.
- HTTP transport requires a bearer token for any non-loopback bind.
- `--read-only` disables every mutating tool.

## Troubleshooting

| Symptom | Fix |
| --- | --- |
| `get_status` reports the editor not connected | Open the project in Godot with the addon enabled; the Output panel must show `MCP: godot-mcp-extended listening…`. Then call `refresh_tools`. |
| Server does not find your project | Pass `--project /path/to/game` or set `GODOT_MCP_PROJECT`; the server must run against the same directory as the open editor instance. |
| Suite tools missing after installing an addon | Call `refresh_tools`, then `detect_addons`, then activate the group with `discover_tools`. |
| Tool calls fail with `UNSUPPORTED` | The companion addon (Better Terrain / Dialogic / Quest Weaver) is not installed in the project; install it or remove that tool from your request. |
| Two editors open on the same project | Each instance takes its own port in the 6650–6669 band; the registry keys on the project path, so keep one editor per project. |
| `get_godot_version` fails | Set `GODOT_BIN` to your Godot 4.7+ binary. |

## Development

```bash
go build ./... && go test ./...
```

The test suite includes a protocol-level simulator that exercises the bridge: group activation, catalog visibility, tool search and call routing. The addon was smoke-tested against Godot **4.7.2-stable** headless: plugin load with zero script errors, full tool catalog and round-tripped tool calls.

`cmd/e2e-client` is a tiny WebSocket client for the editor bridge — useful when debugging the addon directly (it reads the machine registry, authenticates, sends one JSON-RPC call and prints the result).

## License

MIT — see [LICENSE](LICENSE). The companion addons (Better Terrain, Dialogic 2, Nexus Quest Weaver) are **not bundled**; the suites only call their APIs when you have them installed.
