# NOTICE

## Clean-room statement

This project is a clean-room implementation. No source code, configuration
or data files were copied from the projects below; the protocol, the Go
server and the GDScript addon were written from scratch. The following
*design ideas* were used as references:

- **[NPGameDev/godot-mcp-toolkit](https://github.com/NPGameDev/godot-mcp-toolkit)**
  (MIT) — the GDScript extension model (a base class discovered by
  reflection), the on-demand tool-group concept, the machine-wide instance
  registry with per-instance tokens, and the general bridge layout
  (MCP server in front, WebSocket JSON-RPC into the editor).
- **[yanhuifair/Godot-MCP](https://github.com/yanhuifair/Godot-MCP)**
  (AGPL-3.0) — the breadth-first catalog philosophy, the `search_tools`
  keyword-ranking tool and the split between file tools that work without
  the editor and editor tools that go through the bridge. **No code was
  copied from this repository** (its license does not extend to this
  project precisely because nothing was derived from its source).

## Companion addons (not bundled)

The tool suites in `addons/godot_mcp_extended/extensions/builtin/` only
call the public APIs of these addons when they are installed in your
project. They are **not** distributed with this repository:

- **[Portponky/better-terrain](https://github.com/Portponky/better-terrain)**
  (Unlicense / public domain)
- **[dialogic-godot/dialogic](https://github.com/dialogic-godot/dialogic)**
  (MIT)
- **[undomick/godot_nexus_quest_weaver](https://github.com/undomick/godot_nexus_quest_weaver)**
  (MIT)
