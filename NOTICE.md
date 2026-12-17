# NOTICE

## Clean-room statement

This project is a clean-room implementation: the wire protocol, the Go
server and the GDScript addon were written from scratch, and no source
code, configuration or data files were copied from any other Godot MCP
server. This repository does not reference, depend on or bundle any other
MCP implementation.

The design patterns it uses — a WebSocket bridge running inside the editor,
file tools that work without the editor, on-demand tool groups activated by
the client, a keyword-ranking `search_tools` meta-tool, and GDScript
extension suites — are common building blocks that are re-implemented here
independently.

## Companion addons (not bundled; suites live in the extensions repo)

Since 2.0, the tool suites for third-party addons live outside this
repository, in [godot-mcp-extensions](https://github.com/reaver961025/godot-mcp-extensions)
as individually installable addons (one per suite, each with its own GitHub
release installable from the editor panel marketplace).
Those suites only call the public APIs of these addons when they are
installed in your project. The addons are **not** distributed with either
repository:

- **[Portponky/better-terrain](https://github.com/Portponky/better-terrain)**
  (Unlicense / public domain)
- **[dialogic-godot/dialogic](https://github.com/dialogic-godot/dialogic)**
  (MIT)
- **[undomick/godot_nexus_quest_weaver](https://github.com/undomick/godot_nexus_quest_weaver)**
  (MIT)
