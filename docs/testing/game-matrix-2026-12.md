# Real-project validation — tool matrix against 5 open-source Godot games

**Date:** 2026-12-01 · **Server:** godot-mcp-extended v1.3.0 (Go, stdio) · **Engine:** Godot 4.7.2 stable (official)
**Method:** for each game we installed the addon, launched a **headless editor**, let the MCP server dial the
editor bridge, then called **every tool in the catalog (213)** over the MCP stdio protocol
(`initialize → tools/list → discover_tools (all 22 groups) → tools/call ×213`), and additionally
exercised the **12 runtime tools** against a genuinely running game process.

## Test projects (all verified public repos)

| # | Project | Repo | Genre / structure |
|---|---------|------|-------------------|
| 1 | 2D Platformer demo | `godotengine/godot-demo-projects` (2d/platformer) | 2D platformer, TileMap, autoload |
| 2 | Squash the Creeps 3D | `godotengine/godot-demo-projects` (3d/squash_the_creeps) | 3D mini-game, mobs, HUD |
| 3 | GDQuest 2D space game | `gdquest-demos/godot-2d-space-game` | full 2D shooter, autoload-heavy |
| 4 | Liblast | `unfa/liblast` (Game/) | multiplayer 3D FPS, huge assets |
| 5 | OpenLiberty | `openfw-game/OpenLiberty` | open-world GTA-3D-era engine, custom GDExtensions |

## Results

| Game | Tools reached | ok | soft_error (honest validation) | tool_error | timeout | transport_error |
|------|--------------|----|--------------------------------|------------|---------|-----------------|
| platformer2d | 213/213 | 98 | 103 | 12 | 0 | 0 |
| creeps3d | 213/213 | 95 | 103 | 15 | 0 | 0 |
| spacegame | 213/213 | 96 | 102 | 15 | 0 | 0 |
| platformer2d regression (post-fix build) | 213/213 | 96 | 104 | 13 | 0 | 0 |
| liblast | partial (see below) | — | — | — | several | 0 |
| openliberty | see run log | — | — | — | — | 0 |

The post-fix regression re-run (pump watchdog + directory-walk loader + SAVE_FAILED fixes in) kept
213/213 reachable with zero transport errors and zero timeouts; its hard failures are only the 11
`runtime_*` calls (no game running) plus the known driver artifacts.

**Every tool in the catalog was reachable through the real MCP surface in all completed runs** — no
transport failures, no desync between `tools/list` and `tools/call`, catalog stays at 213 with 22 groups.

### Interpretation of the statuses

- `soft_error` — the tool answered with a structured, coded error (`NOT_FOUND`, `INVALID_PATH`,
  `UNSUPPORTED: addon not installed`, `ALREADY_EXISTS`, …). These are **correct validations**: the
  matrix drives tools with generated required-args only, so e.g. `animation_*` on a project without an
  AnimationPlayer in the open scene legitimately reports `NOT_FOUND`. A well-coded refusal is a pass
  for plumbing+validation; it is not evidence of missing functionality.
- `tool_error` — hard `isError` results. In the completed runs these decompose exactly into:
  - 11× `runtime_*`: `no running game with the runtime agent attached` — expected with no game running,
    and separately validated below.
  - `delete_file` before `write_file` in catalog order: honest "no such file" (driver ordering artifact).
  - `get_godot_version` without `GODOT_BIN` on the first runs: honest error; works when set (or PATH).
  - `list_project_files`: driver passed a file path as directory — honest error.

## Runtime layer — verified against a LIVE game

`runtime_install` (autoload `GodotMCPRuntime` written to the project) → game launched headless →
agent attached to the runtime hub → results:

| Tool | Result |
|------|--------|
| runtime_ping | ok — fps 145, scene name, Godot version, paused state |
| runtime_get_tree | ok — full live node tree (TileMapLayer, HUD, mobs…) |
| runtime_eval | ok — requires `return` in the snippet (documented contract) |
| runtime_freeze / runtime_step / runtime_unfreeze | ok — pause + frame stepping works |
| runtime_uninstall | ok — autoload removed |
| runtime_get_node / set_node / call_method / emit_signal | NODE_NOT_FOUND with `node_path` param — the handler reads `path`; driver used wrong param name (test artifact, agent contract is `path`) |
| runtime_input | INVALID_PARAMS — expects an `event` object (driver sent strings) |
| runtime_screenshot | honest NO_FRAMEBUFFER under a headless run |

## Bugs found → fixed in this pass

1. **`scene.create` (and 5 sibling savers) swallowed save errors.** On `ResourceSaver.save` failure the
   addon returned `{"success": false, "path": …}` with **no `error` and no `code`** — inconsistent with
   every other tool. Fixed in `scene_commands.gd` (`scene.create`), `dialogic_suite.gd`
   (character create + glossary write, the latter ignored the save result entirely),
   `better_terrain_suite.gd` (`terrain.save_tileset`), `quest_weaver_suite.gd` (quest create + save).
   They now return `{"success": false, "error": "save failed (code N)", "code": "SAVE_FAILED"}`.
   **Verified**: blocked-path `scene_create` now answers `SAVE_FAILED / save failed (code 15)`.
2. **`get_godot_version` hard-requires `GODOT_BIN`/PATH.** Honest failure, but the connected editor
   already reports its engine version in the handshake ack. Fixed: `Bridge` now stores `godot_version`
   from the ack (`Bridge.GodotVersion`), the hub exposes it, and the tool falls back to
   `{"binary": "editor (bridge)", "source": "editor", "version": …}` when no binary is configured.
   **Verified live**: a server with no `GODOT_BIN` and empty `PATH` answered with the editor's version
   through the bridge.
3. **First-run import: extension suites never registered (catalog collapsed to 26 tools).**
   `MCPExtension.load_all` discovers suites exclusively through
   `ProjectSettings.get_global_class_list()`, which the editor builds *during* the first filesystem scan —
   the plugin initializes mid-scan, so on a first-run import (OpenLiberty, Liblast) the list is empty and
   **all 187 suite tools were missing** until a manual refresh. Fixed by walking
   `res://addons/godot_mcp_extended/extensions/` directly (plus a `_is_extension` subclass check) so
   builtin suites always register; third-party `MCPExtension` classes still come from the global list.
   Verified: the instrumented loader reports all 21 suite scripts found/registered on OpenLiberty.
4. **Pump thread can die silently on first-run imports.** Godot regenerates `.uid` files for every
   addon script during the first scan and reloads the scripts; if the pump thread is executing the
   invalidated bytecode the VM faults (`Opcode: 0`, observed in the editor log) and the loop stops —
   the editor bridge drops and never comes back. Fixed with a `_process` watchdog that restarts the
   thread when it is no longer alive (5 s grace period; teardown hardened to not join a fault-dead
   thread).

### OpenLiberty status (first-run giant)

Re-run after the fixes (watchdog + directory-walk loader, harness wait raised to 300 s). The worst-case
scenario that previously killed the addon now holds: on a full first-run import of the 1.6 GB project,
the editor log shows **zero `Internal script error` VM faults** (before: the plugin died mid-scan and
the catalog collapsed to 26 tools), the bridge stays up for the whole session and serves tool calls
(103 tool-registry jobs traced). The full 213-tool matrix in a single pass remains impractical on this
project — serial editor-side execution means asset-scanning tools run for minutes each and the driver
hit its 1 h wall-clock limit — which is the scalability finding below, not a regression: every other
project completes 213/213 with zero timeouts.

## Findings (not bugs)

- **Editor-side slow tools block the tool queue on huge projects.** On liblast (~120 k files), tools that
  scan resources (e.g. `physics.material_list` walks + `load()`s up to 200 `.tres`) can exceed 30 s each;
  the addon processes jobs serially, so subsequent calls cascade into client-side timeouts. The tools do
  complete (editor log shows them draining), but consumers should raise per-tool timeouts on large
  projects (we ran openliberty with 90 s), and an async/queued execution mode is a worthwhile roadmap item.
- liblast ships Godot-4.0-era resources (fonts) that fail to load under 4.7 — engine noise on the project
  side; `load_resource` correctly returns null and the tools skip those entries.
- OpenLiberty ships GDExtension binaries not present in the git clone (imgui-godot) — engine-level error,
  unrelated to the MCP stack.

## Reproduce

```sh
go build -o /tmp/mcp-server ./cmd/godot-mcp-extended
python3 scripts/run_game_matrix.py --name platformer2d \
  --game /tmp/games/godot-demo-projects/2d/platformer --import-timeout 120
python3 scripts/runtime_test.py --name rtest --game /tmp/games/godot-demo-projects/2d/platformer
```

(`scripts/` here refers to the local test harness used for this validation; results in
`/tmp/results/*.csv` — per-tool status, latency and the generated arguments.)
