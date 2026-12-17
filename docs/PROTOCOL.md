# Wire protocol

Dos canales conviven en godot-mcp-extended: el **canal MCP** (servidor Go ⇄ cliente IA, sobre stdio o HTTP streamable) y el **canal de editor** (servidor Go ⇄ addon Godot, JSON-RPC 2.0 sobre WebSocket). Esta página documenta ambos, incluidas las extensiones oficiales del protocolo MCP que el servidor implementa.

Versión en inglés incluida al final de cada sección (resumen).

## Canal editor: Go ⇄ addon Godot

Un objeto JSON por **frame de texto** WebSocket, JSON-RPC 2.0 en `ws://127.0.0.1:<port>` (banda 6650–6669, fija con `GODOT_MCP_EDITOR_PORT`).

### Handshake

El cliente conecta y envía exactamente un frame de autenticación **antes de cualquier request**:

```json
{"auth": "<64 hex chars>", "version": "1.0.0"}
```

El addon responde:

```json
{"authed": true, "godot_version": "4.7.2-stable (official)", "version": "1.0.0", "project_path": "/abs/path/to/game"}
```

Un token malo cierra el WebSocket con código `1008`.

### Requests

```json
{"jsonrpc": "2.0", "id": 1, "method": "scene.get_tree", "params": {}}
```

`method` es un **meta method** del transporte o un id de herramienta registrado. El addon responde:

```json
{"jsonrpc": "2.0", "id": 1, "result": {"success": true, "...": "..."}}
```

Los sobres de herramientas siempre llevan `success: bool`; los fallos añaden `error: String` y normalmente `code: String` (`NO_SCENE`, `NODE_NOT_FOUND`, `UNSUPPORTED`, ...). Ojo: Godot serializa los ids como flotantes (`"id": 1.0`).

### Meta methods

| Method | Params | Result |
| --- | --- | --- |
| `ping` | — | `{"success": true}` |
| `tools.list` | `{"include_schema": true}` | `{"tools": [{method, description, group, schema, annotations}], "groups": [{name, description, keywords}]}` |
| `tools.schema` | `{"method": "scene.get_tree"}` | `{"schema": {...}}` |
| `refresh` | — | Re-detecta extensiones GDScript y packs (hot reload). `{"success": true, "refreshed": true}` |
| `panel.elicit` | `{message, kind, choices, default, title}` | Muestra la pregunta en el panel y **espera** al humano: `{"success": true, "action": "accept\|decline\|cancel", "content": {...}}` (handler asíncrono; el dispatcher hace `await`). |

### Notification frames (servidor → editor y editor → servidor)

Un frame **sin `id`** es una notificación; no se responde nunca.

| Method | Dirección | Payload |
| --- | --- | --- |
| `mcp.panel_event` | Go → editor | `{event: activity\|task\|elicitation\|elicitation_result, tool, ok, duration_ms, client, ts, ...}` — feed del panel. |
| `mcp.skills` | Go → editor | `{skills: [{name, description, source, uri, files}]}` — snapshot tras cada refresh. |
| `mcp.groups` | Go → editor | `{groups: [{name, description, keywords, tools, active}]}` — estado de activación. |
| `mcp.runtime_status` | Go → editor | `{connected, pid, project_path, ts}` — conexión/desconexión del juego. |
| `mcp.catalog_changed` | editor → Go | `{}` — el panel tocó extensiones/católogo; el servidor re-pull y emite `tools/list_changed` a los clientes MCP. |

El addon puede responder a `mcp.catalog_changed` solo cuando quiere (ver `mcp_server._notify_catalog_changed`); el servidor Go lo escucha en su read loop (`bridge.hub.AttachPanelEvents`).

### Instance registry

Cada instancia del editor publica `<registry_dir>/projects.json` (Linux: `~/.local/share/godot-mcp-extended/`, override con `GODOT_MCP_REGISTRY_DIR`):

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

El archivo de token guarda el token hex de 256 bits. El servidor Go localiza las entradas por ruta canónica del proyecto.

### Threading model

El addon ejecuta la I/O de sockets (accept, poll, auth, `tools.list`/`tools.schema`/`ping`, pump de respuestas) en un hilo dedicado — esas rutas solo tocan el registry bajo mutex. Todo lo demás (handlers que tocan `EditorInterface`) se encola al hilo principal con `call_deferred`; un handler asíncrono (`panel.elicit`) suspende el drain y se reanuda con la respuesta del humano, sin bloquear el render del editor.

---

## Canal MCP: Go ⇄ cliente IA

### Versiones del protocolo

Negociación en `initialize` con `SUPPORTED_PROTOCOL_VERSIONS`: `2026-07-28`, `2025-11-25`, `2025-06-18`, `2025-03-26`, `2024-11-05`. Los clientes stateless de 2026-07-28 pueden saltarse el handshake y consultar `server/discover` (capacidades + `serverInfo` + `instructions`); el servidor también acepta `initialize` si el cliente lo envía.

### Capacidades anunciadas

```json
{
  "capabilities": {
    "tools": {"listChanged": true},
    "resources": {"listChanged": true},
    "tasks": {"list": true, "cancel": true, "requests": {"tools": {"call": true}}},
    "extensions": {
      "io.modelcontextprotocol/tasks": {},
      "io.modelcontextprotocol/skills": {"directoryRead": true}
    }
  }
}
```

`tasks` y `extensions` solo se anuncian en `2025-11-25`/`2026-07-28` según corresponda.

### Tasks (`io.modelcontextprotocol/tasks`)

- Las herramientas largas declaran `execution.taskSupport: "optional"` en `tools/list` (runtime_*, herramientas del editor).
- El cliente hace opt-in con la capacidad `tasks` (2025-11-25) o con `_meta: {"io.modelcontextprotocol/tasks": {}}` por petición (2026).
- `tools/call` task-aumentado (params con `"task": {}`) responde:

```json
{"resultType": "task", "taskId": "…", "status": "working", "ttlMs": 3600000, "pollIntervalMs": 500}
```

- `tasks/get {taskId}` → `{taskId, status, statusMessage?, inputRequests?, result?, error?}` con estados `working | input_required | completed | failed | cancelled`.
- `tasks/result {taskId}` → el resultado final (error JSON-RPC si aún no terminó).
- `tasks/update {taskId, inputResponses}` → entrega input a un task en `input_required`.
- `tasks/cancel {taskId}` → cancelación cooperativa.
- Los cambios de estado se emiten como `notifications/tasks {taskId, status, ...}`.

### Skills (`io.modelcontextprotocol/skills`)

- `skills/list` → `{resultType: "complete", skills: [{uri, frontmatter, resources: [{uri, digest, size}]}], ttlMs, cacheScope}`.
- `skills/get {uri}` → el mismo sobre con una entrada.
- `resources/read {uri: "skill://<name>/SKILL.md"}` → `{contents: [{uri, mimeType, text}]}`; cualquier archivo del manifiesto es legible por la misma URI `skill://<name>/<relpath>`.
- `resources/directory/read {uri: "skill://<name>"}` → lista de archivos (capacidad `directoryRead`).
- Fuentes: skills builtin (compiladas en el binario), `res://skills/<name>/` y `res://.godot-mcp/skills/<name>/` del proyecto.

### Elicitation y MRTR

- **Form mode**: el servidor envía `elicitation/create {mode: "form", message, requestedSchema}` cuando el cliente declaró la capacidad; la respuesta `{action: accept|decline|cancel, content?}` se normaliza en la herramienta `ask_user`.
- **Panel de Godot**: si el editor está conectado, `ask_user {target: "editor"}` (o `auto` sin elicitation del cliente) llama `panel.elicit` por el canal editor y espera al humano.
- **MRTR (2026-07-28)**: sin canales interactivos, `ask_user` responde `{"resultType": "input_required", "inputRequests": {"answer": {"method": "elicitation/create", "params": {...}}}, "requestState": "st-…"}`. El cliente reintenta el `tools/call` con `requestState` en `_meta` y las respuestas en `inputResponses` (en `_meta` o en params); el token de continuación vive 15 minutos.

### Eventos hacia el editor

Cada `tools/call` emite `mcp.panel_event` al editor (feed del panel) con `{event: "activity", tool, ok, duration_ms, client, ts}`; los cambios de catálogo (`discover_tools`, refresh del editor) emiten snapshots `mcp.groups`/`mcp.skills`.

---

## English summary

Two channels: **MCP** (Go server ⇄ AI client; stdio/streamable HTTP) and **editor** (Go server ⇄ Godot addon; JSON-RPC 2.0 over WebSocket, token-authed, band 6650–6669). The editor channel adds notification frames (no `id`): `mcp.panel_event`, `mcp.skills`, `mcp.groups`, `mcp.runtime_status` (Go → editor) and `mcp.catalog_changed` (editor → Go). The MCP channel negotiates 2024-11-05 → 2026-07-28, implements the official Tasks and Skills extensions, form elicitation, `ask_user` with an MRTR (`InputRequiredResult`) fallback, and pushes live activity events to the editor panel.
