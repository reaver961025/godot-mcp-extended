# El panel "Godot MCP" del editor

El panel vive en la **pestaña principal** del editor (junto a 2D/3D/Script) y se genera íntegramente por código (`addons/godot_mcp_extended/panel/`). Se desactiva con el ajuste de proyecto `godot_mcp_extended/panel_enabled = false`.

## Sub-pestañas

| Pestaña | Contenido | Fuente de datos |
| --- | --- | --- |
| **Actividad** | Feed en vivo de llamadas del agente (hora, cliente, tool, duración, resultado) + dashboard: top herramientas, tasa de error, duración media, barras por hora. | `MCPPanelBus.activity` — se alimenta de dos vías: el despacho local del addon y los eventos `mcp.panel_event` del servidor Go (con nombre del cliente y las herramientas de archivos que no pasan por el editor). Deduplicación por ventana de 600 ms. |
| **Log** | Log persistente con filtro de texto, exportación a `user://godot_mcp/logs/session_*.log` y límite de 2000 líneas. | Señales `log_entry` y `command_finished` del bus. |
| **Extensiones** | Suites detectadas (builtin + addons de extensión) con identidad del manifest (`id v1.0.0`), estado y acción; doble clic habilita/deshabilita; instalación por ZIP local o URL (HTTPRequest + ZIPReader, admite archives con carpeta raíz GitHub); "Recargar catálogo" re-ejecuta el pase de extensiones y notifica `mcp.catalog_changed` al servidor Go. | Escaneo de `res://addons/*/mcp_extensions` + snapshot del loader (`extensions_status`) + manifest `mcp_extension.json` de cada addon. Estado persistente en `res://.godot-mcp/extensions.cfg`. |
| **Catálogo** | Marketplace de extensiones: consulta los releases de GitHub de `godot-mcp-extensions` (repo configurable, persistido en `res://.godot-mcp/panel.cfg`), compara versión instalada vs disponible y ofrece **Instalar / Actualizar / Desinstalar** por fila (botones en el Tree, doble clic = instalar/actualizar). La instalación descarga el ZIP, mueve la copia anterior a `res://.godot-mcp/marketplace_backup/`, extrae con guardia zip-slip (solo rutas `addons/…`), rescanea el filesystem (`EditorInterface.get_resource_filesystem().scan()`), recarga las suites y notifica `mcp.catalog_changed`. Convención de releases: tag `<id>-v<semver>` + asset `<id>-<semver>.zip`; el pack completo viaja como `pack-v<semver>`. | `HTTPRequest` a la API de releases de GitHub (rate limit 60/h sin token; reintentar con «Actualizar catálogo») + manifests `mcp_extension.json` de `res://addons/*/`. |
| **Historial** | Journal de ediciones del agente con Deshacer/Rehacer por paso, undo/redo nativo del editor (EditorUndoRedoManager) y vaciado. | `MCPHistory.list_steps()` + señal `history_changed`. |
| **Docs** | Todas las herramientas registradas con grupo, anotaciones, descripción y JSON Schema; buscador; ejemplo de llamada copiable al portapapeles. | `MCPToolRegistry.tool_meta_list()` del servidor vivo. |
| **Grupos/Skills** | Grupos a demanda (nombre, tools, activo, keywords) y listado de skills MCP con contenido (local o servido). | Push `mcp.groups` del Go + `group_defs()` local; push `mcp.skills` + escaneo de `res://skills` y `res://.godot-mcp/skills`. |
| **Runtime** | Jugar/Parar/Escena actual (EditorInterface), estado del hub de runtime (conectado, pid, proyecto) y feed de llamadas `runtime_*`. | Señal `runtime_status` (push del Go desde el runtimehub) + `command_finished`. |
| **Ajustes** | Estado del puente (puerto, clientes, herramientas, journal), toggle del panel, copiar token, about. | Servidor vivo + `ProjectSettings`. |

## Elicitations UI

Cuando el agente llama a `ask_user` con destino al panel (o cuando el cliente MCP no soporta elicitation y el editor está conectado), el servidor Go llama `panel.elicit` por el puente:

1. El dispatcher del addon encola el job; el handler registra la pregunta en el bus (`elicit_requested`).
2. El panel muestra un diálogo construido por `elicit_dialog.gd` según `kind`: confirm (checkbox), text (LineEdit) o choice (OptionButton), con botones **Aceptar / Rechazar / Cancelar** (modelo de tres acciones del MCP).
3. La respuesta vuelve por el bus (`answer_elicit`); el handler asíncrono se reanuda y la llamada devuelve `{"success": true, "action": ..., "content": ...}` al servidor Go, que la transforma en la respuesta de `ask_user`.
4. El diálogo también queda registrado en el feed (`elicitation` / `elicitation_result`).

Timeout: 90 s en el bus; 120 s en el puente; si expira, la respuesta es `cancel`.

## Bus de eventos (`MCPPanelBus`)

Nodo en `/root/GodotMCPPanelBus` creado por el plugin (sobrevive a reconstrucciones del servidor). Señales:

| Señal | Emisión |
| --- | --- |
| `command_started(method, params, client)` / `command_finished(method, ok, duration_ms, error)` | Cada llamada ejecutada por el addon. |
| `panel_event(kind, payload)` | Cualquier evento del servidor Go. |
| `extensions_status(suites)` | Cada pase del loader de extensiones. |
| `history_changed()` | Cada entrada/deshacer/rehacer del journal. |
| `runtime_status(status)` | Push del runtime hub. |
| `skills_updated(skills)` / `groups_updated(groups)` | Snapshots del Go. |
| `log_entry(text)` | Líneas del log. |
| `elicit_requested(id, payload)` / `elicit_answered(id, answer)` | Flujo de elicitation en el panel. |

Los consumidores usan `MCPPanelBus.instance()`; el servidor vivo está disponible en `bus.get_meta("mcp_server")`.

## Undo/redo

- **Journal de archivos** (`MCPHistory`, hijo del servidor): snapshots before/after de los archivos candidatos de cada llamada que no es read-only; entradas solo cuando los bytes cambian; persistido en `res://.godot-mcp/history.json` + blobs en `res://.godot-mcp/history/`; límite de 100 entradas / 48 MB.
- **Historial nativo**: las mutaciones de nodos (`node.*`, `scene.instantiate`) se envuelven con `MCPSceneUtil.undoable(...)` en acciones del `EditorUndoRedoManager` (historial "Scene") — Ctrl+Z del editor las deshace.
- `mcp_undo` / `mcp_redo` / `mcp_history` exponen el journal al agente; el tab Historial lo expone al humano.
