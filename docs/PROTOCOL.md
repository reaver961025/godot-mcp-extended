# Wire protocol (Go server ⇄ Godot addon)

One JSON object per WebSocket **text frame**, JSON-RPC 2.0 on `ws://127.0.0.1:<port>` (port band 6650–6669, pin with `GODOT_MCP_EDITOR_PORT`).

## Handshake

The client connects, then sends exactly one auth frame **before any request**:

```json
{"auth": "<64 hex chars>", "version": "1.0.0"}
```

The addon replies:

```json
{"authed": true, "godot_version": "4.7.2-stable (official)", "version": "1.0.0", "project_path": "/abs/path/to/game"}
```

A bad token is answered with WebSocket close code `1008`.

## Requests

```json
{"jsonrpc": "2.0", "id": 1, "method": "scene.get_tree", "params": {}}
```

`method` is either a **meta method** handled by the transport layer or a registered tool id. The addon answers:

```json
{"jsonrpc": "2.0", "id": 1, "result": {"success": true, "...": "..."}}
```

Tool envelopes always carry `success: bool`; failures add `error: String` and usually `code: String` (`NO_SCENE`, `NODE_NOT_FOUND`, `UNSUPPORTED`, ...). Note Godot serializes ids as floats (`"id": 1.0`).

### Meta methods

| Method | Params | Result |
| --- | --- | --- |
| `ping` | — | `{"success": true}` |
| `tools.list` | `{"include_schema": true}` | `{"tools": [{method, description, group, schema, annotations}], "groups": [{name, description, keywords}]}` |
| `tools.schema` | `{"method": "scene.get_tree"}` | `{"schema": {...}}` |
| `refresh` | — | Re-discovers GDScript extensions (hot reload). `{"success": true, "refreshed": true}` |

## Instance registry

Every editor instance publishes `<registry_dir>/projects.json` (Linux: `~/.local/share/godot-mcp-extended/`, override with `GODOT_MCP_REGISTRY_DIR`):

```json
[
  {
    "project_path": "/abs/path/to/game",
    "port": 6650,
    "token_path": "/home/you/.local/share/godot-mcp-extended/token_1234.txt",
    "pid": 1234,
    "started_at": 1767185307,
    "godot_version": "4.7.2-stable (official)"
  }
]
```

The token file holds the 256-bit hex auth token. The Go server matches entries by canonical project path.

## Threading model

The addon runs socket I/O (accept, poll, auth, `tools.list`/`tools.schema`/`ping`, reply pump) on a dedicated thread — these paths only touch the registry under a mutex. Everything else (tool handlers touching `EditorInterface`) is queued to the editor's main thread via `call_deferred`; responses are pumped back by the socket thread. This keeps the bridge responsive even in headless/low-processor-mode editors.
