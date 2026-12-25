# godot-mcp-extended

MCP server (**Model Context Protocol**, revision **2026-07-28**) for **Godot 4.7+**: connects your AI coding agent to the editor and the project — open, inspect and edit scenes, nodes, scripts, resources and project settings; drive the **running game**; and ask you directly when it needs a decision. All of it with a **dedicated editor panel** ("Godot MCP" tab, next to 2D/3D), **undo/redo of agent edits**, GDScript extensibility without recompiling, and an extension **marketplace** built into the panel.

- **259 tools** across three visibility layers: **13** always visible (they work with the editor closed), **57** more that appear when the editor connects (70 without activating anything) and **189 in 21 on-demand groups** you enable with a single call (`discover_tools`), keeping the tool list readable.
- **Every tool documented with its typed parameters**: the tables below and [docs/TOOL_REFERENCE.md](docs/TOOL_REFERENCE.md) reproduce the JSON schemas as they travel on the wire.
- **Editor panel**: live agent feed, command log, extension manager, one-click marketplace, undo/redo history, docs for every tool, groups & skills manager, runtime monitor and settings.
- **Full protocol**: official **Tasks** (`io.modelcontextprotocol/tasks`), **Skills** (`io.modelcontextprotocol/skills`) and **Elicitation** extensions, with three ask-a-human routes (client, editor panel, MRTR for stateless clients).
- **Real undo/redo**: a file journal for everything that touches disk (`mcp_undo`/`mcp_redo`/`mcp_history` from the client, buttons in the panel) plus Godot's native history for the node tree (Ctrl+Z undoes agent edits).
- **Extensible without touching Go**: drop a `.gd` suite or install a pack in `addons/<addon>/mcp_extensions/` and its tools appear hot. Every extension in [godot-mcp-extensions](https://github.com/reaver961025/godot-mcp-extensions) (Better Terrain, Dialogic, Nexus Quest Weaver) is an independent addon with its own GitHub release, and the panel marketplace detects, downloads, installs and updates it.
- **Safe by default**: the addon listens on loopback with a per-instance token; file tools are sandboxed to the project directory; `.git`, `.godot` and `project.godot` are write-protected.

## How it works

```text
┌──────────────┐   MCP (stdio or HTTP streamable)   ┌──────────────────────┐
│  AI client   │ ◄────────────────────────────────► │  Go MCP server      │
│              │   tools + skills + tasks +         │  godot-mcp-extended  │
└──────────────┘   elicitation                     └─────────┬────────────┘
                                     13 tools ───────────────┘│ WebSocket + JSON-RPC 2.0,
                                     (no editor)              │ per-instance token
                                                               ▼
                                                  ┌─────────────────────────┐
                                                  │  Godot editor addon     │
                                                  │  addons/godot_mcp_ext…  │
                                                  │  • built-in commands    │
                                                  │  • 21 on-demand groups  │
                                                  │  • extension packs     │
                                                  │  • undo/redo journal    │
                                                  │  • "Godot MCP" panel    │
                                                  └─────────────────────────┘

    ┌──────────────────────┐   WebSocket (runtime hub, band 6670-6689) ┌─────────────┐
    │  Go MCP server       │ ◄───────────────────────────────────────── │ PLAYING     │
    │  (runtime group)     │      the autoload agent dials in           │ GodotMCPRun │
    └──────────────────────┘                                             └─────────────┘
```

The **Go server** speaks MCP with your AI client and JSON-RPC 2.0 over WebSocket with the editor. The **addon** runs inside the editor: it executes tools on the main thread (they touch `EditorInterface`), records every call in the journal and feeds the panel. Server and editor notify each other: agent activity (with the client name), skills/group snapshots, runtime state and catalog notices flow both ways in real time.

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

Copy `addons/godot_mcp_extended/` into your Godot project and enable **Godot MCP Extended** in *Project → Project Settings → Plugins*. The editor Output panel shows:

```text
MCP: godot-mcp-extended listening on 127.0.0.1:6650
```

The editor tab bar gains **Godot MCP** (next to 2D/3D/Script): that is the dedicated panel, described below.

### 3. Extensions (optional, one at a time)

The third-party addon suites (Better Terrain, Dialogic, Nexus Quest Weaver) are not built in: each one is an independent addon you install separately. The easy way is the **panel marketplace**: open **Godot MCP → Catalog → Refresh catalog** and press Install on the extension you want. The panel downloads the release ZIP, extracts it into `addons/` (with backup), hot-reloads the catalog and your MCP clients get `tools/list_changed`.

> If your network shares an IP (office, CI) and the catalog returns `HTTP 403` —GitHub's anonymous cap is 60 requests/hour per IP— export `GODOT_MCP_GITHUB_TOKEN` with a personal token and the catalog will use it automatically; you can also set it in `res://.godot-mcp/panel.cfg` under `[marketplace]` as `token = "…"`.

Manually: download the ZIP from [godot-mcp-extensions/releases](https://github.com/reaver961025/godot-mcp-extensions/releases) and unzip it at the project root:

```bash
curl -L -o /tmp/better_terrain.zip \
  https://github.com/reaver961025/godot-mcp-extensions/releases/download/better_terrain-v1.0.0/better_terrain-1.0.0.zip
unzip /tmp/better_terrain.zip -d <your-project>
```

Check which suites landed with `detect_addons` and activate their groups with `discover_tools {"request": ["better_terrain"]}` (or whichever you need).

### 4. Point your client at the server

Copy-paste config for your client in [docs/clients.md](docs/clients.md). The standard case (Claude Desktop / Cursor / Cline):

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
{"editor_connected": true, "project_path": "...", "visible_tools": 70, "total_tools": 259, ...}
> refresh_tools()
```

It also works with the editor closed: the meta and file tools (and `ask_user` through your client) do not need the editor.

## The "Godot MCP" panel (main-screen editor tab)

The tab sits next to **2D/3D** and concentrates the bridge controls:

| Sub-tab | Contents |
| --- | --- |
| **Actividad** | Live feed of every agent call (time, client, tool, duration, OK/ERROR) + usage dashboard: top tools, error rate, mean duration, hourly activity. |
| **Log** | Persistent command log with text filter and export to `user://godot_mcp/logs/`. |
| **Extensiones** | Installed suites (built-in + packs) with their state; double-click to enable/disable (persisted in `res://.godot-mcp/extensions.cfg`); install packs from a ZIP URL or local file; reloads the catalog and notifies MCP clients. |
| **Catálogo** | Extension marketplace: lists godot-mcp-extensions releases with installed vs. available versions; per-row Install / Update / Uninstall buttons (double-click = install/update); download, extraction with backup and hot catalog reload. |
| **Historial** | The agent-edit journal with per-step **Undo/Redo**, access to the editor's native undo/redo and a purge button. |
| **Docs** | Command docs: every registered tool with description, group, annotations and JSON schema, with search and a copyable example. |
| **Grupos/Skills** | On-demand groups with their activation state and the **MCP skills** list (built-in + project) with their content. |
| **Runtime** | Play/Stop/current-scene buttons, runtime hub state (game connected, pid) and a feed of `runtime_*` calls. |
| **Ajustes** | Bridge state (port, clients, tools, journal), enable/disable the panel, copy token. |

Events flow both ways: the server emits activity (including file tools, which bypass the editor) and the panel reacts (enabling an extension refreshes the catalog and your MCP client gets `tools/list_changed`).

### Screenshot tour (real Godot 4.7.2 editor)

The screenshots below come from a real **Godot 4.7.2** editor with the addon enabled; use them as a visual tutorial of every sub-tab (tab labels are shown exactly as they appear in the UI).

**Overview** — the **Godot MCP** tab sits on the main screen, next to 2D/3D:

![Overview of the "Godot MCP" panel in Godot 4.7.2](docs/screenshots/00_editor.png)

**Actividad** — live feed of every agent call (time, client, tool, duration, OK/ERROR) plus a usage dashboard: top tools, error rate, mean duration and hourly activity:

![Actividad sub-tab: live feed and usage dashboard](docs/screenshots/01_actividad.png)

**Log** — persistent command log with text filter and export to `user://godot_mcp/logs/`:

![Log sub-tab: persistent log with filter and export](docs/screenshots/02_log.png)

**Extensiones** — installed suites (built-in + packs) with their state; double-click to enable/disable; install packs from a ZIP URL or a local file:

![Extensiones sub-tab: installed suites and packs](docs/screenshots/03_extensiones.png)

**Catálogo** — the extension marketplace: godot-mcp-extensions releases with installed vs. available versions and per-row Install / Update / Uninstall buttons:

![Catálogo sub-tab: extension marketplace](docs/screenshots/04_catalogo.png)

**Historial** — the agent-edit journal with per-step Undo/Redo, access to the editor's native undo/redo and a purge button:

![Historial sub-tab: journal with undo/redo](docs/screenshots/05_historial.png)

**Docs** — every registered tool with description, group, annotations and JSON schema, with search and a copyable example:

![Docs sub-tab: tool documentation](docs/screenshots/06_docs.png)

**Grupos/Skills** — the 21 on-demand groups with their activation state and the MCP skills list (built-in + project) with their content:

![Grupos/Skills sub-tab: on-demand groups and skills](docs/screenshots/07_grupos_skills.png)

**Runtime** — Play/Stop/current-scene buttons, runtime hub state (game connected, pid) and a feed of `runtime_*` calls:

![Runtime sub-tab: running game control](docs/screenshots/08_runtime.png)

**Ajustes** — bridge state (port, clients, tools, journal), enable/disable the panel, copy token:

![Ajustes sub-tab: bridge state](docs/screenshots/09_ajustes.png)

## MCP protocol 2026-07-28

The server speaks protocol revision **2026-07-28** and negotiates the version automatically in `initialize` (and in `server/discover` for stateless clients), announcing only the capabilities the client declares. `get_status` reports the active revision in `protocol.latest_version`.

### Tasks (`io.modelcontextprotocol/tasks`)

Long-running tools (editor tools and the `runtime` group) declare `execution.taskSupport: "optional"`. When the client opts in (the `tasks` capability in `initialize`, or per-request `_meta`), the response comes back as a task:

```json
{"resultType": "task", "taskId": "…", "status": "working", "ttlMs": 3600000, "pollIntervalMs": 500}
```

The client polls with `tasks/get`, collects the result with `tasks/result`, delivers input on `input_required` with `tasks/update`, cancels with `tasks/cancel` and receives state changes via `notifications/tasks`.

### Skills (`io.modelcontextprotocol/skills`)

The server exposes **Agent Skills** (directories with a `SKILL.md`):

- **Built-in**: `godot-scene-workflow`, `godot-tiles-workflow`, `godot-debug-workflow`, `godot-runtime-testing`, `godot-extension-authoring`, `godot-project-setup`.
- **Project**: `res://skills/<name>/SKILL.md` (shared with the team) and `res://.godot-mcp/skills/`.

```text
> skills/list          → manifests with uri, frontmatter and files
> resources/read {"uri": "skill://godot-tiles-workflow/SKILL.md"}
```

### Elicitation and `ask_user`

`ask_user` asks the human a question and returns `{action, answer}`, trying three routes in order:

1. **MCP client** — if it declared the `elicitation` capability, `elicitation/create` is sent (form mode).
2. **Godot panel** — if the editor is connected, the panel opens an Accept/Decline/Cancel dialog and the answer travels back through the bridge.
3. **MRTR** — for stateless clients without elicitation an `InputRequiredResult` is returned (`resultType: "input_required"`, `inputRequests`, `requestState`): the client retries the call with `requestState` + `inputResponses` and the call completes.

## Server reference

| Flag | Default | Meaning |
| --- | --- | --- |
| `--project` | cwd | Godot project path (walks up to the nearest `project.godot`) |
| `--transport` | `stdio` | `stdio` \| `http` \| `all` |
| `--http-addr` | `127.0.0.1:8642` | HTTP listen address (with `http`/`all`) |
| `--token` | — | HTTP bearer token (required for non-loopback binds) |
| `--read-only` | off | Disables every mutating tool |
| `--version` | — | Print version and exit |

| Environment variable | Meaning |
| --- | --- |
| `GODOT_BIN` | Godot binary for `get_godot_version` (default: `godot` on `PATH`) |
| `GODOT_MCP_PROJECT` | Same as `--project` |
| `GODOT_MCP_EDITOR_PORT` | Pin the addon WebSocket port (default band: 6650–6669) |
| `GODOT_MCP_RUNTIME_PORT` | Pin the runtime hub port (default band: 6670–6689) |
| `GODOT_MCP_REGISTRY_DIR` | Override the machine registry directory |
| `GODOT_MCP_ALLOW_HEADLESS` | `=1` starts the bridge inside a headless editor (CI) |

## The tool catalog

Tools are organized in **three visibility layers**:

| Layer | How many | When they are visible |
| --- | --- | --- |
| Meta, files and `ask_user` | 13 | Always (file tools work **without the editor**) |
| Editor layer | 57 | When the Godot editor is connected |
| On-demand groups | 189 in 21 groups | Only after activating the group with `discover_tools` |

Wire rules:

- **Names**: the addon registers `tilemap.cell_set` and your client sees `tilemap_cell_set` (dots become underscores).
- **Activation**: enabling a group emits `tools/list_changed`, so capable clients refresh their list live. `{"request": [], "reset": true}` deactivates everything.
- **Backwards-compatible aliases**: the old names below keep answering (hidden from the catalog) so existing prompts do not break.

| Hidden alias | Resolves to |
| --- | --- |
| `editor_get_setting` | `project_get_setting` |
| `editor_set_setting` | `project_set_setting` |
| `editor_list_autoloads` | `project_list_autoloads` |
| `editor_add_autoload` | `project_add_autoload` |
| `editor_remove_autoload` | `project_remove_autoload` |
| `project_read_export_presets` | `engine_presets` |
| `debugger_video_memory` | `debugger_performance` |

The usage pattern never changes: `search_tools` finds a tool (and tells you its group), `discover_tools` unlocks the group when needed, and `get_status` gives you the global state.

### Meta tools (4) — always visible

Four tools that introspect the catalog itself: search, activate groups, refresh and report status.

| Tool | What it does | Parameters |
| --- | --- | --- |
| `search_tools` `[read-only]` | Search the tool catalog by keyword. Returns ranked tool names, their required parameters and their group. Tools in inactive groups show their group; call discover_tools to activate a group before using its tools. | **query**: string<br>limit: integer |
| `discover_tools` `[idempotent]` | Activate on-demand tool groups by name or keyword, or list available groups. Activated groups become visible in tools/list and their tools callable. Call with {"request": ["dialogic"]} to activate, or {"request": [], "reset": true} to deactivate everything. | activate: boolean<br>request: array of string<br>reset: boolean \| array of string |
| `refresh_tools` `[idempotent]` | Re-pull the tool catalog from the Godot editor addon. Use after adding or hot-reloading a GDScript extension in the editor so its tools appear without restarting the MCP server. | — no parameters |
| `get_status` `[read-only]` | Report the connection state of the Godot editor bridge, the number of registered/visible tools, activated groups and the project path. | — no parameters |

### File tools (8) — no editor needed

They read and write the project straight from the server: they work with the editor closed and are the base of any flow (review code, search, write scripts and shaders). All of them are sandboxed to the project directory.

| Tool | What it does | Parameters |
| --- | --- | --- |
| `list_project_files` `[read-only]` | List files and directories under a project path (default res://). Optional shell-style glob pattern, e.g. "*.tscn". | path: string<br>pattern: string<br>recursive: boolean |
| `read_file` `[read-only]` | Read a text file from the project (scripts, scenes, resources, configs). Use line_start/line_count for paging long files. | **path**: string<br>line_count: integer<br>line_start: integer |
| `write_file` `[idempotent]` | Write (create or overwrite) a text file in the project. Parent directories are created as needed. Intended for scripts, shaders and configs. | **path**: string<br>**content**: string |
| `delete_file` `[destructive]` | Delete a file from the project (scripts, scenes, resources). Protected paths (.git, .godot, project.godot) are refused. | **path**: string |
| `search_in_project` `[read-only]` | Regex or literal search across project text files. Skips .git, .godot and binary files. | **query**: string<br>is_regex: boolean<br>max_results: integer<br>pattern: string |
| `read_project_config` `[read-only]` | Read the project.godot config file with its sections (autoloads, display, physics layers, editor plugins...). | — no parameters |
| `detect_addons` `[read-only]` | Report which addon extension suites (Better Terrain, Dialogic, Nexus Quest Weaver, and any user pack under addons/*/mcp_extensions) are installed in the project, and which tool groups they unlock. Missing packs live in the godot-mcp-extensions repository. | — no parameters |
| `get_godot_version` `[read-only]` | Return the version of the Godot binary this server will use (from GODOT_BIN or PATH), or of the connected editor when no binary is configured. | — no parameters |

### `ask_user` (1) — ask the human

The short route for the agent to ask you: your client's elicitation, the panel dialog or MRTR (see [Protocol](#mcp-protocol-2026-07-28)).

| Tool | What it does | Parameters |
| --- | --- | --- |
| `ask_user` `[idempotent]` | Put a question to the human via MCP elicitation (form mode) or the Godot MCP editor panel. Use before destructive actions, to disambiguate a request, or to collect a missing decision. Answers come back as {action, answer}. | **message**: string<br>choices: array of string<br>default: any<br>description: string<br>kind: string (confirm \| text \| choice) = "confirm"<br>target: string (auto \| client \| editor) = "auto"<br>title: string |

### Editor layer (57) — visible when the editor is connected

These tools operate inside the open editor. The ones that touch the scene mark it unsaved (persist with `scene_save`); node-tree mutations also land in the native history (Ctrl+Z). The meta and file tools above do not depend on the editor.


#### Scenes (11)

| Tool | What it does | Parameters |
| --- | --- | --- |
| `scene_get_tree` `[read-only]` | Return the node tree of the currently open scene (name, class, children). | — no parameters |
| `scene_open` | Open a scene in the editor as the active tab. | **path**: string |
| `scene_close` | Close the current scene tab (or the given open scene). Unsaved changes are saved first when save=true (default); save=false discards them. | path: string<br>save: boolean = true |
| `scene_save` `[idempotent]` | Save the currently open scene. | — no parameters |
| `scene_create` | Create a new scene with a root node of the given type. | **path**: string<br>root_type: string = "Node2D"<br>root_name: string = "Root" |
| `scene_run` | Play the current scene (or the given scene) in the editor. | path: string |
| `scene_stop` `[idempotent]` | Stop the running game. | — no parameters |
| `scene_list` `[read-only]` | List all scenes (.tscn) in the project, which is the main scene and which are open. | dir: string = "res://" |
| `scene_instantiate` | Instantiate a PackedScene into the currently open scene. | **scene_path**: string<br>parent: string = "."<br>name: string |
| `scene_set_main_scene` | Set the project main scene (application/run/main_scene). | **path**: string |
| `scene_get_changes` `[read-only]` | Report open scenes, unsaved changes and the playing state. | — no parameters |

#### Nodes (14)

| Tool | What it does | Parameters |
| --- | --- | --- |
| `node_create` | Add a node to the open scene under a parent (default root). | **name**: string<br>**type**: string<br>parent: string = "."<br>properties: object |
| `node_delete` `[destructive]` | Remove a node from the open scene by path. | **path**: string |
| `node_get_property` `[read-only]` | Read a property of a node in the open scene. | **path**: string<br>**property**: string |
| `node_set_property` | Write a property of a node in the open scene. | **path**: string<br>**property**: string<br>**value**: any |
| `node_list_properties` `[read-only]` | List property names (and current values where serializable) of a node. | **path**: string |
| `node_call_method` | Call a method on a node with JSON arguments. | **path**: string<br>**method**: string<br>args: array = [] |
| `node_set_script` | Attach a script to a node. | **path**: string<br>**script_path**: string |
| `node_duplicate` | Duplicate a node (with children, scripts and signals) under the same or another parent. | **path**: string<br>new_name: string<br>parent: string |
| `node_rename` | Rename a node (invalid characters are sanitized, sibling collisions get a numeric suffix). | **path**: string<br>**new_name**: string |
| `node_reparent` | Move a node to a new parent, optionally keeping its global transform. | **path**: string<br>**new_parent**: string<br>keep_global_transform: boolean = true |
| `node_move_child` | Reorder a node among its siblings (sibling index). | **path**: string<br>**index**: integer |
| `node_list_signals` `[read-only]` | List the signals of a node and their current connections. | **path**: string |
| `node_connect_signal` | Connect a node's signal to a method of another node (saved with the scene). | **path**: string<br>**signal**: string<br>**target**: string<br>**method**: string<br>deferred: boolean = false |
| `node_disconnect_signal` | Disconnect a signal connection between two nodes. | **path**: string<br>**signal**: string<br>**target**: string<br>**method**: string |

#### Scripts (5)

| Tool | What it does | Parameters |
| --- | --- | --- |
| `script_read` `[read-only]` | Read a GDScript file with line numbers (paged). | **path**: string<br>line_start: integer = 1<br>line_count: integer = 400 |
| `script_write` | Write a GDScript file (create or overwrite). | **path**: string<br>**content**: string |
| `script_check` `[read-only]` | Validate a GDScript file: parse it and report errors with line numbers. | **path**: string |
| `script_list` `[read-only]` | List GDScript files under a directory. | dir: string = "res://" |
| `script_run_snippet` | Execute a short GDScript expression in the editor context. The expression is evaluated with an `EditorInterface` binding; use it for quick queries, not heavy work. | **code**: string |

#### Editor (10)

| Tool | What it does | Parameters |
| --- | --- | --- |
| `editor_get_info` `[read-only]` | Godot version, project path, playing state, open scene. | — no parameters |
| `editor_refresh_filesystem` `[idempotent]` | Trigger a filesystem rescan (after adding files externally). | — no parameters |
| `editor_screenshot` `[read-only]` | Capture the editor viewport as PNG (base64). view: "2d" or "3d" (default: "2d") — picks the main screen before capturing. | view: string (2d \| 3d) = "2d"<br>output_path: string |
| `editor_get_class_info` `[read-only]` | ClassDB introspection: methods, properties, signals of a class. | **class_name**: string |
| `editor_undo` | Undo the last action tracked by the editor undo history (editor UI actions; direct MCP scene edits bypass it). | — no parameters |
| `editor_redo` | Redo the last undone editor action. | — no parameters |
| `editor_save_all` `[idempotent]` | Save all currently open scenes. | — no parameters |
| `editor_get_selection` `[read-only]` | Get the currently selected nodes in the editor. | — no parameters |
| `editor_set_selection` | Select nodes in the editor (replaces the current selection). | **nodes**: array of string |
| `editor_reload_scene` `[destructive]` | Reload the currently open scene from disk, discarding unsaved changes. | — no parameters |

#### Project (9)

| Tool | What it does | Parameters |
| --- | --- | --- |
| `project_get_setting` `[read-only]` | Read a project setting (ProjectSettings). | **key**: string |
| `project_set_setting` | Write a project setting and save project.godot. String values are parsed with str_to_var, so pass e.g. `Vector2(10, 5)` or `"hello"` for typed values. | **key**: string<br>**value**: any |
| `project_list_autoloads` `[read-only]` | List autoload singletons. | — no parameters |
| `project_add_autoload` | Register an autoload singleton. | **name**: string<br>**path**: string |
| `project_remove_autoload` `[destructive]` | Remove an autoload singleton. | **name**: string |
| `project_get_input_map` `[read-only]` | List the project input map: actions, deadzones and bound events. | — no parameters |
| `project_add_input_action` | Add an input action (or bind an extra event to an existing one) and save project.godot. Event type: key \| mouse \| joypad_button \| joypad_motion. | **action**: string<br>**event**: object |
| `project_remove_input_action` `[destructive]` | Remove an input action from the project input map. | **action**: string |
| `project_find_missing_resources` `[read-only]` | Scan .tscn/.tres/.gd text for res:// references that point to missing files. | dir: string = "res://" |

#### MCP history (3)

| Tool | What it does | Parameters |
| --- | --- | --- |
| `mcp_undo` | Undo the last agent edit recorded in the MCP file journal (restores the affected .tscn/.gd/.tres bytes and reloads the open scenes). Node-tree edits made through the MCP also appear in Godot's own Ctrl+Z history. | steps: integer = 1 |
| `mcp_redo` | Re-apply the most recently undone MCP journal step. | steps: integer = 1 |
| `mcp_history` `[read-only]` | List the MCP edit journal: one entry per file-changing agent call, newest last, with undo/redo cursor state. | limit: integer = 30 |

#### Editor panel (3)

| Tool | What it does | Parameters |
| --- | --- | --- |
| `panel_elicit` | Internal: route an ask_user question to the editor MCP panel and wait for the human's answer (used by ask_user target=editor). | **message**: string<br>kind: string (confirm \| text \| choice) = "confirm"<br>choices: array of string<br>default: any<br>title: string |
| `panel_runtime_control` | Start or stop the game from the editor (same buttons the panel exposes). action: run \| run_scene \| stop. For pause/step of a RUNNING game use runtime_freeze/runtime_step from the runtime group. | **action**: string (run \| run_scene \| stop)<br>path: string |
| `panel_server_info` `[read-only]` | Report the editor-side bridge state: port, uptime, extension suites, journal size and Godot version. | — no parameters |

#### Runtime agent (2)

| Tool | What it does | Parameters |
| --- | --- | --- |
| `runtime_agent_install` `[idempotent]` | Add the GodotMCPRuntime autoload to the project so every game run attaches to the runtime hub. Takes effect on the next game run (F5 or scene.run). | — no parameters |
| `runtime_agent_uninstall` `[destructive]` | Remove the GodotMCPRuntime autoload from the project. | — no parameters |

### On-demand groups (21 groups · 189 tools)

Invisible until you need them: activate a group with `discover_tools` (by name or keyword) and the `tools/list_changed` notification warns capable clients. Deactivate everything with `{"request": [], "reset": true}`. Each group lists its activation keywords.


#### Group `tileset` (35 tools)

TileSet resources: atlas sources, tiles, alternative tiles, layers, collision, navigation, custom data, patterns.

Activate with: `discover_tools {"request": ["tileset"]}` — keywords: `tileset`, `atlas`, `source`, `tile`, `alternative`, `physics`, `collision`, `navigation`, `custom data`, `pattern`.

| Tool | What it does | Parameters |
| --- | --- | --- |
| `tileset_list` `[read-only]` | List TileSet resources (.tres/.res) under a directory: tile size and source, tile, physics layer and terrain set counts. | **path**: string<br>dir: string = "res://" |
| `tileset_read` `[read-only]` | Read a TileSet: shape and layout, every atlas source with its tiles, physics/occlusion/navigation/custom-data layers, terrain sets and pattern count. | **path**: string |
| `tileset_create` | Create a new TileSet resource file, optionally with a first atlas source (and one tile per atlas region when create_tiles=true). Fails when the file exists. | **path**: string<br>tile_size: any<br>tile_shape: any<br>tile_layout: any<br>tile_offset_axis: any<br>texture: string<br>region_size: any<br>margins: any<br>separation: any<br>source_id: integer<br>create_tiles: boolean = false |
| `tileset_update` | Set top-level properties of a TileSet (tile_size, tile_shape, tile_layout, tile_offset_axis, uv_clipping, resource_name). Unknown properties and refused values are listed in `failed`. | **path**: string<br>**properties**: object<br>save: boolean = true |
| `tileset_duplicate` | Copy a TileSet file as saved on disk to a new path. | **path**: string<br>**new_path**: string |
| `tileset_delete` `[destructive]` | Delete a TileSet resource file from the project. | **path**: string |
| `tileset_source_add` | Add an atlas source (a texture cut into tile regions) to a TileSet. | **path**: string<br>**texture**: string<br>save: boolean = true<br>region_size: any<br>margins: any<br>separation: any<br>use_texture_padding: boolean = true<br>source_id: integer<br>create_tiles: boolean = false |
| `tileset_source_read` `[read-only]` | Read one atlas source: texture, margins, separation, region size, grid size and its tiles. | **path**: string<br>**source_id**: integer<br>x: integer<br>y: integer<br>alt_id: integer = 0 |
| `tileset_source_update` | Change an atlas source's texture, region size, margins, separation, texture padding or id. Refused when tiles would no longer fit the texture unless clear_outside=true removes them (Godot drops such tiles when the file is reloaded). | **path**: string<br>**source_id**: integer<br>save: boolean = true<br>x: integer<br>y: integer<br>alt_id: integer = 0<br>texture: string<br>region_size: any<br>margins: any<br>separation: any<br>use_texture_padding: boolean<br>new_id: integer<br>clear_outside: boolean = false |
| `tileset_source_remove` `[destructive]` | Remove a source and all its tiles from a TileSet. | **path**: string<br>**source_id**: integer<br>save: boolean = true<br>x: integer<br>y: integer<br>alt_id: integer = 0 |
| `tileset_tiles_list` `[read-only]` | List the tiles of an atlas source: atlas coords, size in cells and alternative ids. Use it to pick tiles before painting. | **path**: string<br>**source_id**: integer<br>x: integer<br>y: integer<br>alt_id: integer = 0 |
| `tileset_tile_create` | Create a tile in an atlas source at atlas coords (its top-left cell), optionally spanning w x h cells. | **path**: string<br>**source_id**: integer<br>save: boolean = true<br>x: integer<br>y: integer<br>alt_id: integer = 0<br>w: integer = 1<br>h: integer = 1 |
| `tileset_tile_create_region` | Create one tile in every free cell of an atlas rect (w x h cells starting at x, y). | **path**: string<br>**source_id**: integer<br>save: boolean = true<br>x: integer<br>y: integer<br>alt_id: integer = 0<br>w: integer<br>h: integer |
| `tileset_tile_remove` `[destructive]` | Remove a tile and its alternative tiles from an atlas source. | **path**: string<br>**source_id**: integer<br>save: boolean = true<br>x: integer<br>y: integer<br>alt_id: integer = 0 |
| `tileset_tile_move` | Move a tile to other atlas coords, optionally changing its size in cells. | **path**: string<br>**source_id**: integer<br>**new_x**: integer<br>**new_y**: integer<br>save: boolean = true<br>x: integer<br>y: integer<br>alt_id: integer = 0<br>w: integer<br>h: integer |
| `tileset_tile_read` `[read-only]` | Read everything about a tile: rendering flags, animation, collision polygons, navigation, occluders, custom data and its terrain assignment with peering bits. | **path**: string<br>**source_id**: integer<br>x: integer<br>y: integer<br>alt_id: integer = 0 |
| `tileset_tile_update` | Set rendering properties of a tile or alternative: flip_h, flip_v, transpose, modulate, z_index, y_sort_origin, probability, texture_origin, material (resource path). | **path**: string<br>**source_id**: integer<br>**properties**: object<br>save: boolean = true<br>x: integer<br>y: integer<br>alt_id: integer = 0 |
| `tileset_tile_set_animation` | Make a tile animated: frames laid out in the atlas (columns, frames_count, separation), frame durations, speed and mode. frames_count=0 removes the animation. | **path**: string<br>**source_id**: integer<br>**frames_count**: integer<br>save: boolean = true<br>x: integer<br>y: integer<br>alt_id: integer = 0<br>columns: integer = 0<br>frame_durations: array<br>speed: number<br>mode: any<br>separation: any |
| `tileset_tile_add_alternative` | Create an alternative tile (a variant of a tile: flipped, tinted, with other collision...). Returns its id. | **path**: string<br>**source_id**: integer<br>save: boolean = true<br>x: integer<br>y: integer<br>alt_id: integer<br>flip_h: boolean = false<br>flip_v: boolean = false<br>transpose: boolean = false<br>properties: object |
| `tileset_tile_remove_alternative` `[destructive]` | Remove an alternative tile by id (the base tile, id 0, cannot be removed). | **path**: string<br>**source_id**: integer<br>**alt_id**: integer = 0<br>save: boolean = true<br>x: integer<br>y: integer |
| `tileset_tile_set_alternative_id` | Change the id of an alternative tile. | **path**: string<br>**source_id**: integer<br>**alt_id**: integer = 0<br>**new_id**: integer<br>save: boolean = true<br>x: integer<br>y: integer |
| `tileset_layer_add` | Add a layer to a TileSet. kind: physics (collision_layer, collision_mask, priority, physics_material), occlusion (light_mask, sdf_collision), navigation (layers bitmask) or custom_data (name, type). | **path**: string<br>**kind**: string<br>save: boolean = true<br>position: integer<br>collision_layer: integer<br>collision_mask: integer<br>priority: number<br>physics_material: string<br>light_mask: integer<br>sdf_collision: boolean<br>layers: integer<br>name: string<br>type: any |
| `tileset_layer_update` | Update a TileSet layer with the same parameters as layer_add for its kind. Returns the properties applied. | **path**: string<br>**kind**: string<br>**layer**: integer<br>save: boolean = true<br>collision_layer: integer<br>collision_mask: integer<br>priority: number<br>physics_material: string<br>light_mask: integer<br>sdf_collision: boolean<br>layers: integer<br>name: string<br>type: any |
| `tileset_layer_remove` `[destructive]` | Remove a TileSet layer by kind and index (the tile data of that layer is lost). | **path**: string<br>**kind**: string<br>**layer**: integer<br>save: boolean = true |
| `tileset_layer_move` | Reorder a TileSet layer (of one kind) to another index. | **path**: string<br>**kind**: string<br>**layer**: integer<br>**to**: integer<br>save: boolean = true |
| `tileset_tile_set_collision` | Replace every collision polygon of a tile on a physics layer. polygons: one entry per polygon, each a list of [x, y] points in pixels relative to the tile, or {points, one_way, one_way_margin}. An empty list removes the collision. | **path**: string<br>**source_id**: integer<br>**layer**: integer<br>**polygons**: array<br>save: boolean = true<br>x: integer<br>y: integer<br>alt_id: integer = 0 |
| `tileset_tile_add_collision` | Append one collision polygon to a tile on a physics layer. | **path**: string<br>**source_id**: integer<br>**layer**: integer<br>**points**: array<br>save: boolean = true<br>x: integer<br>y: integer<br>alt_id: integer = 0<br>one_way: boolean = false<br>one_way_margin: number = 1.0 |
| `tileset_tile_remove_collision` | Remove one collision polygon (polygon_index) or all of them from a tile on a physics layer. | **path**: string<br>**source_id**: integer<br>**layer**: integer<br>save: boolean = true<br>x: integer<br>y: integer<br>alt_id: integer = 0<br>polygon_index: integer |
| `tileset_tile_set_navigation` | Set the navigation polygon of a tile on a navigation layer from outlines (each a list of [x, y] points in pixels relative to the tile). An empty list removes it. | **path**: string<br>**source_id**: integer<br>**layer**: integer<br>**outlines**: array<br>save: boolean = true<br>x: integer<br>y: integer<br>alt_id: integer = 0 |
| `tileset_tile_set_occluder` | Set the light occluder polygon of a tile on an occlusion layer from [x, y] points in pixels relative to the tile. An empty list removes it. | **path**: string<br>**source_id**: integer<br>**layer**: integer<br>**points**: array<br>save: boolean = true<br>x: integer<br>y: integer<br>alt_id: integer = 0<br>cull_mode: integer = 0 |
| `tileset_tile_set_custom_data` | Set a custom data value of a tile. `layer` is the custom data layer name or index; the value must match the layer's type. | **path**: string<br>**source_id**: integer<br>**layer**: any<br>**value**: any<br>save: boolean = true<br>x: integer<br>y: integer<br>alt_id: integer = 0 |
| `tileset_tile_clear_custom_data` | Reset a custom data value of a tile to the default of its layer type (`layer` is the layer name or index). Godot keeps the slot itself, so this is the closest to a removal the engine offers. | **path**: string<br>**source_id**: integer<br>**layer**: any<br>save: boolean = true<br>x: integer<br>y: integer<br>alt_id: integer = 0 |
| `tileset_patterns_list` `[read-only]` | List the patterns saved in a TileSet (groups of tiles the tile palette places at once). | **path**: string |
| `tileset_pattern_add` | Save a pattern in a TileSet: cells as [{x, y, source_id, atlas_x, atlas_y, alternative}]. | **path**: string<br>**cells**: array<br>save: boolean = true<br>index: integer |
| `tileset_pattern_remove` `[destructive]` | Remove a pattern from a TileSet by index. | **path**: string<br>**index**: integer<br>save: boolean = true |

#### Group `tilemap` (21 tools)

TileMapLayer nodes: layers of the open scene and their cells (normal tile drawing: paint, read, replace, erase).

Activate with: `discover_tools {"request": ["tilemap"]}` — keywords: `tilemap`, `tilemaplayer`, `layer`, `cells`, `paint`, `draw`, `erase`, `fill`, `pattern`.

| Tool | What it does | Parameters |
| --- | --- | --- |
| `tilemap_list` `[read-only]` | List every TileMapLayer node of the project's saved scenes (or of one scene) with its TileSet and cell count. | scene: string |
| `tilemap_read` `[read-only]` | Read the cells of a TileMapLayer straight from a saved scene file: x, y, source_id, atlas_x, atlas_y, alternative per cell. | **scene**: string<br>**node**: string<br>rect: object<br>limit: integer = 5000 |
| `tilemap_stats` `[read-only]` | Per scene: how many cells its TileMapLayer nodes use. | scene: string |
| `tilemap_layers_list` `[read-only]` | List the TileMapLayer nodes of the open scene. Works on the scene open in the editor and marks it unsaved. | — no parameters |
| `tilemap_layer_read` `[read-only]` | Read one TileMapLayer: its TileSet, visibility and rendering flags, cell count, used rect and cells per source. Works on the scene open in the editor and marks it unsaved. | **node**: string |
| `tilemap_layer_create` | Add a TileMapLayer to the open scene. Works on the scene open in the editor and marks it unsaved. | **name**: string<br>parent: string = "."<br>tile_set: string<br>properties: object |
| `tilemap_layer_update` | Change a TileMapLayer: assign its TileSet and/or set properties (position, modulate, z_index, enabled, y_sort_enabled, rendering_quadrant_size...). Works on the scene open in the editor and marks it unsaved. | **node**: string<br>tile_set: string<br>properties: object |
| `tilemap_layer_duplicate` | Duplicate a TileMapLayer with its cells and child nodes. Works on the scene open in the editor and marks it unsaved. | **node**: string<br>new_name: string<br>parent: string<br>position: array of number |
| `tilemap_layer_delete` `[destructive]` | Delete a TileMapLayer from the open scene (its cells are lost). Works on the scene open in the editor and marks it unsaved. | **node**: string |
| `tilemap_cell_get` `[read-only]` | Read one cell: which tile it holds (source, atlas coords, alternative) or empty: true. Works on the scene open in the editor and marks it unsaved. | **node**: string<br>x: integer<br>y: integer<br>coords: array of integer |
| `tilemap_cells_read` `[read-only]` | List the used cells of a TileMapLayer (optionally inside a rect or from one source); x, y, source_id, atlas_x, atlas_y, alternative per cell. Works on the scene open in the editor and marks it unsaved. | **node**: string<br>rect: object<br>source_id: integer<br>limit: integer = 5000 |
| `tilemap_cell_set` | Paint one cell with one tile. Works on the scene open in the editor and marks it unsaved. | **node**: string<br>**source_id**: integer<br>**atlas_x**: integer<br>**atlas_y**: integer<br>x: integer<br>y: integer<br>coords: array of integer<br>alternative: integer = 0 |
| `tilemap_cells_set` | Paint many cells at once: cells = [{x, y, source_id, atlas_x, atlas_y, alternative}]. Nothing is painted when one entry is invalid. Works on the scene open in the editor and marks it unsaved. | **node**: string<br>**cells**: array of object |
| `tilemap_paint_rect` | Fill a rectangle of cells with one tile: rect = {x, y, w, h} or x, y, w, h. Works on the scene open in the editor and marks it unsaved. | **node**: string<br>**source_id**: integer<br>**atlas_x**: integer<br>**atlas_y**: integer<br>rect: object<br>x: integer<br>y: integer<br>w: integer<br>h: integer<br>alternative: integer = 0 |
| `tilemap_paint_line` | Draw a straight line of cells between two cells with one tile: from = [x, y], to = [x, y]. Works on the scene open in the editor and marks it unsaved. | **node**: string<br>**from**: array of integer<br>**to**: array of integer<br>**source_id**: integer<br>**atlas_x**: integer<br>**atlas_y**: integer<br>alternative: integer = 0 |
| `tilemap_paint_pattern` | Place a group of tiles at once: pattern = [{x, y, source_id, atlas_x, atlas_y, alternative}] with x, y relative to each other, placed with its top-left cell at x, y. Works on the scene open in the editor and marks it unsaved. | **node**: string<br>**x**: integer<br>**y**: integer<br>**pattern**: array of object |
| `tilemap_pattern_place` | Stamp a pattern saved in the layer's TileSet (see tileset.pattern_add): pattern index (or -1 = last) placed with its top-left cell at x, y. Works on the scene open in the editor and marks it unsaved. | **node**: string<br>**x**: integer<br>**y**: integer<br>pattern: integer |
| `tilemap_erase_cells` | Empty a list of cells: cells = [[x, y], ...]. Works on the scene open in the editor and marks it unsaved. | **node**: string<br>**cells**: array |
| `tilemap_erase_rect` | Empty every cell of a rectangle: rect = {x, y, w, h}. Works on the scene open in the editor and marks it unsaved. | **node**: string<br>**rect**: object |
| `tilemap_replace_tile` | Replace every cell holding one tile with another (used to swap a tile for its variant); omit from.alternative or from.atlas_x/atlas_y to match any. Works on the scene open in the editor and marks it unsaved. | **node**: string<br>**from**: object<br>**to**: object |
| `tilemap_clear` `[destructive]` | Empty every cell of a TileMapLayer. Works on the scene open in the editor and marks it unsaved. | **node**: string |

#### Group `autotile` (18 tools)

Autotiling with terrain sets: terrain sets and terrains, the tiles assigned to them, their peering bits and terrain painting on layers.

Activate with: `discover_tools {"request": ["autotile"]}` — keywords: `autotile`, `terrain`, `terrain set`, `peering`, `connect`, `path`.

| Tool | What it does | Parameters |
| --- | --- | --- |
| `autotile_read` `[read-only]` | Read the terrain sets of a TileSet (path) or of a layer's TileSet (node): mode, valid peering directions, terrains with name and color, and every tile assigned to a terrain with its peering bits. | path: string<br>node: string |
| `autotile_tiles_list` `[read-only]` | List the tiles assigned to a terrain (optionally of one terrain set or one terrain) with their peering bits. | **path**: string<br>terrain_set: integer<br>terrain: integer |
| `autotile_tile_get` `[read-only]` | Read the terrain assignment of one tile: its terrain set, terrain and peering bits. | **path**: string<br>**source_id**: integer<br>**x**: integer<br>**y**: integer<br>alt_id: integer = 0 |
| `autotile_set_add` | Add a terrain set to a TileSet; returns its index. terrains: ["Grass", "Dirt"] creates the terrains in the same call. | **path**: string<br>mode: string<br>terrains: array of string<br>save: boolean = true |
| `autotile_set_update` | Change a terrain set: its matching mode and/or its position. | **path**: string<br>**terrain_set**: integer<br>mode: string<br>move_to: integer |
| `autotile_set_remove` `[destructive]` | Remove a terrain set; the tiles assigned to it lose their assignment. | **path**: string<br>**terrain_set**: integer |
| `autotile_terrain_add` | Add a terrain (name, color) to a terrain set; returns its index. | **path**: string<br>**terrain_set**: integer<br>**name**: string<br>color: string<br>move_to: integer |
| `autotile_terrain_update` | Rename a terrain, change its color or move it to another index. | **path**: string<br>**terrain_set**: integer<br>**terrain**: integer<br>name: string<br>color: string<br>move_to: integer |
| `autotile_terrain_remove` `[destructive]` | Remove a terrain from a terrain set; the peering bits that pointed to it are cleared. | **path**: string<br>**terrain_set**: integer<br>**terrain**: integer |
| `autotile_tile_assign` | Assign a tile to a terrain (and optionally set its peering bits). Changing the terrain set of a tile resets its peering bits. | **path**: string<br>**source_id**: integer<br>**x**: integer<br>**y**: integer<br>**terrain_set**: integer<br>**terrain**: integer<br>alt_id: integer = 0<br>peering: object<br>save: boolean = true |
| `autotile_tile_peering_set` | Set or clear some peering bits of a tile that is already assigned to a terrain. | **path**: string<br>**source_id**: integer<br>**x**: integer<br>**y**: integer<br>**peering**: object<br>alt_id: integer = 0 |
| `autotile_tile_unassign` | Remove a tile from its terrain (clears terrain set, terrain and peering bits). | **path**: string<br>**source_id**: integer<br>**x**: integer<br>**y**: integer<br>alt_id: integer = 0 |
| `autotile_assign_blob` | Assign a 2x2 or 3x3 block of tiles to one terrain with the standard peering of a blob autotile (corners, edges, centre), so set_cells_terrain_connect can pick the right tile. rect = {x, y, w, h} is the block in atlas cells. | **path**: string<br>**source_id**: integer<br>**rect**: object<br>**terrain_set**: integer<br>**terrain**: integer<br>alt_id: integer = 0<br>save: boolean = true |
| `autotile_paint_connect` | Paint cells with a terrain: Godot picks the assigned tile whose peering bits fit the painted cells and their surroundings. cells = [[x, y], ...]. Works on the scene open in the editor and marks it unsaved. | **node**: string<br>**terrain_set**: integer<br>**terrain**: integer<br>**cells**: array<br>ignore_empty_terrains: boolean = true |
| `autotile_paint_path` | Paint a path of neighbouring cells with a terrain (each cell connects to the previous and the next one). path = [[x, y], ...]. Works on the scene open in the editor and marks it unsaved. | **node**: string<br>**terrain_set**: integer<br>**terrain**: integer<br>**path**: array<br>ignore_empty_terrains: boolean = true |
| `autotile_paint_rect` | Paint every cell of a rectangle with a terrain, as one connected area. rect = {x, y, w, h}. Works on the scene open in the editor and marks it unsaved. | **node**: string<br>**terrain_set**: integer<br>**terrain**: integer<br>**rect**: object |
| `autotile_cell_get` `[read-only]` | Read one cell of a layer: the tile it holds and the terrain that tile stands for. Works on the scene open in the editor and marks it unsaved. | **node**: string<br>x: integer<br>y: integer<br>coords: array of integer |
| `autotile_cells_read` `[read-only]` | List the used cells of a layer with the terrain each one shows (optionally inside a rect). Works on the scene open in the editor and marks it unsaved. | **node**: string<br>rect: object<br>limit: integer = 5000 |

#### Group `animation` (9 tools)

Animation tools for AnimationPlayer nodes (tracks, keyframes, libraries).

Activate with: `discover_tools {"request": ["animation"]}` — keywords: `animation`, `anim`, `keyframe`, `track`, `tween`.

| Tool | What it does | Parameters |
| --- | --- | --- |
| `animation_list` `[read-only]` | List animations of an AnimationPlayer in the open scene (libraries, autoplay, current). | **player_path**: string |
| `animation_read` `[read-only]` | Read one animation: length, loop mode, step and every track with its keys. | **player_path**: string<br>**animation**: string |
| `animation_create` | Create an empty animation in a library (default library when omitted). | **player_path**: string<br>**animation**: string<br>library: string = ""<br>length: number = 1.0<br>loop: boolean = false |
| `animation_add_track` | Add a track to an animation. track_type: value, position_3d, rotation_3d, scale_3d, blend_shape, method, bezier, audio, animation. Track path is <node>:<property> for value tracks. | **player_path**: string<br>**animation**: string<br>**track_type**: string<br>**node_path**: string<br>property: string |
| `animation_set_keyframe` | Insert a keyframe: value tracks take `value` (decoded from x/y or r/g/b dicts); method tracks take `method` (+ optional `args`). | **player_path**: string<br>**animation**: string<br>**track_index**: integer<br>**time**: number<br>value: any<br>method: string<br>args: array |
| `animation_remove_keyframe` `[destructive]` | Remove one keyframe of a track: by key index, or every key at a given time (the closest key within 0.001s). | **player_path**: string<br>**animation**: string<br>**track_index**: integer<br>key_index: integer<br>time: number |
| `animation_remove_track` `[destructive]` | Remove a track (and its keys) from an animation. | **player_path**: string<br>**animation**: string<br>**track_index**: integer |
| `animation_set_param` | Update animation settings: length (seconds), loop_mode (0=none, 1=linear, 2=pingpong), step (snap interval). | **player_path**: string<br>**animation**: string<br>length: number<br>loop_mode: integer<br>step: number |
| `animation_remove` `[destructive]` | Remove an animation from its library. | **player_path**: string<br>**animation**: string |

#### Group `audio` (7 tools)

Audio bus tools: buses, volume, effects and layout persistence.

Activate with: `discover_tools {"request": ["audio"]}` — keywords: `audio`, `bus`, `sound`, `volume`, `effect`, `mixer`.

| Tool | What it does | Parameters |
| --- | --- | --- |
| `audio_get_buses` `[read-only]` | List audio buses with volume, solo/mute/bypass flags, sends and effects. | — no parameters |
| `audio_add_bus` | Add an audio bus (optionally at a given index) and name it. | name: string<br>at: integer<br>send: string |
| `audio_set_bus` | Update a bus: name, volume_db, solo, mute, bypass_fx or send target. | bus: string<br>name: string<br>volume_db: number<br>solo: boolean<br>mute: boolean<br>bypass_fx: boolean<br>send: string |
| `audio_add_effect` | Add an audio effect to a bus by class name (e.g. AudioEffectReverb, AudioEffectDelay, AudioEffectCompressor). | **bus**: string<br>**effect**: string |
| `audio_remove_effect` `[destructive]` | Remove an effect from a bus by index. | **bus**: string<br>**effect_index**: integer |
| `audio_remove_bus` `[destructive]` | Remove an audio bus by name or index. Other buses sending to it are redirected to Master; the Master bus cannot be removed. Remember audio.save_layout to persist. | **bus**: string |
| `audio_save_layout` | Persist the current bus layout to default_bus_layout.tres (referenced from project settings). | path: string = "res://default_bus_layout.tres" |

#### Group `resources` (6 tools)

Resource tools: .tres/.res files, materials, themes and templates.

Activate with: `discover_tools {"request": ["resources"]}` — keywords: `resource`, `material`, `theme`, `tres`, `curve`, `gradient`.

| Tool | What it does | Parameters |
| --- | --- | --- |
| `resources_list` `[read-only]` | List resource files (.tres/.res) under a directory with their resource class. | dir: string = "res://"<br>limit: integer = 100 |
| `resources_read` `[read-only]` | Read a resource: class, script and every storage-serializable property. | **path**: string |
| `resources_write` | Set properties on a resource and save it. String values are parsed with str_to_var, so pass e.g. `Vector3(1, 2, 3)` or `Color(1, 0, 0)`. | **path**: string<br>**properties**: object |
| `resources_create` | Create a new resource file from a class name. Usable classes: BaseMaterial3D, StandardMaterial3D, ORMMaterial3D, ShaderMaterial, Theme, Curve, Gradient, Curve2D, Curve3D, Font, LabelSettings, Environment, Sky, BoxShape3D, SphereShape3D, RectangleShape2D, CircleShape2D, PhysicsMaterial. | **path**: string<br>**class_name**: string |
| `resources_set_material_param` | Set a shader/base material parameter on a material resource and save it. | **path**: string<br>**param**: string<br>**value**: any |
| `resources_read_theme` `[read-only]` | Read a Theme resource: types with their colors, fonts, font sizes and styles. | **path**: string |

#### Group `domain` (10 tools)

Domain data: curves, gradients, paths, skeletons, multimesh, probes and noise textures.

Activate with: `discover_tools {"request": ["domain"]}` — keywords: `domain`, `curve`, `gradient`, `path`, `skeleton`, `multimesh`, `probe`, `noise`, `fastnoiselite`.

| Tool | What it does | Parameters |
| --- | --- | --- |
| `domain_curve_read` `[read-only]` | Read a Curve/Curve2D/Curve3D resource: points and ranges. | **path**: string |
| `domain_curve_create` | Create a Curve resource (.tres) from control points ({"x": time, "y": value} dicts). | **path**: string<br>**points**: array of object<br>min_value: number = 0.0<br>max_value: number = 1.0 |
| `domain_gradient_read` `[read-only]` | Read a Gradient resource: offsets and colors. | **path**: string |
| `domain_gradient_create` | Create a Gradient resource (.tres) from stops: [{"offset": 0.0, "color": {"r":..,"g":..,"b":..}}]. | **path**: string<br>**stops**: array of object |
| `domain_path_list` `[read-only]` | List every Path2D/Path3D node across project scenes (or one scene). | scene: string |
| `domain_path_read` `[read-only]` | Read the curve of a Path2D/Path3D node in a scene: every control point. | **scene**: string<br>**node**: string |
| `domain_skeleton_read` `[read-only]` | Read a Skeleton3D node in a scene: bones with names, parents and rest transforms. | **scene**: string<br>**node**: string |
| `domain_multimesh_read` `[read-only]` | Read a MultiMeshInstance3D node: instance count, transform format and mesh summary. | **scene**: string<br>**node**: string |
| `domain_probe_read` `[read-only]` | Read a ReflectionProbe/LightmapProbe's storage properties from a scene. | **scene**: string<br>**node**: string |
| `domain_noise_create` | Create a FastNoiseLite resource (.tres); noise_type is opensimplex2 \| opensimplex2s \| cellular \| perlin \| valuecubic \| value. | **path**: string<br>seed: integer = 0<br>noise_type: string = "opensimplex2"<br>frequency: number = 0.01 |

#### Group `environment` (5 tools)

Environment tools: read, create and tune Environment resources and scene worlds.

Activate with: `discover_tools {"request": ["environment"]}` — keywords: `environment`, `world`, `sky`, `fog`, `glow`, `ambient`, `ssao`, `ssr`, `gl_compatibility`.

| Tool | What it does | Parameters |
| --- | --- | --- |
| `environment_list` `[read-only]` | List Environment resources (.tres) and scenes with a World3D environment. | dir: string = "res://"<br>limit: integer = 100 |
| `environment_read` `[read-only]` | Read an Environment resource: every storage property. | **path**: string |
| `environment_create` | Create an Environment resource (.tres) from a preset: basic \| day \| night \| studio. | **path**: string<br>preset: string = "basic" |
| `environment_set_param` | Set one storage property on an Environment resource and save (e.g. fog_enabled, glow_enabled). | **path**: string<br>**property**: string<br>**value**: any |
| `environment_read_scene_world` `[read-only]` | Read the environment of a scene's World3D (environment + camera attributes). | **scene**: string |

#### Group `shader` (7 tools)

Shader tools: .gdshader CRUD, templates, validation and uniform extraction.

Activate with: `discover_tools {"request": ["shader"]}` — keywords: `shader`, `gdshader`, `shaderinc`, `fragment`, `vertex`, `light`, `uniform`, `spatial`, `canvas_item`.

| Tool | What it does | Parameters |
| --- | --- | --- |
| `shader_list` `[read-only]` | List shader files (.gdshader, .gdshaderinc) with their shader_type. | dir: string = "res://" |
| `shader_read` `[read-only]` | Read a shader file (or one of its include files). | **path**: string |
| `shader_write` | Write a shader file's code (overwrites; validate first with shader.validate). | **path**: string<br>**code**: string |
| `shader_create` | Create a shader file from a template: canvas_item \| spatial \| particles \| sky \| fog, or custom code. | **path**: string<br>template: string = "canvas_item"<br>code: string |
| `shader_include_create` | Create a .gdshaderinc include file. | **path**: string<br>code: string = "// shared helpers\n" |
| `shader_validate` `[read-only]` | Validate shader code: shader_type, function structure, balanced braces and uniform declarations. Does not compile the GPU code. | path: string<br>code: string |
| `shader_params` `[read-only]` | Extract uniforms from a shader: name, type, hint, default value; plus render modes. | **path**: string |

#### Group `shader_graph` (8 tools)

VisualShader graph tools: nodes, connections and input defaults.

Activate with: `discover_tools {"request": ["shader_graph"]}` — keywords: `visualshader`, `shader`, `graph`, `node`, `connect`, `vshader`, `visual`.

| Tool | What it does | Parameters |
| --- | --- | --- |
| `vshader_list` `[read-only]` | List VisualShader resources (.tres) with their mode. | dir: string = "res://" |
| `vshader_read` `[read-only]` | Read a VisualShader graph: mode, node ids with positions and every connection. Node classes appear in the raw .tres (resources.read). | **path**: string |
| `vshader_node_types` `[read-only]` | Catalog of VisualShaderNode classes usable with vshader.node_add. | filter: string |
| `vshader_node_add` | Add a VisualShaderNode class (e.g. VisualShaderNodeTexture2D) at a graph position and save. | **path**: string<br>**class_name**: string<br>x: number = 0.0<br>y: number = 0.0<br>id: integer |
| `vshader_node_remove` | Remove a node (and its connections) from a VisualShader and save. | **path**: string<br>**id**: integer |
| `vshader_connect` | Connect two nodes' ports (from_node/from_port -> to_node/to_port) and save. | **path**: string<br>**from_node**: integer<br>**from_port**: integer<br>**to_node**: integer<br>**to_port**: integer |
| `vshader_disconnect` | Disconnect two nodes' ports and save. | **path**: string<br>**from_node**: integer<br>**from_port**: integer<br>**to_node**: integer<br>**to_port**: integer |
| `vshader_set_node_param` | Set a property on a graph node (e.g. `constant` on color/vec constants, `function` on func nodes) and save. | **path**: string<br>**id**: integer<br>**property**: string<br>**value**: any |

#### Group `navigation` (4 tools)

Navigation tools: regions, navigation meshes and polygons.

Activate with: `discover_tools {"request": ["navigation"]}` — keywords: `navigation`, `navmesh`, `nav`, `region`, `polygon`, `agent`, `pathfinding`.

| Tool | What it does | Parameters |
| --- | --- | --- |
| `navigation_list_regions` `[read-only]` | List NavigationRegion2D/3D nodes across scenes (or one scene). | scene: string |
| `navigation_read_region` `[read-only]` | Read a navigation region: navmesh vertices and polygon count. | **scene**: string<br>**node**: string |
| `navigation_read_mesh` `[read-only]` | Read a NavigationMesh/NavigationPolygon resource: vertices and polygons. | **path**: string |
| `navigation_create_mesh` | Create a NavigationMesh (3D) or NavigationPolygon (2D) resource (.tres) from vertices and polygon index lists. | **path**: string<br>dimension: string (2d \| 3d) = "3d"<br>vertices: array of object<br>polygons: array of array |

#### Group `translation` (9 tools)

Translation tools: CSV tables, PO files and locale registration.

Activate with: `discover_tools {"request": ["translation"]}` — keywords: `translation`, `locale`, `csv`, `po`, `i18n`, `gettext`, `localization`, `language`.

| Tool | What it does | Parameters |
| --- | --- | --- |
| `translation_list` `[read-only]` | List translation files (.csv, .po) plus the project's registered translations (project.godot). | dir: string = "res://" |
| `translation_read` `[read-only]` | Read a CSV translation table: keys with every locale column. | **path**: string |
| `translation_create` | Create a CSV translation table with headers [key, locale1, locale2, ...]. | **path**: string<br>**locales**: array of string |
| `translation_add_key` | Add a row (key + translations per locale) to a CSV table. | **path**: string<br>**key**: string<br>values: object |
| `translation_remove_key` `[destructive]` | Remove a row (key and its translations) from a CSV table. | **path**: string<br>**key**: string |
| `translation_write` | Write a full CSV table (replaces rows): rows is [{"key":..,"values":{locale: text}}]. | **path**: string<br>**rows**: array of object |
| `translation_create_po` | Create a .po (gettext) file from a CSV table: msgid = key, msgstr per locale. | **path**: string<br>**csv**: string<br>**locale**: string |
| `translation_register` | Register a translation file in project.godot (internationalization/locale/translations). | **path**: string |
| `translation_unregister` | Remove a translation file from project.godot's registered list. | **path**: string |

#### Group `physics` (9 tools)

Physics tools: joints, physics materials, collision layers and 2D shapes.

Activate with: `discover_tools {"request": ["physics"]}` — keywords: `physics`, `joint`, `pin`, `hinge`, `spring`, `groove`, `damped`, `physics_material`, `friction`, `bounce`, `collision`, `layer`, `polygon`.

| Tool | What it does | Parameters |
| --- | --- | --- |
| `physics_joint_create` | Add a physics joint node to the open scene (PinJoint2D, HingeJoint3D, ...). Position via {x,y(,z)}. | **class_name**: string<br>name: string<br>parent: string = "."<br>position: object |
| `physics_joint_list` `[read-only]` | List joint nodes across project scenes (or one scene) with their parameters. | scene: string |
| `physics_joint_set_param` | Set a parameter on a joint node in the open scene (e.g. softness, bias, angular_limit). | **scene_node**: string<br>**property**: string<br>value: any |
| `physics_joint_delete` `[destructive]` | Delete a joint node from the open scene. | **scene_node**: string |
| `physics_material_list` `[read-only]` | List PhysicsMaterial resources (.tres) with friction and bounce. | dir: string = "res://" |
| `physics_material_read` `[read-only]` | Read a PhysicsMaterial resource: friction, bounce, rough, absorbent. | **path**: string |
| `physics_material_create` | Create a PhysicsMaterial resource (.tres) with friction and bounce. | **path**: string<br>friction: number = 1.0<br>bounce: number = 0.0<br>rough: boolean = true<br>absorbent: boolean = false |
| `physics_collision_layers_read` `[read-only]` | Read named collision layers and 2D/3D physics settings from project.godot. | — no parameters |
| `physics_collision_polygon_set_points` | Set the polygon points of a CollisionPolygon2D node in the open scene from [[x,y], ...]. | **scene_node**: string<br>**points**: array of array |

#### Group `uid` (4 tools)

Resource UID tools: lookup, missing UID detection and refresh.

Activate with: `discover_tools {"request": ["uid"]}` — keywords: `uid`, `unique`, `id`, `resource`, `uid_file`, `sidecar`, `missing`.

| Tool | What it does | Parameters |
| --- | --- | --- |
| `uid_get` `[read-only]` | Get the uid:// string of a res:// file (.uid sidecar or .tscn/.tres header; empty when it has none). Never registers. | **path**: string |
| `uid_lookup` `[read-only]` | Resolve a numeric UID to its res:// path (empty when unknown). | **uid**: integer |
| `uid_list_missing` `[read-only]` | List res:// assets that have no UID yet (no sidecar, no header uid). | limit: integer = 100 |
| `uid_update` | Register assets without UID in ResourceUID (sidecars are written by the editor on save/scan). Idempotent. | — no parameters |

#### Group `utility` (7 tools)

.

Activate with: `discover_tools {"request": ["utility"]}` — keywords: `utility`, `texture`, `atlas`, `stylebox`, `signals`, `gdextension`, `csproj`, `csharp`.

| Tool | What it does | Parameters |
| --- | --- | --- |
| `utility_texture_list` `[read-only]` | List texture files (png, jpg, webp, svg, tga, bmp) with size. | dir: string = "res://" |
| `utility_texture_info` `[read-only]` | Read a texture or image: size, format, mipmaps and alpha. | **path**: string |
| `utility_atlas_create` | Create an AtlasTexture resource (.tres) over a texture file with a region {x,y,w,h}. | **path**: string<br>**atlas**: string<br>**region**: object |
| `utility_stylebox_read` `[read-only]` | Read a StyleBox resource (.tres): type and storage properties. | **path**: string |
| `utility_signal_catalog` `[read-only]` | List every signal of a class (built-in or scripted) with its argument names and types. | **class_name**: string<br>script: string |
| `utility_gdextension_read` `[read-only]` | Read a .gdextension file: configuration, entry libraries and compatibilities. | **path**: string |
| `utility_csproj_list` `[read-only]` | List .csproj files and the project's C# state. | — no parameters |

#### Group `diff` (4 tools)

Diff tools: compare scenes, resources and text files.

Activate with: `discover_tools {"request": ["diff"]}` — keywords: `diff`, `compare`, `changes`, `delta`, `version`, `scene`, `resource`, `text`.

| Tool | What it does | Parameters |
| --- | --- | --- |
| `diff_scenes` `[read-only]` | Diff two .tscn scene files: added/removed nodes and changed properties. | **from**: string<br>**to**: string |
| `diff_resources` `[read-only]` | Diff two .tres resource files: added/removed/changed storage properties. | **from**: string<br>**to**: string |
| `diff_scene_live` `[read-only]` | Diff the open editor scene against its last saved file: unsaved node and property changes. | — no parameters |
| `diff_text` `[read-only]` | Diff two text files line by line (unified-style summary of changes). | **from**: string<br>**to**: string |

#### Group `import` (3 tools)

Import tools: .import sidecar files and importer options.

Activate with: `discover_tools {"request": ["import"]}` — keywords: `import`, `importer`, `options`, `texture`, `sidecar`, `reimport`, `flags`.

| Tool | What it does | Parameters |
| --- | --- | --- |
| `import_list` `[read-only]` | List .import files (or one asset's) with their importer type. | asset: string |
| `import_read` `[read-only]` | Read an .import file: importer, source file, and all option values. | **path**: string |
| `import_write` | Set importer options in an .import file (e.g. compress/mode, mipmaps/generate). The editor applies them on next reimport. | **path**: string<br>**options**: object |

#### Group `logs` (4 tools)

Game log tools: user://logs read, tail and clear.

Activate with: `discover_tools {"request": ["logs"]}` — keywords: `logs`, `log`, `output`, `console`, `print`, `errors`, `tail`, `user`, `debug`.

| Tool | What it does | Parameters |
| --- | --- | --- |
| `logs_list` `[read-only]` | List log files under user://logs/ (one godot.log per game run, plus backups). | — no parameters |
| `logs_read` `[read-only]` | Read a log file (default user://logs/godot.log, the latest run): full text or the last N lines. | path: string<br>tail: integer<br>filter: string |
| `logs_clear` `[destructive]` | Delete every file under user://logs/. Destructive. | — no parameters |
| `logs_user_dir` `[read-only]` | Locate the project's user:// data directory (where logs live). | — no parameters |

#### Group `debugger` (2 tools)

Debugger diagnostics: editor performance, memory and video memory.

Activate with: `discover_tools {"request": ["debugger"]}` — keywords: `debug`, `debugger`, `performance`, `fps`, `memory`, `video`, `monitor`, `profiler`.

| Tool | What it does | Parameters |
| --- | --- | --- |
| `debugger_performance` `[read-only]` | Live performance of the editor process: FPS, physics, draw calls, objects, video and texture memory. | — no parameters |
| `debugger_memory` `[read-only]` | Memory of the editor process: physical, free and available RAM from the OS. | — no parameters |

#### Group `engine` (3 tools)

Engine tools: version info, detection and project export.

Activate with: `discover_tools {"request": ["engine"]}` — keywords: `engine`, `godot`, `version`, `export`, `templates`, `build`, `binary`.

| Tool | What it does | Parameters |
| --- | --- | --- |
| `engine_info` `[read-only]` | Engine version, features, executable path and project paths. | — no parameters |
| `engine_export` | Export the project with an export preset (runs in the editor process; needs export templates installed). | **preset**: string<br>output_path: string<br>debug: boolean = true |
| `engine_presets` `[read-only]` | List export presets: names, platforms, targets and script export mode from export_presets.cfg (same data as project.read_export_presets plus script_export_mode). | — no parameters |

#### Group `runtime` (14 tools)

Control the running game: scene tree, node properties, method calls, signals, input injection, freeze/step, screenshot and GDScript eval. Bootstrap with runtime_install (adds the autoload agent via the editor), then start the game.

Activate with: `discover_tools {"request": ["runtime"]}` — keywords: `runtime`, `game`, `playing`, `input`, `pause`, `screenshot`, `debug`.

| Tool | What it does | Parameters |
| --- | --- | --- |
| `runtime_install` | Add the GodotMCPRuntime autoload agent to the project (via the editor addon). After this, every game run (F5 or scene.run) connects to the runtime hub automatically. The agent only runs inside the game and idles harmlessly when the MCP server is off. | — no parameters |
| `runtime_uninstall` | Remove the GodotMCPRuntime autoload from the project (via the editor addon). Destructive. | — no parameters |
| `runtime_ping` `[read-only]` | Check the runtime channel: returns godot version, pid, current scene, paused state and FPS of the RUNNING game. | — no parameters |
| `runtime_get_tree` `[read-only]` | Serialize the live scene tree of the running game (name, class, path, children). | from: string<br>max_depth: integer<br>max_nodes: integer |
| `runtime_get_node` `[read-only]` | Read properties of a node in the running game. Without `properties`, all simple-typed properties are returned. | **path**: string<br>properties: array of string |
| `runtime_set_node` | Set a property on a node of the running game. Vector/color values as {"x":..,"y":..} / {"r":..,"g":..,"b":..,"a":..} dicts. | **path**: string<br>**property**: string<br>**value**: any |
| `runtime_call_method` | Call a method on a node of the running game and return its result. | **path**: string<br>**method**: string<br>args: array |
| `runtime_emit_signal` | Emit a signal on a node of the running game with the given arguments. | **path**: string<br>**signal**: string<br>args: array |
| `runtime_input` | Inject input into the running game. One of: {"type":"key","key":"X","pressed":true,...modifiers}, {"type":"mouse_button","button_index":1,"position":{"x":..,"y":..},"pressed":true}, {"type":"mouse_motion","position":{...},"relative":{...}}, {"type":"action","action":"jump","pressed":true,"strength":1.0}. | **event**: object |
| `runtime_freeze` | Pause the running game (SceneTree.paused). Nodes with PROCESS_MODE_ALWAYS (UI, the agent itself) keep running. | — no parameters |
| `runtime_unfreeze` | Resume a paused game. | — no parameters |
| `runtime_step` | Advance a frozen game exactly one rendered frame and re-freeze. Fails when the game is not frozen. | — no parameters |
| `runtime_screenshot` `[read-only]` | Capture the running game's viewport as PNG (base64, optionally saved to output_path). Fails gracefully in headless runs. | output_path: string |
| `runtime_eval` | Run a GDScript snippet inside the running game. The snippet becomes the body of `_run()` on a temporary Node added under the CURRENT SCENE (relative NodePaths resolve from that node: use `../Name` or absolute `/root/Scene/Name`; use `return value` to return a result). | **code**: string |

## Undoing/redoing agent changes

Two layers that work together:

1. **MCP file journal** — before every mutating call, snapshots are taken of the candidate files (the `res://` paths present in the params + the open scene + `project.godot`); afterwards a diff decides which files actually changed and only those are recorded (before/after in `res://.godot-mcp/history/`). `mcp_undo` restores the previous bytes and reloads the open scenes; `mcp_redo` re-applies. The journal survives sessions (100-entry cap) and the panel shows it step by step.
2. **Godot's native history** — node-tree mutations (`node_*`, `scene_instantiate`) are wrapped in `EditorUndoRedoManager` actions: Ctrl+Z in the editor undoes the agent's edit like any manual change, and the panel exposes dedicated buttons.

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

`refresh_tools` and the tools appear (with `with_group` they become their own on-demand group). The loader discovers extensions in:

- `res://addons/godot_mcp_extended/extensions/**` (built-in),
- `res://addons/*/mcp_extensions/**` (installable extension addons — marketplace installs land here),
- `res://mcp_extensions/**` (loose project suites),

and respects per-suite enable state in `res://.godot-mcp/extensions.cfg` (the panel edits it for you). Full authoring guide in [docs/EXTENDING.md](docs/EXTENDING.md); third-party addon suites in [godot-mcp-extensions](https://github.com/reaver961025/godot-mcp-extensions).

## Typical workflow

```text
You:      "Add a StaticBody2D platform to the main scene, 64px tall."
Agent →   get_status()
          ← editor connected, Godot 4.7
Agent →   scene_get_tree()                       ← finds the parent node
Agent →   node_create {"name": "Platform", "type": "StaticBody2D", "parent": "World"}
Agent →   node_set_property {"path": "World/Platform", "property": "scale", "value": {"x": 1, "y": 4}}
Agent →   scene_save()

You:      "Now paint the level ground with grass autotile."
Agent →   discover_tools {"request": ["tilemap", "autotile"]}
Agent →   autotile_paint_connect {"node": "World/Ground", "terrain_set": 0, "terrain": 0,
                                   "cells": [[0, 0], [1, 0], [2, 0]]}

You:      "That broke the scene; roll it back."
Agent →   mcp_undo {}                            ← file journal
```

When the agent is unsure, `ask_user` asks you directly (through your client's elicitation or a panel dialog); when the work touches a third-party addon, `detect_addons` + `discover_tools` unlock its suite.

## Security

- The editor bridge listens on `127.0.0.1` (band 6650–6669) with a **per-instance token** (256 bits) published only to the machine-local registry; the runtime hub (band 6670–6689) validates the same registry.
- File tools are **sandboxed** to the project directory; `project.godot`, `.godot/` and `.git/` are protected from writes and deletion.
- HTTP outside loopback requires an explicit `--token`.
- The journal and the token live in the project/local registry; nothing leaves your machine.

## Troubleshooting

| Symptom | Fix |
| --- | --- |
| `no running Godot editor found` | Open the project in Godot with the addon enabled and call `refresh_tools`. |
| A extension's suites are missing from the catalog | Install it from the panel (**Catalog**), check `addons/mcp_ext_*/`, call `detect_addons`, and make sure the suite is not disabled (`res://.godot-mcp/extensions.cfg` / Extensions sub-tab). |
| `unknown tool` for a documented tool | Its group is inactive: activate it with `discover_tools` (the tables below show each tool's group). |
| Edits do not show up in the journal | Only disk-touching calls create entries; node-tree mutations go through the native history (Ctrl+Z or the panel buttons). |
| `ask_user` returns `input_required` | Your client declared no elicitation and the panel is not connected: retry with `requestState` + `inputResponses` (MRTR) or open the editor. |
| The panel does not appear | Check the project setting `godot_mcp_extended/panel_enabled` and that the **Godot MCP** tab is visible in the editor tab bar. |
| Headless / CI | Start with `GODOT_MCP_ALLOW_HEADLESS=1` to bring the bridge up inside a headless editor. |

## Development

```bash
go build ./... && go vet ./... && go test ./...
```

The tests include an editor-protocol simulator (e2e). Layout:

```text
cmd/godot-mcp-extended/   MCP server (stdio + HTTP streamable)
internal/mcp              protocol types (revision 2026-07-28)
internal/server           dispatcher: initialize, tools, resources, skills, tasks
internal/tasks            Tasks extension (working→terminal cycle, TTL, input)
internal/skills           Skills extension (built-in + project SKILL.md, skill://)
internal/clientio         server→client channel (elicitation)
internal/bridge           WebSocket to the editor + panel events
internal/runtimehub       running-game hub
internal/catalog          catalog with on-demand groups
addons/godot_mcp_extended/  addon: core, commands, extensions, panel, history
skills/                   built-in server skills (SKILL.md)
```

## License

MIT — see [LICENSE](LICENSE). Third-party notice in [NOTICE.md](NOTICE.md). Third-party addon suites live in [godot-mcp-extensions](https://github.com/reaver961025/godot-mcp-extensions) (MIT).

## Documentation

- [docs/TOOL_REFERENCE.md](docs/TOOL_REFERENCE.md) — the 259 tools with complete parameter tables (type, required, default and per-parameter description, exactly as they travel in the schema).
- [docs/EXTENDING.md](docs/EXTENDING.md) — writing suites and packs in GDScript.
- [docs/PROTOCOL.md](docs/PROTOCOL.md) — wire protocol (Go ⇄ addon) and MCP channel (tasks/skills/elicitation/MRTR).
- [docs/PANEL.md](docs/PANEL.md) — the editor panel and its events.
- [docs/clients.md](docs/clients.md) — configs for MCP clients.
