# godot-mcp-extended

MCP (Model Context Protocol) server for **Godot 4.7+** that lets AI coding agents open, inspect and edit your game project — with a **dedicated editor panel** ("Godot MCP" tab next to 2D/3D), **undo/redo of agent edits**, **extension packs** for third-party addons, and a modern MCP protocol surface (**Tasks, Skills and Elicitation** per 2025-11-25/2026-07-28).

- **259 tools** in total: 13 that work with the editor closed, 54 editor/history tools, and 192 in **21 on-demand groups** activated with one call.
- **Minimal always-visible surface**: at boot only the meta, file and history tools are visible; on-demand groups unlock when needed so the tool list stays readable.
- **Dedicated editor panel**: live agent feed, persistent command log, extension manager (install/enable/disable/remove), undo/redo history, tool documentation, groups/skills manager, runtime monitor and settings.
- **GDScript extensions, individually installable**: drop a `.gd` file or install an extension (`addons/<addon>/mcp_extensions/`) and its tools appear in the server — no Go code, no rebuild. Every [godot-mcp-extensions](https://github.com/reaver961025/godot-mcp-extensions) extension (Better Terrain, Dialogic, Nexus Quest Weaver) is a standalone addon with its own GitHub release, and the **panel marketplace** detects, downloads and installs them on demand.
- **Full MCP protocol**: negotiates 2024-11-05 → 2026-07-28; official `io.modelcontextprotocol/tasks` and `io.modelcontextprotocol/skills` extensions; form elicitation with an MRTR fallback (`InputRequiredResult`); `ask_user` and `mcp_undo`/`mcp_redo`/`mcp_history` tools.
- **Secure by default**: the addon listens on loopback with a per-instance token; file operations are sandboxed to the project directory and `.git`/`.godot`/`project.godot` are protected.

> **Migrating 1.5 → 2.0**: the 47 Better Terrain / Dialogic / Quest Weaver tools moved to the [godot-mcp-extensions](https://github.com/reaver961025/godot-mcp-extensions) pack. Core 2.0 detects them automatically once the pack is installed; `detect_addons` tells you what is missing. Everything else works the same.

> Versión en español: [README.md](README.md)

## What's new in 2.1

| Area | What changes |
| --- | --- |
| Panel marketplace | New **Catálogo** (catalog) sub-tab: queries the [godot-mcp-extensions](https://github.com/reaver961025/godot-mcp-extensions) releases, compares installed vs available versions (from the `mcp_extension.json` manifests) and **installs/updates/uninstalls each extension on demand** — downloads the ZIP, extracts it into `addons/` with a backup, hot-reloads and notifies `tools/list_changed`. |
| Individual extensions | The pack split into one-by-one installable addons (`mcp_ext_better_terrain`, `mcp_ext_dialogic`, `mcp_ext_quest_weaver`), each with a manifest, `plugin.cfg`, README and its own release (`better_terrain-v1.0.0`, `dialogic-v1.0.0`, `quest_weaver-v1.0.0`, `pack-v1.0.0`). Install only the one you want. |
| Typed docs | TOOL_REFERENCE now covers the 259 core tools with full parameter tables; the READMEs show typed parameters tool by tool. |

## What's new in 2.0

| Area | Change |
| --- | --- |
| Editor panel | **Godot MCP** main-screen tab with a live agent feed, persistent log, extension manager, undo/redo history, tool docs, groups/skills, runtime monitor and settings. Disable it with the project setting `godot_mcp_extended/panel_enabled`. |
| Undo/redo | A file journal (`res://.godot-mcp/`) records every agent edit that touches disk: `mcp_undo`/`mcp_redo`/`mcp_history` from the client plus panel buttons. Node-tree mutations also flow through Godot's own undo history (Ctrl+Z works). |
| Extension packs | The loader discovers `res://addons/*/mcp_extensions/**` and `res://mcp_extensions/**`, with per-suite enable state (`res://.godot-mcp/extensions.cfg`) and server notification (`mcp.catalog_changed`) so MCP clients receive `tools/list_changed` instantly. |
| Tasks | Long-running tools (runtime, editor) declare `execution.taskSupport`; clients opting into the Tasks extension get a `CreateTaskResult` and poll with `tasks/get`/`tasks/result`/`tasks/cancel`/`tasks/update`. |
| Skills | The official `io.modelcontextprotocol/skills` extension: 6 builtin Godot skills (scenes, tiles, runtime, testing, extension authoring, project setup) + project skills in `res://skills/`. Read via `skills/list`, `skills/get` and `resources/read`. |
| Elicitation | The `ask_user` tool: asks the human through elicitation/create (when the client declares it), through the Godot panel (dialog with buttons), or through MRTR (`InputRequiredResult` + `requestState`) on stateless 2026 clients. |

## How it works

```text
┌──────────────┐   MCP (stdio or streamable HTTP)   ┌──────────────────────┐
│  AI client   │ ◄─────────────────────────────────► │   Go MCP server      │
│              │   tools + skills + tasks +          │  godot-mcp-extended  │
└──────────────┘   elicitation                      └─────────┬────────────┘
                                     13 tools ───────┘          │ WebSocket + JSON-RPC 2.0
                                     (no editor needed)         │ per-instance token
                                                                ▼
                                                   ┌─────────────────────────┐
                                                   │  Godot editor addon      │
                                                   │  addons/godot_mcp_ext…   │
                                                   │  • builtin commands      │
                                                   │  • 21 on-demand groups   │
                                                   │  • extension packs       │
                                                   │  • undo/redo journal     │
                                                   │  • "Godot MCP" panel     │
                                                   └─────────────────────────┘

    ┌──────────────────────┐   WebSocket (runtime hub, band 6670-6689) ┌─────────────┐
    │   Go MCP server      │ ◄──────────────────────────────────────── │ RUNNING     │
    │   (runtime group)    │     the game autoload dials in            │ GodotMCPRun │
    └──────────────────────┘                                           └─────────────┘
```

The **Go server** speaks MCP to your AI client and JSON-RPC 2.0 over WebSocket to the editor. The **addon** runs inside the editor, executes tools on the main thread (they touch `EditorInterface`), records every call in the journal and feeds the panel. Server and editor notify each other: agent activity (with client name), skills/groups snapshots, runtime status and catalog-changed events flow both ways in real time.

Supported clients (copy-paste configs in [docs/clients.md](docs/clients.md)): OpenCode, pi, Claude Desktop, Claude Code, Cursor, VS Code (GitHub Copilot), Zed, Cline, Windsurf, Continue and Gemini CLI.

## Installation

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

Copy `addons/godot_mcp_extended/` into your Godot project and enable **Godot MCP Extended** under *Project → Project Settings → Plugins*. The editor Output panel shows:

```text
MCP: godot-mcp-extended listening on 127.0.0.1:6650
```

A **Godot MCP** tab appears in the editor's main screen bar (next to 2D/3D/Script): that is the dedicated panel; details below.

### 3. Extensions (optional, one by one)

Third-party addon suites are no longer builtin and each one installs separately. The comfortable way is the **panel marketplace**: open **Godot MCP → Catálogo → Actualizar catálogo** and press Instalar on the extension you want (Better Terrain, Dialogic or Nexus Quest Weaver). The panel downloads the release ZIP, extracts it into `addons/`, refreshes the catalog and your MCP clients receive `tools/list_changed`.

Manually, download the extension ZIP from [releases](https://github.com/reaver961025/godot-mcp-extensions/releases) and unpack it at the project root:

```bash
curl -L -o /tmp/better_terrain.zip \
  https://github.com/reaver961025/godot-mcp-extensions/releases/download/better_terrain-v1.0.0/better_terrain-1.0.0.zip
unzip /tmp/better_terrain.zip -d <your-project>
```

Use `detect_addons` to check which addons have their suites present, and activate their groups with `discover_tools`.

### 4. Point your client at the server

Copy-paste configs for your client in [docs/clients.md](docs/clients.md). The standard case (Claude Desktop / Cursor / Cline):

```json
{
  "mcpServers": {
    "godot": {
      "command": "godot-mcp-extended",
      "args": ["--project", "/path/to/your/project"]
    }
  }
}
```

### Verify the installation

With the editor open and the addon enabled:

```text
> get_status()
{"editor_connected": true, "project_path": "...", "total_tools": 259, ...}
> refresh_tools()
```

## The "Godot MCP" panel (editor main screen)

The tab appears next to **2D/3D** and concentrates all MCP bridge controls:

| Tab | Content |
| --- | --- |
| **Actividad** | Live feed of every agent call (time, client, tool, duration, OK/ERROR) + usage dashboard: top tools, error rate, average duration, hourly activity. |
| **Log** | Persistent command log with text filter and export to `user://godot_mcp/logs/`. |
| **Extensiones** | Installed suites (builtin + packs) with state; double-click to enable/disable (persisted in `res://.godot-mcp/extensions.cfg`); install packs from a ZIP URL or local file; refreshes the catalog and notifies MCP clients. |
| **Catálogo** | Extension marketplace: lists the godot-mcp-extensions releases with installed vs available version; per-row Instalar / Actualizar / Desinstalar buttons (double-click = install/update); download, guarded extraction with backup and hot catalog reload. |
| **Historial** | Agent edit journal with per-step **Undo/Redo**, access to the editor's native undo/redo, and a clear button. |
| **Docs** | Command documentation: every registered tool with description, group, annotations and JSON schema, searchable, with a copyable example. |
| **Grupos/Skills** | On-demand tool groups with activation state and the **MCP Skills** listing (builtin + project) with contents. |
| **Runtime** | Play/Stop/Run-scene buttons, runtime hub status (game connected, pid) and a `runtime_*` call feed. |
| **Ajustes** | Bridge state (port, clients, tools, journal), panel on/off, token copy. |

Events flow both ways: the server emits activity (including the file tools that never reach the editor) and the panel can react (enabling an extension refreshes the catalog and your MCP client receives `tools/list_changed`).

## Modern MCP protocol

### Versions

Automatic negotiation in `initialize` (and `server/discover` for stateless 2026 clients): `2026-07-28`, `2025-11-25`, `2025-06-18`, `2025-03-26`, `2024-11-05`. The advertised capabilities adapt to the client's version (Tasks/extension declarations only appear where the spec defines them).

### Tasks (`io.modelcontextprotocol/tasks`)

Long-running tools declare `execution.taskSupport: "optional"` (runtime_*, editor tools). With the client's opt-in (`tasks` capability on 2025-11-25 or per-request `_meta` on 2026), the server answers:

```json
{"resultType": "task", "taskId": "…", "status": "working", "ttlMs": 3600000, "pollIntervalMs": 500}
```

and the client polls with `tasks/get`, collects the result with `tasks/result`, delivers input for `input_required` tasks with `tasks/update`, and cancels with `tasks/cancel`. Status changes also arrive as `notifications/tasks`.

### Skills (`io.modelcontextprotocol/skills`)

The server exposes **Agent Skills** (directories with a `SKILL.md`):

- **Builtin**: `godot-scene-workflow`, `godot-tiles-workflow`, `godot-debug-workflow`, `godot-runtime-testing`, `godot-extension-authoring`, `godot-project-setup`.
- **Project**: `res://skills/<name>/SKILL.md` (shared with the team) and `res://.godot-mcp/skills/`.

```text
> skills/list          → manifests with uri, frontmatter and files
> resources/read {"uri": "skill://godot-tiles-workflow/SKILL.md"}
```

### Elicitation and `ask_user`

`ask_user(message, kind: confirm|text|choice, choices, target)` puts a question to the human:

1. **MCP client** — if it declared the `elicitation` capability, the server sends `elicitation/create` (form mode) and returns `{action, answer}`.
2. **Godot panel** — if the editor is connected, the panel opens a dialog with Accept/Decline/Cancel; the answer flows back over the bridge (`panel.elicit`).
3. **MRTR** — on stateless clients without elicitation, the server returns an `InputRequiredResult` (`resultType: input_required`, `inputRequests`, `requestState`); the client retries the call echoing `requestState` plus the answers (`inputResponses`) and the call completes.

## Server reference

| Flag | Default | Meaning |
| --- | --- | --- |
| `--project` | cwd | Godot project path (walks up to the nearest `project.godot`) |
| `--transport` | `stdio` | `stdio` \| `http` \| `all` |
| `--http-addr` | `127.0.0.1:8642` | HTTP listen address (with `http`/`all`) |
| `--token` | — | Bearer token for HTTP (required for non-loopback binds) |
| `--read-only` | off | Disables every mutating tool |
| `--version` | — | Print the version and exit |

| Environment variable | Meaning |
| --- | --- |
| `GODOT_BIN` | Godot binary for `get_godot_version` (default: `godot` on `PATH`) |
| `GODOT_MCP_PROJECT` | Same as `--project` |
| `GODOT_MCP_EDITOR_PORT` | Pins the addon WebSocket port (default band: 6650–6669) |
| `GODOT_MCP_REGISTRY_DIR` | Overrides the machine registry directory |

## The tool catalog

Tools are organized by visibility layer:

1. **Meta (4), files (8) and `ask_user`** — always visible; files work **without the editor**.
2. **Editor (51) + history (`mcp_undo`, `mcp_redo`, `mcp_history`)** — appear on their own when the editor connects.
3. **On-demand groups (192 tools in 21 groups)** — hidden until the model (or you) activates them with `discover_tools`: native tiles, engine groups, `panel` and `runtime`.

Wire names use `_`: the addon registers `tilemap.cell_set` and your client sees `tilemap_cell_set`. Activating a group emits `tools/list_changed`, so clients that support it update their list live. `{"request": [], "reset": true}` deactivates everything.

```text
> discover_tools {"request": ["tileset"]}
```

### Meta tools (4) — always visible

| Tool | What it does | Parámetros con tipos |
| --- | --- | --- |
| `search_tools` | Search the catalog by keyword; returns tools with parameters and group. | `query: string`**, `limit: integer` |
| `discover_tools` | Activate on-demand groups by name or keyword (`{"request": ["tileset"]}`); without `request` lists the available groups. | `request: array de string`, `activate: boolean`, `reset: boolean \| array` |
| `refresh_tools` | Hot re-detects GDScript extensions and packs (after adding/editing a suite). | — |
| `get_status` | Bridge state: editor connected, visible/registered tools, groups and protocol capabilities. | — |

### File tools (8) — no editor needed

| Tool | What it does | Parámetros con tipos |
| --- | --- | --- |
| `list_project_files` | List project files with a glob filter and limit. | `path: string`, `pattern: string`, `recursive: boolean` |
| `read_file` | Read a text file from the project (size-limited). | `path: string`**, `line_start: integer`, `line_count: integer` |
| `write_file` | Write a text file (sandboxed to the project; protects `project.godot`, `.godot`, `.git`). | `path: string`**, `content: string`** |
| `search_in_project` | grep-style text search with context. | `query: string`**, `pattern: string`, `is_regex: boolean`, `max_results: integer` |
| `detect_addons` | Report which addon packs/suites are installed and which groups they unlock. | — |
| `get_godot_version` | Detected Godot version (binary or connected editor). | — |
| `ask_user` | Ask the human (elicitation / Godot panel / MRTR). | `message: string`**, `kind: string`=confirm, `choices: array de string`, `default: cualquier valor`, `title: string`, `target: string`=auto, `description: string` |
| `get_status`… | Meta/status covered above; these fill the no-editor layer. | — |

### Editor tools (51) — with the editor connected

Scene (11): `scene_get_tree`, `scene_open`, `scene_close`, `scene_save`, `scene_create`, `scene_run`, `scene_stop`, `scene_list`, `scene_instantiate`, `scene_set_main_scene`, `scene_get_changes`.

Nodes (14): `node_create`, `node_delete`, `node_get_property`, `node_set_property`, `node_list_properties`, `node_call_method`, `node_set_script`, `node_duplicate`, `node_rename`, `node_reparent`, `node_move_child`, `node_list_signals`, `node_connect_signal`, `node_disconnect_signal`.

Scripts (5): `script_create`, `script_read`, `script_write`, `script_list`, `script_run_snippet`.

Editor (10): `editor_get_settings`, `editor_set_setting`, `editor_screenshot`, `editor_take_screenshot_file`, `editor_run_snippet`, `editor_get_open_scenes`, `editor_focus_scene`, `editor_execute_menu`, `editor_get_layout`, `editor_version`.

Project (9): `project_get_setting`, `project_set_setting`, `project_list_resources`, `project_get_autoloads`, `project_add_autoload`, `project_remove_autoload`, `project_get_input_map`, `project_add_input_action`, `project_set_main_scene`.

History (3): `mcp_undo`, `mcp_redo`, `mcp_history`.

Node mutations (`node_*`, `scene_instantiate`) also go through Godot's **EditorUndoRedoManager**: Ctrl+Z in the editor undoes them like any manual edit. Disk-touching calls land in the file journal.

### `panel` group (3) — on demand

| Tool | What it does | Parámetros con tipos |
| --- | --- | --- |
| `panel_elicit` | Internal route for `ask_user` into the panel (button dialog). | — |
| `panel_runtime_control` | Start/stop the game from the editor (`run`, `run_scene`, `stop`). | — |
| `panel_server_info` | Local bridge state: port, suites, journal, Godot version. | — |

## Undo/redo of agent edits

Two layers working together:

1. **File journal (MCP)** — before every mutating call, candidate files are snapshotted (the `res://` paths present in the parameters + the open scene + `project.godot`); after the call, only files whose bytes actually changed are recorded (before/after stored under `res://.godot-mcp/history/`). `mcp_undo` restores the previous bytes and reloads open scenes; `mcp_redo` re-applies. The journal persists across sessions (100-entry cap).
2. **Godot's native history** — node-tree mutations are wrapped in `EditorUndoRedoManager` actions: Ctrl+Z in the editor undoes what the agent did, and the panel exposes dedicated buttons.

## Tiles: TileSet, TileMapLayer and autotile

The three native tile groups remain in the core (`tileset` 35, `tilemap` 21, `autotile` 18 tools). Full parameter reference in [docs/TOOL_REFERENCE.md](docs/TOOL_REFERENCE.md).

- **`tileset_*`** — edits the **TileSet resource** (.tres) on disk: atlas sources, tiles, alternatives, physics/navigation/occlusion/data layers, animations and patterns.
- **`tilemap_*`** — paints on **TileMapLayer nodes** of the open scene: single cells, rects, patterns, lines, cell reads.
- **`autotile_*`** — paints with **Godot's native terrains** (terrain sets, peering bits) so edges pick the right tile automatically.

For **Better Terrain** (categories, decoration, symmetry-aware peering) use the [godot-mcp-extensions](https://github.com/reaver961025/godot-mcp-extensions) pack — its 25 `better_terrain_*` tools are documented in the pack's [docs/better_terrain_tools.md](https://github.com/reaver961025/godot-mcp-extensions/blob/main/docs/better_terrain_tools.md).

## Engine groups (17 groups, 101 tools) — on demand

Engine-side tools, no third-party addons. Activated with `discover_tools` when the work needs them: `animation` (9), `audio` (7), `resources` (6), `domain` (10), `environment` (5), `shader` (7), `shader_graph` (8), `navigation` (4), `translation` (9), `physics` (9), `uid` (4), `utility` (7), `diff` (4), `import` (3), `logs` (4), `debugger` (2), `engine` (3).

Full parameters, tool by tool, in [docs/TOOL_REFERENCE.md](docs/TOOL_REFERENCE.md).

## `runtime` group — control the RUNNING game (14) — on demand

Controls the **running game** through a WebSocket hub the game dials into (band 6670-6689, pinned with `GODOT_MCP_RUNTIME_PORT`). Bootstrap: `runtime_install` once per project, then run the game (F5 or `scene_run`). Once the game is up the editor is not required — the channel is game ⇄ server. `runtime_freeze`/`runtime_step` enable frame-by-frame debugging; `runtime_eval` compiles at runtime, so debug builds are required (editor runs are).

Tools: `runtime_install`, `runtime_uninstall`, `runtime_ping`, `runtime_get_tree`, `runtime_get_node`, `runtime_set_node`, `runtime_call_method`, `runtime_emit_signal`, `runtime_input`, `runtime_freeze`, `runtime_unfreeze`, `runtime_step`, `runtime_screenshot`, `runtime_eval`.

## GDScript extensions and packs

Adding tools does not require touching the Go server:

```gdscript
@tool
class_name MyGameplayTools
extends MCPExtension


func register(registry: MCPToolRegistry, _server: Node) -> void:
	registry.add("gameplay.spawn_wave", _spawn_wave,
		MCPToolOptions.new()
			.with_description("Spawn an enemy wave at origin.")
			.with_group("gameplay", "Project gameplay tools", ["enemy", "spawn"]))


func _spawn_wave(params: Dictionary) -> Dictionary:
	return {"success": true, "spawned": int(params.get("size", 5))}
```

Call `refresh_tools` and the tools appear. The loader discovers extensions in:

- `res://addons/godot_mcp_extended/extensions/**` (builtin),
- `res://addons/*/mcp_extensions/**` (installable packs),
- `res://mcp_extensions/**` (loose project suites),

and honors the per-suite enable state in `res://.godot-mcp/extensions.cfg` (the panel edits it for you). Full authoring guide in [docs/EXTENDING.md](docs/EXTENDING.md); templates and third-party suites in [godot-mcp-extensions](https://github.com/reaver961025/godot-mcp-extensions).

## Typical workflow

```text
You:      "Add a StaticBody2D platform to the main scene, 64px tall."
Agent →   get_status()
          ← editor connected, Godot 4.7.2
Agent →   scene_get_tree()                       ← finds the parent node
Agent →   node_create("Platform", "StaticBody2D", "World")
Agent →   node_set_property("World/Platform", "scale", "Vector2(1, 4)")
Agent →   scene_save()

You:      "Now paint the level floor with autotile grass."
Agent →   discover_tools {"request": ["tilemap", "autotile"]}
Agent →   autotile_paint_connect { "node": "World/Ground", ... }

You:      "That broke the scene; go back."
Agent →   mcp_undo {}                            ← file journal
```

The pattern is always the same: `search_tools` finds the tool, `discover_tools` unlocks the group if needed, and the file tools work even with the editor closed. When the agent is unsure, `ask_user` asks you directly (through elicitation or a panel dialog).

## Security

- The editor bridge listens on `127.0.0.1` (band 6650–6669) with a **per-instance token** (256 bits) published only to the local machine registry; the runtime hub (6670–6689) validates against the same registry.
- File tools are **sandboxed** to the project directory; `project.godot`, `.godot/` and `.git/` are write-protected.
- HTTP outside loopback requires an explicit `--token`.
- The journal and token stay on your machine/project; nothing leaves it.

## Troubleshooting

| Symptom | Fix |
| --- | --- |
| `no running Godot editor found` | Open the project in Godot with the addon enabled and call `refresh_tools`. |
| An extension's suites are missing from the catalog | Install it from the panel (**Catálogo**), check `addons/mcp_ext_*/`, `detect_addons`, and that the suite is not disabled (`res://.godot-mcp/extensions.cfg` / panel). |
| `unknown tool` for a group tool | Activate the group with `discover_tools` (the reference maps every tool to its group). |
| Edits missing from the journal | Only calls that touch disk create journal entries; node mutations go through the native history (Ctrl+Z or panel buttons). |
| `ask_user` returns `input_required` | Your client supports neither elicitation nor the panel: answer by retrying with `requestState` + `inputResponses` (MRTR) or open the editor. |
| Panel not showing | Check the project setting `godot_mcp_extended/panel_enabled` and that the **Godot MCP** tab is visible in the editor bar. |
| Headless / CI | Start with `GODOT_MCP_ALLOW_HEADLESS=1` to run the bridge inside a headless editor. |

## Development

```bash
go build ./... && go vet ./... && go test ./...
```

Tests include an editor-protocol simulator (e2e). Layout:

```text
cmd/godot-mcp-extended/   MCP server (stdio + streamable HTTP)
internal/mcp              protocol types (2024-11-05 → 2026-07-28)
internal/server           dispatcher: initialize, tools, resources, skills, tasks
internal/tasks            Tasks extension (working→terminal lifecycle, TTL, input)
internal/skills           Skills extension (builtin + project SKILL.md, skill://)
internal/clientio         server→client channel (elicitation)
internal/bridge           editor WebSocket + panel events
internal/runtimehub       running-game hub
internal/catalog          catalog with on-demand groups
addons/godot_mcp_extended/  addon: core, commands, extensions, panel, history
skills/                   builtin server skills (SKILL.md)
```

## License

MIT — see [LICENSE](LICENSE). Third-party notice in [NOTICE.md](NOTICE.md). The individual third-party addon extensions live at [godot-mcp-extensions](https://github.com/reaver961025/godot-mcp-extensions) (MIT).

## Full reference

- [docs/TOOL_REFERENCE.md](docs/TOOL_REFERENCE.md) — typed parameters for the core's 259 tools, tool by tool.
- [docs/EXTENDING.md](docs/EXTENDING.md) — writing suites and packs (GDScript).
- [docs/PROTOCOL.md](docs/PROTOCOL.md) — wire protocol (Go ⇄ addon) and the MCP channel (tasks/skills/elicitation/MRTR).
- [docs/PANEL.md](docs/PANEL.md) — the editor panel and its events.
- [docs/clients.md](docs/clients.md) — MCP client configs.
