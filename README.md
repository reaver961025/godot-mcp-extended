# godot-mcp-extended

An MCP (Model Context Protocol) server for **Godot 4.7+** that lets AI coding agents open, inspect and edit your game project — including first-class **extension adapters** for the **Better Terrain**, **Dialogic 2** and **Nexus Quest Weaver** addons and 20 engine tool groups (domain data, shaders, i18n, physics, navigation, debugging, export...).

- **295 tools** in total: file tools that work with the editor closed, live editor tools when it is open, 20 engine tool groups (domain data, shaders, i18n, physics, navigation, debugging, logs...), **3 extension adapters for third-party addons** (Better Terrain, Dialogic 2, Quest Weaver), and runtime tools that control the RUNNING game.
- **Small always-on surface**: only meta + file + core editor tools are visible at startup; the on-demand groups (engine tools, extensions, runtime) are activated in one call when needed, so the tool list stays readable.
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
                                                 │  • 20 engine tool groups│
                                                 │  • 3 extension adapters │
                                                 │    (terrain / dialogic /│
                                                 │     quest weaver)       │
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

## Tool reference — all 299 tools

Tools are grouped by layer. **Meta and file tools never need the editor.** **Editor tools** appear automatically while the editor is connected. **Engine, extension and runtime tools** live in on-demand groups that must be activated first. Names use `_` on the wire (e.g. the addon registers `node.create`, your client sees `node_create`).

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

**Scenes (11)**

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
| `scene_close(path?, save?)` | Close the current (or given) scene tab. Saves first when save=true (default); save=false discards changes. |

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

**Editor (10)**

| Tool | Description |
| --- | --- |
| `editor_get_info()` | Godot version, project path, playing state, open scene. |
| `editor_refresh_filesystem()` | Trigger a filesystem rescan (after adding files externally). |
| `editor_screenshot(view?, output_path?)` | Capture the editor viewport as PNG (base64, optionally saved to `res://`). view: `"2d"` (default) or `"3d"` picks the main screen first. |
| `editor_get_class_info(class_name)` | ClassDB introspection: methods, properties, signals, inheritance. |
| `editor_undo()` | Undo the last action tracked by the editor undo history. |
| `editor_redo()` | Redo the last undone action. |
| `editor_save_all()` | Save all currently open scenes. |
| `editor_get_selection()` | Get the currently selected nodes in the editor. |
| `editor_set_selection(nodes)` | Select nodes in the editor (replaces the selection). |
| `editor_reload_scene()` | Reload the open scene from disk, discarding unsaved changes. |

**Project (10)**

| Tool | Description |
| --- | --- |
| `project_get_input_map()` | List the project input map: actions, deadzones and bound events. |
| `project_add_input_action(action, event)` | Add an input action (key/mouse/joypad) and save `project.godot` in native format. |
| `project_remove_input_action(action)` | Remove an input action. Destructive. |
| `project_get_setting(key)` | Read a project setting. |
| `project_set_setting(key, value)` | Write a project setting and save `project.godot`. String values are parsed with `str_to_var`, so pass e.g. `Vector2(10, 5)` for typed values. |
| `project_list_autoloads()` | List autoload singletons. |
| `project_add_autoload(name, path)` | Register an autoload singleton. |
| `project_remove_autoload(name)` | Remove an autoload singleton. Destructive. |
| `project_find_missing_resources(dir?)` | Scan `.tscn`/`.tres`/`.gd` for `res://` references that point to missing files. |

**Runtime agent (2)**

| Tool | Description |
| --- | --- |
| `runtime_agent_install()` | Add the `GodotMCPRuntime` autoload (the agent ships inside the addon). One-time bootstrap. |
| `runtime_agent_uninstall()` | Remove the autoload. Destructive. |

### Renames in 1.5.0 (old names still answer as hidden aliases)

Project settings and autoloads are project configuration, so they moved from `editor_*` to `project_*`: `editor_get_setting` → `project_get_setting`, `editor_set_setting` → `project_set_setting`, `editor_list_autoloads` → `project_list_autoloads`, `editor_add_autoload` → `project_add_autoload`, `editor_remove_autoload` → `project_remove_autoload`. `debugger_video_memory` folded into `debugger_performance` (it already returned both video-memory numbers). `project_read_export_presets` is now `engine_presets` (same file, plus `script_export_mode`). The old names keep dispatching — they are just hidden from the catalog — so existing prompts do not break.

### Engine tool groups (175) — on-demand

Only the tools above are visible at startup. Engine tools live in groups that the model (or you) activates with `discover_tools` when needed — this keeps the tool list small and relevant. Engine groups need no third-party addon:

```
> discover_tools {"request": ["dialogic"]}      (editor not running in this example)
Groups: 24
- animation (9 tools) [inactive] — keywords: animation, anim, keyframe, track, tween
- audio (7 tools) [inactive] — keywords: audio, bus, sound, volume, effect, mixer
- better_terrain (25 tools) [inactive] — keywords: better terrain, terrain, autotile, peering, symmetry, tilemap, tiles
- debugger (2 tools) [inactive] — keywords: debug, debugger, performance, fps, memory, video, monitor, profiler
- dialogic (11 tools) [active] — keywords: dialogue, dialog, conversation, vn...
- diff (4 tools) [inactive] — keywords: diff, compare, changes, delta, version, scene, resource, text
- domain (10 tools) [inactive] — keywords: domain, curve, gradient, path, skeleton, multimesh, probe, noise, fastnoiselite
- engine (3 tools) [inactive] — keywords: engine, godot, version, export, templates, build, binary
- environment (5 tools) [inactive] — keywords: environment, world, sky, fog, glow, ambient, ssao, ssr, gl_compatibility
- import (3 tools) [inactive] — keywords: import, importer, options, texture, sidecar, reimport, flags
- logs (4 tools) [inactive] — keywords: logs, log, output, console, print, errors, tail, user, debug
- navigation (4 tools) [inactive] — keywords: navigation, navmesh, nav, region, polygon, agent, pathfinding
- physics (9 tools) [inactive] — keywords: physics, joint, pin, hinge, spring, groove, friction, bounce, collision, layer, polygon
- quest_weaver (11 tools) [inactive] — keywords: quest, objective, mission, task, rpg
- resources (6 tools) [inactive] — keywords: resource, material, theme, tres, curve, gradient
- runtime (14 tools) [inactive] — keywords: runtime, game, playing, input, pause, screenshot, debug
- shader (7 tools) [inactive] — keywords: shader, gdshader, shaderinc, fragment, vertex, light, uniform, spatial, canvas_item
- shader_graph (8 tools) [inactive] — keywords: visualshader, shader, graph, node, connect, vshader, visual
- tilemap (21 tools) [inactive] — keywords: tilemap, tileset, tiles, layer, cells, atlas, grid
- translation (9 tools) [inactive] — keywords: translation, locale, csv, po, i18n, gettext, localization, language
- uid (4 tools) [inactive] — keywords: uid, unique, id, resource, uid_file, sidecar, missing
- utility (7 tools) [inactive] — keywords: utility, texture, atlas, stylebox, signals, gdextension, csproj, csharp
- autotile (18 tools) [inactive] — keywords: autotile, terrain, peering, bits, paint, connect
- tileset (35 tools) [inactive] — keywords: tileset, atlas, source, tile, alternative

Activated: dialogic
Visible tools now: 23 (12 base + 11 dialogic; with the editor connected, 74)
```

Activation emits `tools/list_changed`, so supporting clients update their tool list live. `{"request": [], "reset": true}` deactivates everything. `detect_addons` tells the model which third-party addons (extensions) are actually installed in the project.

**`animation` group (9)** — engine-native, no addon required

| Tool | Description |
| --- | --- |
| `animation_list(player_path)` | List animations, libraries, autoplay and current of an AnimationPlayer in the open scene. |
| `animation_read(player_path, animation)` | Read one animation: length, loop mode, step and every track with its keys and values. |
| `animation_create(player_path, animation, library?, length?, loop?)` | Create an empty animation in a library (default library when omitted). |
| `animation_add_track(player_path, animation, track_type, node_path, property?)` | Add a track: value, position_3d, rotation_3d, scale_3d, blend_shape, method, bezier, audio or animation. |
| `animation_set_keyframe(player_path, animation, track_index, time, value?/method?)` | Insert a keyframe (value tracks take `value`, method tracks take `method` + `args`). |
| `animation_remove_keyframe(player_path, animation, track_index, key_index?/time?)` | Remove one keyframe of a track: by key index, or the key at a given time (±0.001s). Destructive. |
| `animation_remove_track(player_path, animation, track_index)` | Remove a track and its keys. Destructive. |
| `animation_set_param(player_path, animation, length?, loop_mode?, step?)` | Update animation settings (loop_mode: 0=none, 1=linear, 2=pingpong). |
| `animation_remove(player_path, animation)` | Remove an animation from its library. Destructive. |

**`audio` group (7)** — engine-native, no addon required

| Tool | Description |
| --- | --- |
| `audio_get_buses()` | List audio buses with volume, solo/mute/bypass flags, sends and effects. |
| `audio_add_bus(name?, at?, send?)` | Add an audio bus (optionally at a given index). |
| `audio_set_bus(bus, name?, volume_db?, solo?, mute?, bypass_fx?, send?)` | Update a bus (by name or index). |
| `audio_add_effect(bus, effect)` | Add an audio effect by class name (e.g. `AudioEffectReverb`, `AudioEffectDelay`). |
| `audio_remove_effect(bus, effect_index)` | Remove an effect from a bus. Destructive. |
| `audio_remove_bus(bus)` | Remove a bus by name or index (buses sending to it are redirected to Master; Master cannot be removed). Destructive. |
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

**`domain` group (10)** — curves, gradients, paths, skeletons, multimesh, probes, noise

| Tool | Description |
| --- | --- |
| `domain_curve_read(path)` | Read a Curve/Curve2D/Curve3D resource: points and ranges. |
| `domain_curve_create(path, points, min_value?, max_value?)` | Create a Curve resource (.tres) from control points. |
| `domain_gradient_read(path)` | Read a Gradient resource: offsets and colors. |
| `domain_gradient_create(path, stops)` | Create a Gradient resource from color stops. |
| `domain_path_list(scene?)` | List every Path2D/Path3D node across project scenes. |
| `domain_path_read(scene, node)` | Read the curve of a Path2D/Path3D node in a scene. |
| `domain_skeleton_read(scene, node)` | Read a Skeleton3D: bones with parents and rest transforms. |
| `domain_multimesh_read(scene, node)` | Read a MultiMeshInstance3D: count, format, mesh. |
| `domain_probe_read(scene, node)` | Read a ReflectionProbe/LightmapProbe's properties. |
| `domain_noise_create(path, seed?, noise_type?, frequency?)` | Create a FastNoiseLite resource. |

**`environment` group (5)** — Environment resources and scene worlds

| Tool | Description |
| --- | --- |
| `environment_list(dir?, limit?)` | List Environment resources and scenes with a World3D. |
| `environment_read(path)` | Read an Environment resource: every storage property. |
| `environment_create(path, preset?)` | Create an Environment (.tres) from a preset. |
| `environment_set_param(path, property, value)` | Set one property on an Environment and save. |
| `environment_read_scene_world(scene)` | Read the environment of a scene's World3D. |

**`shader` group (7)** — .gdshader files

| Tool | Description |
| --- | --- |
| `shader_list(dir?)` | List .gdshader/.gdshaderinc files with their shader_type. |
| `shader_read(path)` | Read a shader file's code. |
| `shader_write(path, code)` | Write a shader file's code. |
| `shader_create(path, template?, code?)` | Create a shader from a template (canvas_item, spatial, particles, sky, fog). |
| `shader_include_create(path, code?)` | Create a .gdshaderinc include file. |
| `shader_validate(path? | code?)` | Structural validation: shader_type, functions, braces, uniforms. |
| `shader_params(path)` | Extract uniforms (type, hint, default) and render modes. |

**`shader_graph` group (8)** — VisualShader graphs

| Tool | Description |
| --- | --- |
| `vshader_list(dir?)` | List VisualShader resources with their mode. |
| `vshader_read(path)` | Read a graph: node ids, positions, classes and connections. |
| `vshader_node_types(filter?)` | Catalog of VisualShaderNode classes usable in node_add. |
| `vshader_node_add(path, class_name, x?, y?, id?)` | Add a node to a graph and save. |
| `vshader_node_remove(path, id)` | Remove a node (and its connections). |
| `vshader_connect(path, from_node, from_port, to_node, to_port)` | Connect two nodes' ports. |
| `vshader_disconnect(path, from_node, from_port, to_node, to_port)` | Disconnect two nodes' ports. |
| `vshader_set_node_param(path, id, property, value)` | Set a property on a graph node (constants, functions...). |

**`tilemap` group (5)** — TileSets and TileMapLayers

| Tool | Description |
| --- | --- |
| `tileset_list(dir?)` | List TileSet resources with tile size and source count. |
| `tileset_read(path)` | Read a TileSet: sources, atlas textures, physics layers. |
| `tilemap_list(scene?)` | List TileMapLayer nodes across scenes. |
| `tilemap_read(scene, node)` | Read a layer's used cells with source/atlas/alternative ids. |
| `tilemap_stats(scene?)` | Per-scene cell counts. |

**`navigation` group (4)** — nav regions and meshes

| Tool | Description |
| --- | --- |
| `navigation_list_regions(scene?)` | List NavigationRegion2D/3D nodes across scenes. |
| `navigation_read_region(scene, node)` | Read a region's navmesh summary. |
| `navigation_read_mesh(path)` | Read a NavigationMesh/NavigationPolygon: vertices, polygons. |
| `navigation_create_mesh(path, dimension, vertices, polygons)` | Create a navmesh resource from vertex/index lists. |

**`translation` group (9)** — i18n

| Tool | Description |
| --- | --- |
| `translation_list(dir?)` | List .csv/.po files plus registered translations. |
| `translation_read(path)` | Read a CSV table: keys with every locale column. |
| `translation_create(path, locales)` | Create a CSV table with a locale header row. |
| `translation_add_key(path, key, values)` | Add a row to a CSV table. |
| `translation_remove_key(path, key)` | Remove a row (key and its translations) from a CSV table. Destructive. |
| `translation_write(path, rows)` | Write a full CSV table (replaces rows). |
| `translation_create_po(path, csv, locale)` | Create a .po file from a CSV table. |
| `translation_register(path)` | Register a translation in project.godot. |
| `translation_unregister(path)` | Remove a translation from project.godot. |

**`physics` group (9)** — joints, physics materials, collision layers, 2D shapes

| Tool | Description |
| --- | --- |
| `physics_joint_create(class_name, name?, parent?, position?)` | Add a joint node (PinJoint2D, HingeJoint3D...) to the open scene. |
| `physics_joint_list(scene?)` | List joint nodes across scenes with parameters. |
| `physics_joint_set_param(scene_node, property, value)` | Set a parameter on a joint in the open scene. |
| `physics_joint_delete(scene_node)` | Delete a joint node from the open scene. Destructive. |
| `physics_material_list(dir?)` | List PhysicsMaterial resources. |
| `physics_material_read(path)` | Read a PhysicsMaterial: friction, bounce, rough, absorbent. |
| `physics_material_create(path, friction?, bounce?, rough?, absorbent?)` | Create a PhysicsMaterial resource. |
| `physics_collision_layers_read()` | Read named 2D/3D collision (and render) layers from project.godot. |
| `physics_collision_polygon_set_points(scene_node, points)` | Set the points of a CollisionPolygon2D in the open scene. |

**`uid` group (4)** — resource UIDs (Godot 4.4+)

| Tool | Description |
| --- | --- |
| `uid_get(path)` | Get the uid:// string of a file (sidecar or .tscn/.tres header). |
| `uid_lookup(uid)` | Resolve a numeric UID to its res:// path. |
| `uid_list_missing(limit?)` | List assets without a UID yet. |
| `uid_update()` | Register missing assets in ResourceUID (idempotent). |

**`utility` group (7)** — textures, styleboxes, signals, extensions, C#

| Tool | Description |
| --- | --- |
| `utility_texture_list(dir?)` | List texture files with their size. |
| `utility_texture_info(path)` | Read a texture: size, format, mipmaps, alpha. |
| `utility_atlas_create(path, atlas, region)` | Create an AtlasTexture resource with a region. |
| `utility_stylebox_read(path)` | Read a StyleBox resource. |
| `utility_signal_catalog(class_name | script?)` | List every signal of a class or script with arg names. |
| `utility_gdextension_read(path)` | Read a .gdextension file: configuration and libraries. |
| `utility_csproj_list()` | List C# project files and the C# state. |

**`diff` group (4)** — comparisons

| Tool | Description |
| --- | --- |
| `diff_scenes(from, to)` | Diff two .tscn files: added/removed nodes, changed properties. |
| `diff_resources(from, to)` | Diff two .tres resources: changed/added/removed properties. |
| `diff_scene_live()` | Diff the open scene against its saved file. |
| `diff_text(from, to)` | Diff two text files line by line. |

**`import` group (3)** — .import sidecars

| Tool | Description |
| --- | --- |
| `import_list(asset?)` | List .import files with their importer. |
| `import_read(path)` | Read an .import file: importer and all option values. |
| `import_write(path, options)` | Set importer options (applied on next reimport). |

**`logs` group (4)** — game-run logs (user://logs)

| Tool | Description |
| --- | --- |
| `logs_list()` | List log files: one godot.log per game run, plus backups. |
| `logs_read(path?, tail?, filter?)` | Read a log (or its last N lines / filtered lines). |
| `logs_clear()` | Delete every file under user://logs/. Destructive. |
| `logs_user_dir()` | Locate the project's user:// data directory. |

**`debugger` group (2)** — editor-process diagnostics

| Tool | Description |
| --- | --- |
| `debugger_performance()` | FPS, physics/process time, draw calls, nodes, orphans, video and texture memory. |
| `debugger_memory()` | Physical/free RAM and static memory of the editor process. |

**`engine` group (3)** — engine info and export

| Tool | Description |
| --- | --- |
| `engine_info()` | Version, build, features, executable and project paths. |
| `engine_presets()` | List export presets: names, platforms, targets and script export mode. |
| `engine_export(preset, output_path?, debug?)` | Export via a headless process (needs export templates). |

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

### Tile tools — TileSet, TileMapLayer, terrains and Better Terrain

The tile tools are split into four groups, one per job, so each one stays small and easy to discover:

- **`tileset`** edits TileSet *resources* on disk: atlas sources, tiles, alternatives and their per-tile data.
- **`tilemap`** edits the TileMapLayer *nodes* of the open scene: their layers and plain tile drawing (paint, read, replace, erase) with one given tile per cell.
- **`autotile`** handles Godot's built-in terrains: terrain sets, peering bits, and painting that lets the engine pick the right tile.
- **`better_terrain`** drives the Better Terrain addon: terrains, categories, decoration, tile rules (peering and symmetry) and terrain painting.

#### tileset (35 tools)

| Tool | Description |
| --- | --- |
| `list()` | List TileSet resources (.tres/.res) under a directory: tile size and source, tile, physics layer and terrain set counts. |
| `read()` | Read a TileSet: shape and layout, every atlas source with its tiles, physics/occlusion/navigation/custom-data layers, terrain sets and pattern count. |
| `create()` | Create a new TileSet resource file, optionally with a first atlas source (and one tile per atlas region when create_tiles=true). Fails when the file exists. |
| `update()` | Set top-level properties of a TileSet (tile_size, tile_shape, tile_layout, tile_offset_axis, uv_clipping, resource_name). Unknown properties and refused values are listed in `failed`. |
| `duplicate()` | Copy a TileSet file as saved on disk to a new path. |
| `delete()` | Delete a TileSet resource file from the project. |
| `source_add()` | Add an atlas source (a texture cut into tile regions) to a TileSet. |
| `source_read()` | Read one atlas source: texture, margins, separation, region size, grid size and its tiles. |
| `source_update()` | Change an atlas source's texture, region size, margins, separation, texture padding or id. Refused when tiles would no longer fit the texture unless clear_outside=true removes them (Godot drops such tiles when the file is reloaded). |
| `source_remove()` | Remove a source and all its tiles from a TileSet. |
| `tiles_list()` | List the tiles of an atlas source: atlas coords, size in cells and alternative ids. Use it to pick tiles before painting. |
| `tile_create()` | Create a tile in an atlas source at atlas coords (its top-left cell), optionally spanning w x h cells. |
| `tile_create_region()` | Create one tile in every free cell of an atlas rect (w x h cells starting at x, y). |
| `tile_remove()` | Remove a tile and its alternative tiles from an atlas source. |
| `tile_move()` | Move a tile to other atlas coords, optionally changing its size in cells. |
| `tile_read()` | Read everything about a tile: rendering flags, animation, collision polygons, navigation, occluders, custom data and its terrain assignment with peering bits. |
| `tile_update()` | Set rendering properties of a tile or alternative: flip_h, flip_v, transpose, modulate, z_index, y_sort_origin, probability, texture_origin, material (resource path). |
| `tile_set_animation()` | Make a tile animated: frames laid out in the atlas (columns, frames_count, separation), frame durations, speed and mode. frames_count=0 removes the animation. |
| `tile_add_alternative()` | Create an alternative tile (a variant of a tile: flipped, tinted, with other collision...). Returns its id. |
| `tile_remove_alternative()` | Remove an alternative tile by id (the base tile, id 0, cannot be removed). |
| `tile_set_alternative_id()` | Change the id of an alternative tile. |
| `layer_add()` | Add a layer to a TileSet. kind: physics (collision_layer, collision_mask, priority, physics_material), occlusion (light_mask, sdf_collision), navigation (layers bitmask) or custom_data (name, type). |
| `layer_update()` | Update a TileSet layer with the same parameters as layer_add for its kind. Returns the properties applied. |
| `layer_remove()` | Remove a TileSet layer by kind and index (the tile data of that layer is lost). |
| `layer_move()` | Reorder a TileSet layer (of one kind) to another index. |
| `tile_set_collision()` | Replace every collision polygon of a tile on a physics layer. polygons: one entry per polygon, each a list of [x, y] points in pixels relative to the tile, or {points, one_way, one_way_margin}. An empty list removes the collision. |
| `tile_add_collision()` | Append one collision polygon to a tile on a physics layer. |
| `tile_remove_collision()` | Remove one collision polygon (polygon_index) or all of them from a tile on a physics layer. |
| `tile_set_navigation()` | Set the navigation polygon of a tile on a navigation layer from outlines (each a list of [x, y] points in pixels relative to the tile). An empty list removes it. |
| `tile_set_occluder()` | Set the light occluder polygon of a tile on an occlusion layer from [x, y] points in pixels relative to the tile. An empty list removes it. |
| `tile_set_custom_data()` | Set a custom data value of a tile. `layer` is the custom data layer name or index; the value must match the layer's type. |
| `tile_clear_custom_data()` | Reset a custom data value of a tile to the default of its layer type (`layer` is the layer name or index). Godot keeps the slot itself, so this is the closest to a removal the engine offers. |
| `patterns_list()` | List the patterns saved in a TileSet (groups of tiles the tile palette places at once). |
| `pattern_add()` | Save a pattern in a TileSet: cells as [{x, y, source_id, atlas_x, atlas_y, alternative}]. |
| `pattern_remove()` | Remove a pattern from a TileSet by index. |

#### tilemap (21 tools)

| Tool | Description |
| --- | --- |
| `list()` | List every TileMapLayer node of the project's saved scenes (or of one scene) with its TileSet and cell count. |
| `read()` | Read the cells of a TileMapLayer straight from a saved scene file: x, y, source_id, atlas_x, atlas_y, alternative per cell. |
| `stats()` | Per scene: how many cells its TileMapLayer nodes use. |
| `layers_list()` | List the TileMapLayer nodes of the open scene. |
| `layer_read()` | Read one TileMapLayer: its TileSet, visibility and rendering flags, cell count, used rect and cells per source. |
| `layer_create()` | Add a TileMapLayer to the open scene. |
| `layer_update()` | Change a TileMapLayer: assign its TileSet and/or set properties (position, modulate, z_index, enabled, y_sort_enabled, rendering_quadrant_size...). |
| `layer_duplicate()` | Duplicate a TileMapLayer with its cells and child nodes. |
| `layer_delete()` | Delete a TileMapLayer from the open scene (its cells are lost). |
| `cell_get()` | Read one cell: which tile it holds (source, atlas coords, alternative) or empty: true. |
| `cells_read()` | List the used cells of a TileMapLayer (optionally inside a rect or from one source); x, y, source_id, atlas_x, atlas_y, alternative per cell. |
| `cell_set()` | Paint one cell with one tile. |
| `cells_set()` | Paint many cells at once: cells = [{x, y, source_id, atlas_x, atlas_y, alternative}]. Nothing is painted when one entry is invalid. |
| `paint_rect()` | Fill a rectangle of cells with one tile: rect = {x, y, w, h} or x, y, w, h. |
| `paint_line()` | Draw a straight line of cells between two cells with one tile: from = [x, y], to = [x, y]. |
| `paint_pattern()` | Place a group of tiles at once: pattern = [{x, y, source_id, atlas_x, atlas_y, alternative}] with x, y relative to each other, placed with its top-left cell at x, y. |
| `pattern_place()` | Stamp a pattern saved in the layer's TileSet (see `tileset.pattern_add`): pattern index (or -1 = last) placed with its top-left cell at x, y. |
| `erase_cells()` | Empty a list of cells: cells = [[x, y], ...]. |
| `erase_rect()` | Empty every cell of a rectangle: rect = {x, y, w, h}. |
| `replace_tile()` | Replace every cell holding one tile with another (used to swap a tile for its variant); omit from.alternative or from.atlas_x/atlas_y to match any. |
| `clear()` | Empty every cell of a TileMapLayer. |

#### autotile (18 tools)

| Tool | Description |
| --- | --- |
| `read()` | Read the terrain sets of a TileSet (path) or of a layer's TileSet (node): mode, valid peering directions, terrains with name and color, and every tile assigned to a terrain with its peering bits. |
| `tiles_list()` | List the tiles assigned to a terrain (optionally of one terrain set or one terrain) with their peering bits. |
| `tile_get()` | Read the terrain assignment of one tile: its terrain set, terrain and peering bits. |
| `set_add()` | Add a terrain set to a TileSet; returns its index. terrains: ["Grass", "Dirt"] creates the terrains in the same call. |
| `set_update()` | Change a terrain set: its matching mode and/or its position. |
| `set_remove()` | Remove a terrain set; the tiles assigned to it lose their assignment. |
| `terrain_add()` | Add a terrain (name, color) to a terrain set; returns its index. |
| `terrain_update()` | Rename a terrain, change its color or move it to another index. |
| `terrain_remove()` | Remove a terrain from a terrain set; the peering bits that pointed to it are cleared. |
| `tile_assign()` | Assign a tile to a terrain (and optionally set its peering bits). Changing the terrain set of a tile resets its peering bits. |
| `tile_peering_set()` | Set or clear some peering bits of a tile that is already assigned to a terrain. |
| `tile_unassign()` | Remove a tile from its terrain (clears terrain set, terrain and peering bits). |
| `assign_blob()` | Assign a 2x2 or 3x3 block of tiles to one terrain with the standard peering of a blob autotile (corners, edges, centre), so set_cells_terrain_connect can pick the right tile. rect = {x, y, w, h} is the block in atlas cells. |
| `paint_connect()` | Paint cells with a terrain: Godot picks the assigned tile whose peering bits fit the painted cells and their surroundings. cells = [[x, y], ...]. |
| `paint_path()` | Paint a path of neighbouring cells with a terrain (each cell connects to the previous and the next one). path = [[x, y], ...]. |
| `paint_rect()` | Paint every cell of a rectangle with a terrain, as one connected area. rect = {x, y, w, h}. |
| `cell_get()` | Read one cell of a layer: the tile it holds and the terrain that tile stands for. |
| `cells_read()` | List the used cells of a layer with the terrain each one shows (optionally inside a rect). |

## Extensions — third-party addon adapters (47 tools)

Extensions are the bridge to **third-party Godot addons**: when the addon is installed in the project, `detect_addons` (or `refresh_tools`) unlocks its tool group automatically; without the addon the group stays hidden. Each adapter exposes the addon's data model as normal MCP tools — no shim scripts, no per-project setup.

**Better Terrain — extension (25 tools)**

| Tool | Description |
| --- | --- |
| Tool | Description |
| --- | --- |
| `read()` | Read the Better Terrain setup of a TileSet (path) or of a layer's TileSet (node): terrains with name, color, type, categories and icon, the categories, the decoration and the peering directions each terrain type uses. |
| `terrain_list()` | List the terrains of a TileSet (index, name, color, type, categories, number of tiles), optionally only those of one type. |
| `terrain_get()` | Read one terrain (index -1 is the decoration). |
| `categories()` | List the categories of a TileSet: the terrains of type "category" that other terrains can match as. |
| `terrain_add()` | Add a terrain to a TileSet and return its index. type: match_tiles (default), match_vertices or category; categories name the categories the terrain matches as. An icon is a resource path or {source_id, coord}. |
| `terrain_update()` | Change a terrain: rename it, change its color or type, set the categories it matches as, give it an icon (null removes it) or move it to another index. Whatever is not passed stays as it is. |
| `terrain_swap()` | Swap the positions of two terrains; the tiles and rules that use them follow. |
| `terrain_remove()` | Remove a terrain. The tiles that stood for it become plain tiles and the other terrains are renumbered. |
| `decoration_update()` | Change the built-in decoration (the name, color and icon shown for tiles that fill empty cells next to a terrain). Tiles become decoration tiles with better_terrain.tile_type_set. |
| `tiles_list()` | List the tiles of a TileSet that stand for a terrain (optionally of one terrain, "decoration" included) with their peering and symmetry. |
| `tile_get()` | Read one tile's Better Terrain data: the terrain it stands for, its peering directions and its symmetry. |
| `tile_type_set()` | Make tiles stand for a terrain ("decoration" for tiles that fill empty cells, "none" to take them out of every terrain). Pass x, y for one tile or rect = {x, y, w, h} for a block of tiles. |
| `tile_peering_add()` | Add matching rules to a tile: in each listed direction the neighbouring cell must hold one of the given terrains. Tiles without rules fit anywhere. |
| `tile_peering_remove()` | Remove matching rules of a tile: the listed directions, either all of their terrains or only the given ones. |
| `tile_peering_set()` | Replace every matching rule of a tile: peering = {"right_side": ["Grass"], "bottom_side": ["Grass"]} (directions left out have no rule). |
| `tile_symmetry_set()` | Set how a tile may be mirrored or rotated when it is placed: none, mirror, flip, reflect, rotate_clockwise, rotate_counter_clockwise, rotate_180, rotate_all or all. |
| `assign_blob()` | Make a block of tiles (rect = {x, y, w, h}, 2x2 or 3x3) the autotile of one terrain: every tile gets the matching rules of its place in the block (centre, edge, corner), so the solver picks the right tile. Works for match_tiles and match_vertices terrains. |
| `cell_get()` | Read the terrain of one cell of a layer: the terrain index or empty / non_terrain, and the tile it holds. |
| `cells_read()` | List the used cells of a layer with the terrain each one holds (optionally inside a rect). |
| `cell_set()` | Paint one cell with a terrain ("decoration" or an empty cell with -1 / "empty"); the autotile solver runs over the cell and its neighbours unless update is false. |
| `cells_set()` | Paint cells with a terrain (cells = [[x, y], ...] or rect = {x, y, w, h}); the autotile solver runs over them and their neighbours unless update is false. |
| `cells_replace()` | Change cells that already show a tile of another terrain into the same shape of the given terrain (a grass edge becomes a stone edge), without running the solver. |
| `fill()` | Flood-fill from a cell: every cell connected to it that holds the same terrain gets the new terrain, then the solver runs over the filled area. |
| `update()` | Run the Better Terrain solver on cells (cells = [[x, y], ...] or rect), or on the whole layer when neither is given. |
| `save()` | Write a TileSet resource to disk after edits made with save = false. |

**Dialogic 2 — extension (11 tools)**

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

**Nexus Quest Weaver — extension (11 tools)**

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

Writing an adapter for another addon is plain GDScript — see [Writing your own tools (GDScript extensions)](#writing-your-own-tools-gdscript-extensions).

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

The pattern is always the same: `search_tools` finds the right tool, `discover_tools` unlocks a group when needed, and the file tools work even with the editor closed.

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
| Extension tools missing after installing an addon | Call `refresh_tools`, then `detect_addons`, then activate the group with `discover_tools`. |
| Tool calls fail with `UNSUPPORTED` | The companion addon (Better Terrain / Dialogic / Quest Weaver) is not installed in the project; install it or remove that tool from your request. |
| Two editors open on the same project | Each instance takes its own port in the 6650–6669 band; the registry keys on the project path, so keep one editor per project. |
| `get_godot_version` fails | Set `GODOT_BIN` to your Godot 4.7+ binary. |
| No bridge in a headless editor run (`godot --headless -e ...`) | The plugin does not start its server when the display server is headless: importing or reimporting a project recompiles scripts and the server thread would crash the process. Set `GODOT_MCP_ALLOW_HEADLESS=1` to start it anyway (for scripted editing only). |

## Development

```bash
go build ./... && go test ./...
```

The test suite includes a protocol-level simulator that exercises the bridge: group activation, catalog visibility, tool search and call routing. The addon was smoke-tested against Godot **4.7.2-stable** headless: plugin load with zero script errors, full tool catalog and round-tripped tool calls.

`cmd/e2e-client` is a tiny WebSocket client for the editor bridge — useful when debugging the addon directly (it reads the machine registry, authenticates, sends one JSON-RPC call and prints the result).

## License

MIT — see [LICENSE](LICENSE). The companion addons (Better Terrain, Dialogic 2, Nexus Quest Weaver) are **not bundled**; the extension adapters only call their APIs when you have them installed.
