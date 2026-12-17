# godot-mcp-extended

Servidor MCP (Model Context Protocol) para **Godot 4.7+** que permite a agentes de código IA abrir, inspeccionar y editar tu proyecto de juego — con un **panel de editor dedicado** (pestaña "Godot MCP" junto a 2D/3D), **undo/redo de ediciones del agente**, **packs de extensiones** para addons de terceros y protocolo MCP moderno (**Tasks, Skills y Elicitation** según 2025-11-25/2026-07-28).

- **259 herramientas** en total: 13 que funcionan con el editor cerrado, 54 del editor y del historial cuando está abierto, y 192 en **21 grupos a demanda** que se activan con una llamada.
- **Superficie siempre visible mínima**: al arrancar solo se ven las herramientas meta, de archivos y de historial; los grupos a demanda se activan cuando hacen falta para que la lista de herramientas siga siendo legible.
- **Panel del editor dedicado**: feed en vivo del agente, log de comandos, gestor de extensiones (instalar/habilitar/deshabilitar/eliminar), historial con deshacer/rehacer, documentación de todas las herramientas, gestor de grupos/skills, monitor de runtime y ajustes.
- **Extensible en GDScript y con extensiones individuales**: suelta un archivo `.gd` o instala una extensión (`addons/<addon>/mcp_extensions/`) y sus herramientas aparecen en el servidor — sin código Go, sin recompilar. Cada extensión de [godot-mcp-extensions](https://github.com/reaver961025/godot-mcp-extensions) (Better Terrain, Dialogic, Nexus Quest Weaver) es un addon independiente con su propio release de GitHub, y el **marketplace del panel** la detecta, descarga e instala a un clic.
- **Protocolo MCP completo**: negocía 2024-11-05 → 2026-07-28; extensiones oficiales `io.modelcontextprotocol/tasks` y `io.modelcontextprotocol/skills`; elicitation (form) con fallback MRTR (`InputRequiredResult`); tools `ask_user` y `mcp_undo`/`mcp_redo`/`mcp_history`.
- **Seguro por defecto**: el addon escucha en loopback con token por instancia; las operaciones de archivo están sandboxadas al directorio del proyecto y `.git`/`.godot`/`project.godot` están protegidos.

> **Migración 1.5 → 2.0**: las 47 herramientas de Better Terrain, Dialogic y Quest Weaver se separaron al pack [godot-mcp-extensions](https://github.com/reaver961025/godot-mcp-extensions). El core 2.0 las detecta automáticamente cuando el pack está instalado; `detect_addons` te dice qué falta. Todo lo demás funciona igual.

## Novedades 2.1

| Área | Qué cambia |
| --- | --- |
| Marketplace del panel | Nueva sub-pestaña **Catálogo**: consulta los releases de [godot-mcp-extensions](https://github.com/reaver961025/godot-mcp-extensions), compara la versión instalada (manifest `mcp_extension.json`) con la disponible y **instala/actualiza/desinstala cada extensión a demanda** — descarga el ZIP, lo extrae en `addons/` con backup, recarga en caliente y notifica `tools/list_changed`. |
| Extensiones individuales | El pack se separó en addons instalables uno a uno (`mcp_ext_better_terrain`, `mcp_ext_dialogic`, `mcp_ext_quest_weaver`), cada uno con manifest, `plugin.cfg`, README y release propio (`better_terrain-v1.0.0`, `dialogic-v1.0.0`, `quest_weaver-v1.0.0`, `pack-v1.0.0`). Instala solo la que quieras. |
| Docs tipadas | TOOL_REFERENCE llega a las 259 herramientas con sus tablas completas de parámetros; los README muestran los parámetros con tipos herramienta por herramienta. |

## Novedades 2.0

| Área | Qué cambia |
| --- | --- |
| Panel del editor | Pestaña principal **Godot MCP** con feed en vivo del agente, log persistente, gestor de extensiones, historial undo/redo, docs de herramientas, grupos/skills, monitor de runtime y ajustes. Se desactiva con el ajuste de proyecto `godot_mcp_extended/panel_enabled`. |
| Undo/redo | Journal de archivos (`res://.godot-mcp/`) que registra cada edición del agente que toca disco: `mcp_undo`/`mcp_redo`/`mcp_history` desde el cliente y botones en el panel. Las mutaciones de nodos van además por el historial nativo de Godot (Ctrl+Z funciona). |
| Packs de extensiones | El cargador descubre `res://addons/*/mcp_extensions/**` y `res://mcp_extensions/**`, con estado de habilitación por suite (`res://.godot-mcp/extensions.cfg`) y notificación al servidor (`mcp.catalog_changed`) para que los clientes reciban `tools/list_changed` al instante. |
| Tasks | Las herramientas largas (runtime, editor) declaran `execution.taskSupport`; los clientes que optan al Tasks extension reciben un `CreateTaskResult` y hacen polling con `tasks/get`/`tasks/result`/`tasks/cancel`/`tasks/update`. |
| Skills | Extensión oficial `io.modelcontextprotocol/skills`: 6 skills builtin de Godot (escenas, tiles, runtime, testing, autoría de extensiones, setup de proyecto) + skills del proyecto en `res://skills/`. Se leen con `skills/list`, `skills/get` y `resources/read`. |
| Elicitation | Herramienta `ask_user`: pregunta al humano por elicitation/create (clientes que la declaran), por el panel de Godot (diálogo con botones) o por MRTR (`InputRequiredResult` + `requestState`) en clientes stateless de 2026. |

## Cómo funciona

```text
┌──────────────┐   MCP (stdio o HTTP streamable)   ┌──────────────────────┐
│  Cliente IA  │ ◄────────────────────────────────► │  Servidor MCP en Go  │
│              │   tools + skills + tasks +         │  godot-mcp-extended  │
└──────────────┘   elicitation                     └─────────┬────────────┘
                                     13 herramientas ─┘        │ WebSocket + JSON-RPC 2.0,
                                     (sin editor)              │ token por instancia
                                                               ▼
                                                  ┌─────────────────────────┐
                                                  │  Addon del editor Godot  │
                                                  │  addons/godot_mcp_ext…   │
                                                  │  • comandos integrados   │
                                                  │  • 21 grupos a demanda   │
                                                  │  • packs de extensiones  │
                                                  │  • journal undo/redo     │
                                                  │  • panel "Godot MCP"     │
                                                  └─────────────────────────┘

    ┌──────────────────────┐   WebSocket (hub de runtime, banda 6670-6689) ┌─────────────┐
    │  Servidor MCP en Go  │ ◄─────────────────────────────────────────── │ JUGANDO     │
    │  (grupo runtime)     │      el agente autoload se conecta           │ GodotMCPRun │
    └──────────────────────┘                                              └─────────────┘
```

El **servidor Go** habla MCP con tu cliente IA y JSON-RPC 2.0 sobre WebSocket con el editor. El **addon** corre dentro del editor, ejecuta las herramientas en el hilo principal (tocan `EditorInterface`), registra cada llamada en el journal y alimenta el panel. El servidor y el editor se notifican mutuamente: actividad del agente (con nombre del cliente), snapshots de skills/grupos, estado del runtime y avisos de catálogo cambian en ambas direcciones en tiempo real.

Clientes soportados (configs para copiar y pegar en [docs/clients.md](docs/clients.md)): OpenCode, pi, Claude Desktop, Claude Code, Cursor, VS Code (GitHub Copilot), Zed, Cline, Windsurf, Continue y Gemini CLI.

## Instalación

### 1. El servidor (Go 1.23+)

```bash
go install github.com/reaver961025/godot-mcp-extended@latest
```

O compilar desde el código:

```bash
git clone https://github.com/reaver961025/godot-mcp-extended
cd godot-mcp-extended
go build -o godot-mcp-extended ./cmd/godot-mcp-extended
```

### 2. El addon (Godot 4.7+)

Copia `addons/godot_mcp_extended/` dentro de tu proyecto Godot y activa **Godot MCP Extended** en *Proyecto → Ajustes del proyecto → Plugins*. El panel Output del editor muestra:

```text
MCP: godot-mcp-extended listening on 127.0.0.1:6650
```

En la barra de pestañas del editor aparece **Godot MCP** (junto a 2D/3D/Script): es el panel dedicado; detalles más abajo.

### 3. Las extensiones (opcional, una a una)

Las suites para addons de terceros ya no vienen builtin y cada una se instala por separado. La forma cómoda es el **marketplace del panel**: abre **Godot MCP → Catálogo → Actualizar catálogo** y pulsa Instalar en la extensión que quieras (Better Terrain, Dialogic o Nexus Quest Weaver). El panel descarga el ZIP del release, lo extrae en `addons/`, recarga el catálogo y tus clientes MCP reciben `tools/list_changed`.

A mano, descarga el ZIP de la extensión desde [releases](https://github.com/reaver961025/godot-mcp-extensions/releases) y descomprímelo en la raíz del proyecto:

```bash
curl -L -o /tmp/better_terrain.zip \
  https://github.com/reaver961025/godot-mcp-extensions/releases/download/better_terrain-v1.0.0/better_terrain-1.0.0.zip
unzip /tmp/better_terrain.zip -d <tu-proyecto>
```

Verifica con `detect_addons` qué addons tienen sus suites presentes, y activa sus grupos con `discover_tools`.

### 4. Apunta tu cliente al servidor

Config de copiar y pegar para tu cliente en [docs/clients.md](docs/clients.md). El caso estándar (Claude Desktop / Cursor / Cline):

```json
{
  "mcpServers": {
    "godot": {
      "command": "godot-mcp-extended",
      "args": ["--project", "/ruta/a/tu/proyecto"]
    }
  }
}
```

### Verifica la instalación

Con el editor abierto y el addon activo:

```text
> get_status()
{"editor_connected": true, "project_path": "...", "total_tools": 259, ...}
> refresh_tools()
```

## El panel "Godot MCP" (pestaña principal del editor)

La pestaña aparece junto a **2D/3D** y concentra todo el control del puente MCP:

| Sub-pestaña | Contenido |
| --- | --- |
| **Actividad** | Feed en vivo de cada llamada del agente (hora, cliente, tool, duración, OK/ERROR) + dashboard de uso: top de herramientas, tasa de error, duración media y actividad por hora. |
| **Log** | Log persistente de comandos con filtro de texto y exportación a `user://godot_mcp/logs/`. |
| **Extensiones** | Suites instaladas (builtin + packs) con estado; doble clic para habilitar/deshabilitar (persistente en `res://.godot-mcp/extensions.cfg`); instalar packs por URL de ZIP o archivo local; recarga el catálogo y notifica a los clientes MCP. |
| **Catálogo** | Marketplace de extensiones: lista los releases de godot-mcp-extensions con versión instalada vs disponible; botones por fila para Instalar / Actualizar / Desinstalar (doble clic = instalar/actualizar); descarga, extracción con backup y recarga en caliente del catálogo. |
| **Historial** | Journal de ediciones del agente con **Deshacer/Rehacer** por paso, acceso al undo/redo nativo del editor y botón de vaciado. |
| **Docs** | Documentación de comandos: todas las herramientas registradas con descripción, grupo, anotaciones y esquema JSON, con buscador y ejemplo copiable. |
| **Grupos/Skills** | Grupos a demanda con su estado de activación y el listado de **skills MCP** (builtin + proyecto) con su contenido. |
| **Runtime** | Botones Jugar/Parar/Escena actual, estado del hub de runtime (juego conectado, pid) y feed de llamadas `runtime_*`. |
| **Ajustes** | Estado del puente (puerto, clientes, herramientas, journal), habilitar/deshabilitar el panel, copiar token. |

Los eventos llegan en ambas direcciones: el servidor emite actividad (incluidas las herramientas de archivos que no pasan por el editor) y el panel puede reaccionar (por ejemplo, al habilitar una extensión el catálogo se refresca y tu cliente MCP recibe `tools/list_changed`).

## Protocolo MCP moderno

### Versiones

Negociación automática en `initialize` (y `server/discover` para clientes stateless 2026): `2026-07-28`, `2025-11-25`, `2025-06-18`, `2025-03-26`, `2024-11-05`. Las capacidades anunciadas se adaptan a la versión del cliente (los Tasks/extensiones solo se anuncian donde la spec los define).

### Tasks (`io.modelcontextprotocol/tasks`)

Las herramientas largas declaran `execution.taskSupport: "optional"` (runtime_*, herramientas del editor). Con la opt-in del cliente (capacidad `tasks` en 2025-11-25 o `_meta` por petición en 2026), el servidor responde con:

```json
{"resultType": "task", "taskId": "…", "status": "working", "ttlMs": 3600000, "pollIntervalMs": 500}
```

y el cliente hace polling con `tasks/get`, recoge el resultado con `tasks/result`, entrega input en `input_required` con `tasks/update` y cancela con `tasks/cancel`. El estado también llega por `notifications/tasks`.

### Skills (`io.modelcontextprotocol/skills`)

El servidor expone **Agent Skills** (directorios con `SKILL.md`):

- **Builtin**: `godot-scene-workflow`, `godot-tiles-workflow`, `godot-debug-workflow`, `godot-runtime-testing`, `godot-extension-authoring`, `godot-project-setup`.
- **Proyecto**: `res://skills/<nombre>/SKILL.md` (compartidos con el equipo) y `res://.godot-mcp/skills/`.

```text
> skills/list          → manifiestos con uri, frontmatter y archivos
> resources/read {"uri": "skill://godot-tiles-workflow/SKILL.md"}
```

### Elicitation y `ask_user`

`ask_user(message, kind: confirm|text|choice, choices, target)` pone una pregunta al humano:

1. **Cliente MCP** — si declaró la capacidad `elicitation`, se envía `elicitation/create` (modo form) y se devuelve `{action, answer}`.
2. **Panel de Godot** — si el editor está conectado, el panel abre un diálogo con Aceptar/Rechazar/Cancelar; la respuesta vuelve por el puente (`panel.elicit`).
3. **MRTR** — en clientes stateless sin elicitation, se devuelve un `InputRequiredResult` (`resultType: input_required`, `inputRequests`, `requestState`): el cliente reintenta la llamada con el `requestState` y las respuestas (`inputResponses`) y la llamada se completa.

## Referencia del servidor

| Flag | Por defecto | Significado |
| --- | --- | --- |
| `--project` | cwd | Ruta del proyecto Godot (sube hasta el `project.godot` más cercano) |
| `--transport` | `stdio` | `stdio` \| `http` \| `all` |
| `--http-addr` | `127.0.0.1:8642` | Dirección de escucha HTTP (con `http`/`all`) |
| `--token` | — | Token bearer para HTTP (obligatorio para binds fuera de loopback) |
| `--read-only` | off | Desactiva todas las herramientas que modifican |
| `--version` | — | Imprime la versión y sale |

| Variable de entorno | Significado |
| --- | --- |
| `GODOT_BIN` | Binario de Godot para `get_godot_version` (por defecto `godot` en el `PATH`) |
| `GODOT_MCP_PROJECT` | Igual que `--project` |
| `GODOT_MCP_EDITOR_PORT` | Fija el puerto WebSocket del addon (banda por defecto: 6650–6669) |
| `GODOT_MCP_REGISTRY_DIR` | Sustituye el directorio del registro de la máquina |

## El catálogo de herramientas

Las herramientas se organizan por capa de visibilidad:

1. **Meta (4), archivos (8) y `ask_user`** — siempre visibles; los archivos funcionan **sin editor**.
2. **Editor (51) + historial (`mcp_undo`, `mcp_redo`, `mcp_history`)** — aparecen solas cuando el editor Godot está conectado.
3. **Grupos a demanda (192 herramientas en 21 grupos)** — invisibles hasta que el modelo (o tú) los activa con `discover_tools`: tiles nativos, grupos del motor, `panel` y `runtime`.

Los nombres en el cable usan `_`: el addon registra `tilemap.cell_set` y tu cliente ve `tilemap_cell_set`. La activación de un grupo emite `tools/list_changed`, así que los clientes que lo soportan actualizan su lista en vivo. `{"request": [], "reset": true}` desactiva todo.

```text
> discover_tools {"request": ["tileset"]}
```

### Herramientas meta (4) — siempre visibles

| Herramienta | Qué hace | Parámetros con tipos |
| --- | --- | --- |
| `search_tools` | Busca en el catálogo por palabra clave; devuelve herramientas con sus parámetros y grupo. | `query: string`**, `limit: integer` |
| `discover_tools` | Activa grupos a demanda por nombre o palabra clave (`{"request": ["tileset"]}`); sin `request` lista los grupos disponibles. | `request: array de string`, `activate: boolean`, `reset: boolean \| array` |
| `refresh_tools` | Re-detecta extensiones GDScript y packs en caliente (tras añadir/editar una suite). | — |
| `get_status` | Estado del puente: editor conectado, herramientas visibles/registradas, grupos y capacidades del protocolo. | — |

### Herramientas de archivos (8) — sin editor

| Herramienta | Qué hace | Parámetros con tipos |
| --- | --- | --- |
| `list_project_files` | Lista archivos del proyecto con filtro glob y límite. | `path: string`, `pattern: string`, `recursive: boolean` |
| `read_file` | Lee un archivo de texto del proyecto (con límites de tamaño). | `path: string`**, `line_start: integer`, `line_count: integer` |
| `write_file` | Escribe un archivo de texto (sandbox al proyecto; protege `project.godot`, `.godot`, `.git`). | `path: string`**, `content: string`** |
| `search_in_project` | Búsqueda de texto tipo grep con contexto. | `query: string`**, `pattern: string`, `is_regex: boolean`, `max_results: integer` |
| `detect_addons` | Reporta qué addons/suites de packs están instalados y qué grupos desbloquean. | — |
| `get_godot_version` | Versión de Godot detectada (binario o editor conectado). | — |
| `ask_user` | Pregunta al humano (elicitation / panel de Godot / MRTR). | `message: string`**, `kind: string`=confirm, `choices: array de string`, `default: cualquier valor`, `title: string`, `target: string`=auto, `description: string` |
| `get_status`… | Meta/status ya listado arriba; los archivos completan la capa sin editor. | — |

### Herramientas del editor (51) — con el editor conectado

| Herramienta | Qué hace | Parámetros con tipos |
| --- | --- | --- |
| `scene_get_tree` | Árbol de nodos de la escena abierta (nombre, clase, hijos). | — |
| `scene_open` | Abre una escena como pestaña activa. | `path: string`** |
| `scene_close` | Cierra la escena abierta (guarda antes si `save=true`). | `path: string`, `save: boolean` |
| `scene_save` | Guarda la escena abierta. | — |
| `scene_create` | Crea una escena nueva con un root del tipo dado. | `path: string`**, `root_type: string`=Node2D, `root_name: string`=Root |
| `scene_run` | Ejecuta el proyecto o la escena dada. | `path: string` |
| `scene_stop` | Detiene el juego en ejecución. | — |
| `scene_list` | Lista todas las escenas `.tscn` (cuál es main y cuáles están abiertas). | `dir: string`=res:// |
| `scene_instantiate` | Instancia un PackedScene en la escena abierta. | `scene_path: string`**, `parent: string`=., `name: string` |
| `scene_set_main_scene` | Fija la escena principal del proyecto. | `path: string`** |
| `scene_get_changes` | Escenas abiertas, cambios sin guardar y estado de ejecución. | — |
| `node_create` | Añade un nodo a la escena abierta (con propiedades iniciales). | `name: string`**, `type: string`**, `parent: string`=., `properties: object` |
| `node_delete` | Elimina un nodo por ruta (deshacible). | `path: string`** |
| `node_get_property` | Lee una propiedad de un nodo. | `path: string`**, `property: string`** |
| `node_set_property` | Escribe una propiedad (vectores/colores como dicts). | `path: string`**, `property: string`**, `value: cualquier valor`** |
| `node_list_properties` | Lista las propiedades serializables de un nodo. | `path: string`** |
| `node_call_method` | Llama a un método de un nodo con argumentos JSON. | `path: string`**, `method: string`**, `args: array` |
| `node_set_script` | Adjunta un script a un nodo. | `path: string`**, `script_path: string`** |
| `node_duplicate` | Duplica un nodo (con hijos, scripts y señales). | `path: string`**, `new_name: string`, `parent: string` |
| `node_rename` | Renombra un nodo (sanitiza y resuelve colisiones). | `path: string`**, `new_name: string`** |
| `node_reparent` | Mueve un nodo a otro padre (manteniendo la transformación global si se pide). | `path: string`**, `new_parent: string`**, `keep_global_transform: boolean` |
| `node_move_child` | Reordena un nodo entre sus hermanos. | `path: string`**, `index: integer`** |
| `node_list_signals` | Señales de un nodo y sus conexiones actuales. | `path: string`** |
| `node_connect_signal` | Conecta una señal a un método de otro nodo (persistente en la escena). | `path: string`**, `signal: string`**, `target: string`**, `method: string`**, `deferred: boolean` |
| `node_disconnect_signal` | Desconecta una conexión entre dos nodos. | `path: string`**, `signal: string`**, `target: string`**, `method: string`** |
| `script_create` | Crea un script `.gd` con la plantilla del tipo dado. | — |
| `script_read` | Lee un script con números de línea. | `path: string`**, `line_start: integer`, `line_count: integer` |
| `script_write` | Escribe un script (crea directorios si hacen falta). | `path: string`**, `content: string`** |
| `script_list` | Lista los scripts del proyecto. | `dir: string`=res:// |
| `script_run_snippet` | Ejecuta un fragmento GDScript en el editor (para verificación rápida). | `code: string`** |
| `editor_get_settings` | Lee ajustes del editor (accesibilidad, temas, rutas...). | — |
| `editor_set_setting` | Escribe un ajuste del editor. | — |
| `editor_screenshot` | Captura la vista 2D/3D actual como PNG base64. | `view: string`=2d, `output_path: string` |
| `editor_take_screenshot_file` | Captura y guarda la imagen en disco. | — |
| `editor_run_snippet` | Alias de ejecución rápida en el editor. | — |
| `editor_get_open_scenes` | Escenas abiertas en el editor. | — |
| `editor_focus_scene` | Enfoca una pestaña de escena. | — |
| `editor_execute_menu` | Ejecuta un comando de menú del editor por ruta. | — |
| `editor_get_layout` | Layout actual del editor (pantallas y docks). | — |
| `editor_version` | Versión del motor del editor conectado. | — |
| `project_get_setting` | Lee ajustes de `project.godot`. | `key: string`** |
| `project_set_setting` | Escribe ajustes del proyecto y persiste. | `key: string`**, `value: cualquier valor`** |
| `project_list_resources` | Lista recursos por tipo/filtro. | — |
| `project_get_autoloads` | Autoloads registrados. | — |
| `project_add_autoload` | Añade un autoload al proyecto. | `name: string`**, `path: string`** |
| `project_remove_autoload` | Quita un autoload. | `name: string`** |
| `project_get_input_map` | Lee el input map (acciones y eventos). | — |
| `project_add_input_action` | Añade una acción al input map. | `action: string`**, `event: object`** |
| `project_set_main_scene` | Fija `application/run/main_scene`. | — |
| `mcp_undo` | Deshace los últimos pasos del journal de ediciones del agente. | `steps: integer` |
| `mcp_redo` | Re-aplica los pasos deshechos. | `steps: integer` |
| `mcp_history` | Lista el journal con el cursor de undo/redo. | `limit: integer` |

Las mutaciones de nodos (`node_*`, `scene_instantiate`) van además por el **EditorUndoRedoManager** de Godot: Ctrl+Z las deshace como cualquier edición manual. Las que tocan disco quedan en el journal de archivos.

### Grupo `panel` (3) — a demanda

| Herramienta | Qué hace | Parámetros con tipos |
| --- | --- | --- |
| `panel_elicit` | Ruta interna de `ask_user` hacia el panel (diálogo con botones). | — |
| `panel_runtime_control` | Ejecuta/para el juego desde el editor (`run`, `run_scene`, `stop`). | — |
| `panel_server_info` | Estado del puente local: puerto, suites, journal, versión de Godot. | — |

## Deshacer/rehacer los cambios del agente

Dos capas que trabajan juntas:

1. **Journal de archivos (MCP)** — antes de cada llamada que modifica, se toman snapshots de los archivos candidatos (los `res://` presentes en los parámetros + escena abierta + `project.godot`); después se compara y solo se registran los archivos que cambiaron (before/after en `res://.godot-mcp/history/`). `mcp_undo` restaura los bytes anteriores y recarga las escenas abiertas; `mcp_redo` re-aplica. El journal persiste entre sesiones (límite de 100 entradas).
2. **Historial nativo de Godot** — las mutaciones de árbol de nodos se envuelven en acciones del `EditorUndoRedoManager`: Ctrl+Z en el editor deshace lo que el agente hizo, y el panel lo expone con botones dedicados.

## Tiles: TileSet, TileMapLayer y autotile

Los tres grupos nativos de tiles siguen en el core (`tileset` 35, `tilemap` 21, `autotile` 18 herramientas). La referencia completa de parámetros está en [docs/TOOL_REFERENCE.md](docs/TOOL_REFERENCE.md).

- **`tileset_*`** — edita el **recurso TileSet** (.tres) en disco: fuentes de atlas, tiles, alternativos, capas de física/navegación/oclusión/datos, animaciones y patrones.
- **`tilemap_*`** — dibuja sobre **nodos TileMapLayer** de la escena abierta: celdas concretas, rects, patrones, líneas, lectura de celdas.
- **`autotile_*`** — pinta con los **terrenos nativos de Godot** (terrain sets, peering bits) para que los bordes elijan el tile correcto automáticamente.

Para **Better Terrain** (categorías, decoración, peering por simetría) usa el pack [godot-mcp-extensions](https://github.com/reaver961025/godot-mcp-extensions) — sus 25 herramientas `better_terrain_*` se documentan en [docs/better_terrain_tools.md del pack](https://github.com/reaver961025/godot-mcp-extensions/blob/main/docs/better_terrain_tools.md).

## Grupos del motor (17 grupos, 101 herramientas) — a demanda

Herramientas del propio motor, sin addons de terceros. Se activan con `discover_tools` cuando el trabajo las necesita.

| Grupo | Herramientas | Contenido |
| --- | --- | --- |
| `animation` | 9 | Pistas, claves y librerías de AnimationPlayer. |
| `audio` | 7 | Buses, reproducción, playlists y AudioStreamPlayer de la escena. |
| `resources` | 6 | Creación/edición genérica de recursos (.tres) con tipos complejos. |
| `domain` | 10 | Constants globales del proyecto (game constants) y lectura de clases. |
| `environment` | 5 | WorldEnvironment, Environment y Sky de la escena abierta. |
| `shader` | 7 | Lectura/escritura de .gdshader, includes, uniforms y errores de compilación. |
| `shader_graph` | 8 | VisualShader: nodos, conexiones, constantes de nodo. |
| `navigation` | 4 | NavigationRegion/Agent: mapas, polígonos y agentes. |
| `translation` | 9 | CSV de traducciones, locales, dominios y extracción de cadenas. |
| `physics` | 9 | Propiedades de física de nodos y del proyecto, shapes y capas. |
| `uid` | 4 | Registro UID ⇄ ruta, reasignación y validación. |
| `utility` | 7 | Utilidades de editor: reload de scripts, limpiar instanciados huérfanos, etc. |
| `diff` | 4 | Diff de archivos/escenas y resumen de cambios. |
| `import` | 3 | Importación de assets y re-import headless. |
| `logs` | 4 | Lectura del output del editor y errores de script. |
| `debugger` | 2 | Errores/avisos del depurador del editor. |
| `engine` | 3 | Info del motor: features, benchmarks, capacitaciones de ClassDB. |

Los parámetros completos, herramienta por herramienta, están en [docs/TOOL_REFERENCE.md](docs/TOOL_REFERENCE.md).

## Grupo `runtime` — controlar el juego EN EJECUCIÓN (14) — a demanda

Controla el **juego corriendo** a través de un hub WebSocket al que el juego se conecta (banda 6670-6689, fija con `GODOT_MCP_RUNTIME_PORT`). Bootstrap: `runtime_install` una vez por proyecto, luego ejecuta el juego (F5 o `scene_run`). Con el juego arriba no hace falta el editor — el canal es juego ⇄ servidor. `runtime_freeze`/`runtime_step` permiten depurar fotograma a fotograma; `runtime_eval` compila en tiempo de ejecución, así que necesita builds de debug (las ejecuciones del editor lo son).

| Herramienta | Qué hace | Parámetros con tipos |
| --- | --- | --- |
| `runtime_install` / `runtime_uninstall` | Añade/quita el agente autoload del proyecto (via editor). | `runtime_install`: — · `runtime_uninstall`: — |
| `runtime_ping` | Versión, pid, escena actual, pausa y FPS del juego. | — |
| `runtime_get_tree` | Árbol de nodos del juego en ejecución. | `max_depth: integer`, `max_nodes: integer`, `from: string` |
| `runtime_get_node` | Propiedades de un nodo del juego. | `path: string`**, `properties: array de string` |
| `runtime_set_node` | Escribe propiedades en vivo. | `path: string`**, `property: string`**, `value: cualquier valor`** |
| `runtime_call_method` | Llama a un método del juego en ejecución. | `path: string`**, `method: string`**, `args: array` |
| `runtime_emit_signal` | Emite una señal con argumentos. | `path: string`**, `signal: string`**, `args: array` |
| `runtime_input` | Inyecta teclado/ratón/acciones. | `event: object`** |
| `runtime_freeze` / `runtime_unfreeze` / `runtime_step` | Pausa/reanuda/avanza un fotograma. | `runtime_freeze`: — · `runtime_unfreeze`: — · `runtime_step`: — |
| `runtime_screenshot` | Captura el viewport del juego como PNG. | `output_path: string` |
| `runtime_eval` | Ejecuta GDScript dentro del juego y devuelve el resultado. | `code: string`** |

## Extensiones GDScript y packs

Añadir herramientas no requiere tocar el servidor Go:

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

`refresh_tools` y las herramientas aparecen. El cargador descubre extensiones en:

- `res://addons/godot_mcp_extended/extensions/**` (builtin),
- `res://addons/*/mcp_extensions/**` (addons de extensión instalables — los del marketplace entran aquí),
- `res://mcp_extensions/**` (sueltas del proyecto).

y respeta el estado de habilitación por suite en `res://.godot-mcp/extensions.cfg` (el panel lo edita por ti). Guía completa de autoría en [docs/EXTENDING.md](docs/EXTENDING.md); plantillas y suites de terceros en [godot-mcp-extensions](https://github.com/reaver961025/godot-mcp-extensions).

## Flujo de trabajo típico

```text
Tú:       "Añade una plataforma StaticBody2D a la escena principal y hazla de 64px de alto."
Agente →  get_status()
          ← editor conectado, Godot 4.7.2
Agente →  scene_get_tree()                       ← encuentra el nodo padre
Agente →  node_create("Platform", "StaticBody2D", "World")
Agente →  node_set_property("World/Platform", "scale", "Vector2(1, 4)")
Agente →  scene_save()

Tú:       "Ahora pinta el suelo del nivel con hierba autotile."
Agente →  discover_tools {"request": ["tilemap", "autotile"]}
Agente →  autotile_paint_connect { "node": "World/Ground", ... }

Tú:       "Esto rompió la escena; vuelve atrás."
Agente →  mcp_undo {}                            ← journal de archivos
```

El patrón es siempre el mismo: `search_tools` encuentra la herramienta, `discover_tools` desbloquea el grupo si hace falta, y las herramientas de archivos funcionan incluso con el editor cerrado. Si el agente duda, `ask_user` te pregunta directamente (por elicitation o por un diálogo en el panel).

## Seguridad

- El bridge del editor escucha en `127.0.0.1` (banda 6650–6669) con **token por instancia** (256 bits) publicado solo en el registro local de la máquina; el hub de runtime (6670–6689) valida el mismo registro.
- Las herramientas de archivo están **sandboxeadas** al directorio del proyecto; `project.godot`, `.godot/` y `.git/` están protegidos contra escritura.
- HTTP fuera de loopback exige `--token` explícito.
- El journal y el token viven en el proyecto/registro local; nada sale de tu máquina.

## Solución de problemas

| Síntoma | Solución |
| --- | --- |
| `no running Godot editor found` | Abre el proyecto en Godot con el addon habilitado y llama `refresh_tools`. |
| El catálogo no tiene las suites de una extensión | Instálala desde el panel (**Catálogo**), comprueba `addons/mcp_ext_*/`, `detect_addons`, y que la suite no esté deshabilitada (`res://.godot-mcp/extensions.cfg` / panel). |
| `unknown tool` para una del grupo | Activa el grupo con `discover_tools` (la referencia apunta a qué grupo pertenece cada herramienta). |
| Las ediciones no aparecen en el journal | Solo las llamadas que tocan disco generan entradas; las mutaciones de nodos van por el historial nativo (Ctrl+Z o botones del panel). |
| `ask_user` devuelve `input_required` | Tu cliente no soporta elicitation ni el panel está conectado: responde reintento con `requestState` + `inputResponses` (MRTR) o abre el editor. |
| El panel no aparece | Revisa el ajuste de proyecto `godot_mcp_extended/panel_enabled` y que la pestaña **Godot MCP** esté visible en la barra del editor. |
| Headless / CI | Arranca con `GODOT_MCP_ALLOW_HEADLESS=1` para levantar el bridge dentro de un editor headless. |

## Desarrollo

```bash
go build ./... && go vet ./... && go test ./...
```

Los tests incluyen un simulador del protocolo editor (e2e). Estructura:

```text
cmd/godot-mcp-extended/   servidor MCP (stdio + HTTP streamable)
internal/mcp              tipos del protocolo (2024-11-05 → 2026-07-28)
internal/server           dispatcher: initialize, tools, resources, skills, tasks
internal/tasks            Tasks extension (ciclo working→terminal, TTL, input)
internal/skills           Skills extension (SKILL.md builtin + proyecto, skill://)
internal/clientio         canal servidor→cliente (elicitation)
internal/bridge           WebSocket hacia el editor + eventos del panel
internal/runtimehub       hub del juego en ejecución
internal/catalog          catálogo con grupos a demanda
addons/godot_mcp_extended/  addon: core, comandos, extensiones, panel, history
skills/                   skills builtin del servidor (SKILL.md)
```

## Licencia

MIT — ver [LICENSE](LICENSE). Aviso de terceros en [NOTICE.md](NOTICE.md). Las extensiones individuales para addons de terceros viven en [godot-mcp-extensions](https://github.com/reaver961025/godot-mcp-extensions) (MIT).

## Referencia completa

- [docs/TOOL_REFERENCE.md](docs/TOOL_REFERENCE.md) — parámetros con tipos de las 259 herramientas del core, herramienta por herramienta.
- [docs/EXTENDING.md](docs/EXTENDING.md) — escribir suites y packs (GDScript).
- [docs/PROTOCOL.md](docs/PROTOCOL.md) — protocolo del cable (Go ⇄ addon) y del canal MCP (tasks/skills/elicitation/MRTR).
- [docs/PANEL.md](docs/PANEL.md) — el panel del editor y sus eventos.
- [docs/clients.md](docs/clients.md) — configs para clientes MCP.
