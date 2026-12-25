# godot-mcp-extended

Servidor MCP (**Model Context Protocol**, revisión **2026-07-28**) para **Godot 4.7+**: conecta tu agente de código IA con el editor y con el proyecto — abre, inspecciona y edita escenas, nodos, scripts, recursos y ajustes; controla el juego **en ejecución**; y te pregunta directamente cuando necesita una decisión. Todo con un **panel dedicado del editor** (pestaña "Godot MCP", junto a 2D/3D), **undo/redo de las ediciones del agente**, extensibilidad en GDScript sin recompilar y un **marketplace de extensiones** integrado en el panel.

- **259 herramientas** en tres capas de visibilidad: **13** visibles siempre (funcionan con el editor cerrado), **57** más que aparecen solas al conectar el editor (70 sin activar nada) y **189 en 21 grupos a demanda** que se encienden con una sola llamada (`discover_tools`), para que la lista de herramientas siga siendo legible.
- **Cada herramienta documentada con sus parámetros y sus tipos**: las tablas de abajo y [docs/TOOL_REFERENCE.md](docs/TOOL_REFERENCE.md) reproducen los esquemas JSON tal como viajan en el cable.
- **Panel del editor**: feed en vivo del agente, log de comandos, gestor de extensiones, catálogo con instalación a un clic, historial con deshacer/rehacer, documentación de todas las herramientas, gestor de grupos y skills, monitor de runtime y ajustes.
- **Protocolo completo**: extensiones oficiales **Tasks** (`io.modelcontextprotocol/tasks`), **Skills** (`io.modelcontextprotocol/skills`) y **Elicitation** con tres rutas de pregunta (cliente, panel del editor y MRTR para clientes stateless).
- **Undo/redo de verdad**: journal de archivos para todo lo que toca disco (`mcp_undo`/`mcp_redo`/`mcp_history` desde el cliente, botones en el panel) más el historial nativo de Godot para el árbol de nodos (Ctrl+Z deshace las ediciones del agente).
- **Extensible sin tocar Go**: suelta una suite `.gd` o instala un pack en `addons/<addon>/mcp_extensions/` y sus herramientas aparecen en caliente. Cada extensión de [godot-mcp-extensions](https://github.com/reaver961025/godot-mcp-extensions) (Better Terrain, Dialogic, Nexus Quest Weaver) es un addon independiente con su propio release de GitHub, y el marketplace del panel la detecta, descarga, instala y actualiza.
- **Seguro por defecto**: el addon escucha en loopback con token por instancia; las herramientas de archivo están sandboxeadas al directorio del proyecto; `.git`, `.godot` y `project.godot` están protegidos contra escritura y borrado.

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

El **servidor Go** habla MCP con tu cliente IA y JSON-RPC 2.0 sobre WebSocket con el editor. El **addon** corre dentro del editor: ejecuta las herramientas en el hilo principal (tocan `EditorInterface`), registra cada llamada en el journal y alimenta el panel. Servidor y editor se notifican mutuamente: actividad del agente (con el nombre del cliente), snapshots de skills y grupos, estado del runtime y avisos de catálogo cambian en ambas direcciones en tiempo real.

Clientes soportados (configs listas para copiar en [docs/clients.md](docs/clients.md)): OpenCode, pi, Claude Desktop, Claude Code, Cursor, VS Code (GitHub Copilot), Zed, Cline, Windsurf, Continue y Gemini CLI.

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

En la barra de pestañas del editor aparece **Godot MCP** (junto a 2D/3D/Script): es el panel dedicado, descrito más abajo.

### 3. Las extensiones (opcional, una a una)

Las suites para addons de terceros (Better Terrain, Dialogic, Nexus Quest Weaver) no vienen builtin: cada una es un addon independiente que se instala por separado. La forma cómoda es el **marketplace del panel**: abre **Godot MCP → Catálogo → Actualizar catálogo** y pulsa Instalar en la extensión que quieras. El panel descarga el ZIP del release, lo extrae en `addons/` (con backup), recarga el catálogo en caliente y tus clientes MCP reciben `tools/list_changed`.

> Si tu red comparte IP (oficina, CI) y el catálogo devuelve `HTTP 403` —el límite anónimo de GitHub es de 60 peticiones/hora por IP— exporta `GODOT_MCP_GITHUB_TOKEN` con un token personal y el catálogo lo usará automáticamente; también vale ponerlo en `res://.godot-mcp/panel.cfg` bajo `[marketplace]` como `token = "…"`.

A mano, descarga el ZIP desde [godot-mcp-extensions/releases](https://github.com/reaver961025/godot-mcp-extensions/releases) y descomprímelo en la raíz del proyecto:

```bash
curl -L -o /tmp/better_terrain.zip \
  https://github.com/reaver961025/godot-mcp-extensions/releases/download/better_terrain-v1.0.0/better_terrain-1.0.0.zip
unzip /tmp/better_terrain.zip -d <tu-proyecto>
```

Comprueba con `detect_addons` qué suites quedaron instaladas y activa sus grupos con `discover_tools {"request": ["better_terrain"]}` (o la que sea).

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
{"editor_connected": true, "project_path": "...", "visible_tools": 70, "total_tools": 259, ...}
> refresh_tools()
```

Con el editor cerrado también funciona: las herramientas de archivos, meta y `ask_user` (vía tu cliente) no necesitan el editor.

## El panel "Godot MCP" (pestaña principal del editor)

La pestaña aparece junto a **2D/3D** y concentra todo el control del puente:

| Sub-pestaña | Contenido |
| --- | --- |
| **Actividad** | Feed en vivo de cada llamada del agente (hora, cliente, tool, duración, OK/ERROR) + dashboard de uso: top de herramientas, tasa de error, duración media y actividad por hora. |
| **Log** | Log persistente de comandos con filtro de texto y exportación a `user://godot_mcp/logs/`. |
| **Extensiones** | Suites instaladas (builtin + packs) con su estado; doble clic para habilitar/deshabilitar (persistente en `res://.godot-mcp/extensions.cfg`); instalación de packs por URL de ZIP o archivo local; recarga el catálogo y notifica a los clientes MCP. |
| **Catálogo** | Marketplace de extensiones: lista los releases de godot-mcp-extensions con versión instalada vs. disponible; botones por fila para Instalar / Actualizar / Desinstalar (doble clic = instalar/actualizar); descarga, extracción con backup y recarga en caliente del catálogo. |
| **Historial** | Journal de ediciones del agente con **Deshacer/Rehacer** por paso, acceso al undo/redo nativo del editor y botón de vaciado. |
| **Docs** | Documentación de comandos: todas las herramientas registradas con descripción, grupo, anotaciones y esquema JSON, con buscador y ejemplo copiable. |
| **Grupos/Skills** | Grupos a demanda con su estado de activación y el listado de **skills MCP** (builtin + proyecto) con su contenido. |
| **Runtime** | Botones Jugar/Parar/Escena actual, estado del hub de runtime (juego conectado, pid) y feed de llamadas `runtime_*`. |
| **Ajustes** | Estado del puente (puerto, clientes, herramientas, journal), habilitar/deshabilitar el panel y copiar token. |

Los eventos llegan en ambas direcciones: el servidor emite actividad (incluidas las herramientas de archivos, que no pasan por el editor) y el panel reacciona (al habilitar una extensión, el catálogo se refresca y tu cliente MCP recibe `tools/list_changed`).

### Tour en capturas (editor real Godot 4.7.2)

Las capturas siguientes salen de un editor **Godot 4.7.2** real con el addon activo; úsalas como tutorial visual de cada sub-pestaña.

**Vista general** — la pestaña **Godot MCP** aparece en la pantalla principal, junto a 2D/3D:

![Vista general del panel "Godot MCP" en Godot 4.7.2](docs/screenshots/00_editor.png)

**Actividad** — feed en vivo de cada llamada del agente (hora, cliente, tool, duración, OK/ERROR) más dashboard de uso: top de herramientas, tasa de error, duración media y actividad por hora:

![Sub-pestaña Actividad: feed en vivo y dashboard de uso](docs/screenshots/01_actividad.png)

**Log** — log persistente de comandos con filtro de texto y exportación a `user://godot_mcp/logs/`:

![Sub-pestaña Log: log persistente con filtro y exportación](docs/screenshots/02_log.png)

**Extensiones** — suites instaladas (builtin + packs) con su estado; doble clic para habilitar/deshabilitar; instalación de packs por URL de ZIP o archivo local:

![Sub-pestaña Extensiones: suites y packs instalados](docs/screenshots/03_extensiones.png)

**Catálogo** — el marketplace de extensiones: releases de godot-mcp-extensions con versión instalada vs. disponible y botones Instalar / Actualizar / Desinstalar por fila:

![Sub-pestaña Catálogo: marketplace de extensiones](docs/screenshots/04_catalogo.png)

**Historial** — journal de ediciones del agente con Deshacer/Rehacer por paso, acceso al undo/redo nativo del editor y botón de vaciado:

![Sub-pestaña Historial: journal con deshacer/rehacer](docs/screenshots/05_historial.png)

**Docs** — todas las herramientas registradas con descripción, grupo, anotaciones y esquema JSON, con buscador y ejemplo copiable:

![Sub-pestaña Docs: documentación de herramientas](docs/screenshots/06_docs.png)

**Grupos/Skills** — los 21 grupos a demanda con su estado de activación y el listado de skills MCP (builtin + proyecto) con su contenido:

![Sub-pestaña Grupos/Skills: grupos a demanda y skills](docs/screenshots/07_grupos_skills.png)

**Runtime** — botones Jugar/Parar/Escena actual, estado del hub de runtime (juego conectado, pid) y feed de llamadas `runtime_*`:

![Sub-pestaña Runtime: control del juego en ejecución](docs/screenshots/08_runtime.png)

**Ajustes** — estado del puente (puerto, clientes, herramientas, journal), habilitar/deshabilitar el panel y copiar token:

![Sub-pestaña Ajustes: estado del puente](docs/screenshots/09_ajustes.png)

## Protocolo MCP 2026-07-28

El servidor habla la revisión **2026-07-28** del protocolo y negocia la versión automáticamente en `initialize` (y en `server/discover` para clientes stateless), anunciando solo las capacidades que el cliente declara. El campo `protocol.latest_version` de `get_status` siempre te dice qué revisión está activa.

### Tasks (`io.modelcontextprotocol/tasks`)

Las herramientas largas (las del editor y las del grupo `runtime`) declaran `execution.taskSupport: "optional"`. Cuando el cliente opta (capacidad `tasks` en `initialize`, o `_meta` por petición), la respuesta llega como tarea:

```json
{"resultType": "task", "taskId": "…", "status": "working", "ttlMs": 3600000, "pollIntervalMs": 500}
```

y el cliente hace polling con `tasks/get`, recoge el resultado con `tasks/result`, entrega input en `input_required` con `tasks/update`, cancela con `tasks/cancel` y recibe cambios de estado por `notifications/tasks`.

### Skills (`io.modelcontextprotocol/skills`)

El servidor expone **Agent Skills** (directorios con `SKILL.md`):

- **Builtin**: `godot-scene-workflow`, `godot-tiles-workflow`, `godot-debug-workflow`, `godot-runtime-testing`, `godot-extension-authoring`, `godot-project-setup`.
- **Del proyecto**: `res://skills/<nombre>/SKILL.md` (compartidos con el equipo) y `res://.godot-mcp/skills/`.

```text
> skills/list          → manifiestos con uri, frontmatter y archivos
> resources/read {"uri": "skill://godot-tiles-workflow/SKILL.md"}
```

### Elicitation y `ask_user`

`ask_user` pone una pregunta al humano y recoge la respuesta como `{action, answer}`, con tres rutas por orden de preferencia:

1. **Cliente MCP** — si declaró la capacidad `elicitation`, se envía `elicitation/create` (modo form).
2. **Panel de Godot** — si el editor está conectado, el panel abre un diálogo con Aceptar/Rechazar/Cancelar y la respuesta vuelve por el puente.
3. **MRTR** — en clientes stateless sin elicitation se devuelve un `InputRequiredResult` (`resultType: "input_required"`, `inputRequests`, `requestState`): el cliente reintenta la llamada con `requestState` + `inputResponses` y la llamada se completa.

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
| `GODOT_MCP_RUNTIME_PORT` | Fija el puerto del hub de runtime (banda por defecto: 6670–6689) |
| `GODOT_MCP_REGISTRY_DIR` | Sustituye el directorio del registro de la máquina |
| `GODOT_MCP_ALLOW_HEADLESS` | `=1` levanta el bridge dentro de un editor headless (CI) |

## El catálogo de herramientas

Las herramientas se organizan en **tres capas de visibilidad**:

| Capa | Cuántas | Cuándo se ven |
| --- | --- | --- |
| Meta, archivos y `ask_user` | 13 | Siempre (las de archivos funcionan **sin editor**) |
| Capa del editor | 57 | Cuando el editor Godot está conectado |
| Grupos a demanda | 189 en 21 grupos | Solo tras activar el grupo con `discover_tools` |

Reglas del cable:

- **Nombres**: el addon registra `tilemap.cell_set` y tu cliente ve `tilemap_cell_set` (el punto se convierte en guion bajo).
- **Activación**: encender un grupo emite `tools/list_changed`, así que los clientes que lo soportan refrescan su lista en vivo. `{"request": [], "reset": true}` desactiva todo.
- **Alias retrocompatibles**: los nombres antiguos de abajo siguen respondiendo (no aparecen en el catálogo) para no romper prompts existentes.

| Alias oculto | Resuelve a |
| --- | --- |
| `editor_get_setting` | `project_get_setting` |
| `editor_set_setting` | `project_set_setting` |
| `editor_list_autoloads` | `project_list_autoloads` |
| `editor_add_autoload` | `project_add_autoload` |
| `editor_remove_autoload` | `project_remove_autoload` |
| `project_read_export_presets` | `engine_presets` |
| `debugger_video_memory` | `debugger_performance` |

El patrón de uso es siempre el mismo: `search_tools` encuentra la herramienta (y te dice su grupo), `discover_tools` la desbloquea si hace falta, y `get_status` te da el estado global.

### Herramientas meta (4) — siempre visibles

Cuatro herramientas de introspección del propio catálogo: buscan, activan grupos, refrescan y reportan estado.

| Herramienta | Qué hace | Parámetros |
| --- | --- | --- |
| `search_tools` `[lectura]` | Busca en el catálogo de herramientas por palabras clave; devuelve nombres clasificados con sus parámetros obligatorios y su grupo. | **query**: string<br>limit: integer |
| `discover_tools` `[idempotente]` | Activa grupos a demanda por nombre o palabra clave, o lista los grupos disponibles; los grupos activos aparecen en `tools/list` y sus herramientas se vuelven llamables. | activate: boolean<br>request: array de string<br>reset: boolean \| array de string |
| `refresh_tools` `[idempotente]` | Vuelve a tirar del catálogo de herramientas desde el addon del editor (tras añadir o recargar en caliente una extensión GDScript, sin reiniciar el servidor). | — sin parámetros |
| `get_status` `[lectura]` | Estado del puente: editor conectado, herramientas visibles/registradas, grupos activos, ruta del proyecto y capacidades del protocolo. | — sin parámetros |

### Herramientas de archivos (8) — sin editor

Leen y escriben el proyecto directamente desde el servidor: funcionan con el editor cerrado y son la base de cualquier flujo (ver códigos, buscar, escribir scripts y shaders). Todas están sandboxeadas al directorio del proyecto.

| Herramienta | Qué hace | Parámetros |
| --- | --- | --- |
| `list_project_files` `[lectura]` | Lista archivos y directorios bajo una ruta del proyecto (`res://` por defecto), con filtro glob opcional sobre los nombres. | path: string<br>pattern: string<br>recursive: boolean |
| `read_file` `[lectura]` | Lee un archivo de texto del proyecto (scripts, escenas, recursos, configs), paginado con `line_start`/`line_count`. | **path**: string<br>line_count: integer<br>line_start: integer |
| `write_file` `[idempotente]` | Escribe (crea o sobrescribe) un archivo de texto del proyecto; crea los directorios padre que falten. Pensado para scripts, shaders y configs. | **path**: string<br>**content**: string |
| `delete_file` `[destructiva]` | Borra un archivo del proyecto (scripts, escenas, recursos); las rutas protegidas (`.git`, `.godot`, `project.godot`) se rechazan. | **path**: string |
| `search_in_project` `[lectura]` | Búsqueda regex o literal en los archivos de texto del proyecto; salta `.git`, `.godot` y los binarios. | **query**: string<br>is_regex: boolean<br>max_results: integer<br>pattern: string |
| `read_project_config` `[lectura]` | Lee el archivo `project.godot` con sus secciones (autoloads, display, capas de física, plugins del editor...). | — sin parámetros |
| `detect_addons` `[lectura]` | Informa de qué suites de extensión hay instaladas (Better Terrain, Dialogic, Nexus Quest Weaver y packs propios en `addons/*/mcp_extensions`) y qué grupos desbloquean cada una. | — sin parámetros |
| `get_godot_version` `[lectura]` | Versión del binario de Godot que usará el servidor (`GODOT_BIN` o el `PATH`), o del editor conectado si no hay binario configurado. | — sin parámetros |

### `ask_user` (1) — preguntar al humano

La ruta corta para que el agente te pregunte: elicitation de tu cliente, diálogo del panel o MRTR (véase [Protocolo](#protocolo-mcp-2026-07-28)).

| Herramienta | Qué hace | Parámetros |
| --- | --- | --- |
| `ask_user` `[idempotente]` | Pregunta al humano por elicitation del cliente MCP (modo form) o por el panel de Godot; devuelve `{action, answer}`. Úsala antes de acciones destructivas o para decisiones que faltan. | **message**: string<br>choices: array de string<br>default: cualquier valor<br>description: string<br>kind: string (confirm \| text \| choice) = "confirm"<br>target: string (auto \| client \| editor) = "auto"<br>title: string |

### Capa del editor (57) — visibles al conectar el editor

Estas herramientas operan dentro del editor abierto. Las que tocan la escena la marcan como sin guardar (persiste con `scene_save`); las mutaciones del árbol de nodos también quedan en el historial nativo (Ctrl+Z). Las de archivos y meta de arriba no dependen del editor.


#### Escenas (11)

| Herramienta | Qué hace | Parámetros |
| --- | --- | --- |
| `scene_get_tree` `[lectura]` | Devuelve el árbol de nodos de la escena abierta (nombre, clase, hijos). | — sin parámetros |
| `scene_open` | Abre una escena en el editor como pestaña activa. | **path**: string |
| `scene_close` | Cierra la pestaña de la escena activa (o la dada); con `save=true` (por defecto) guarda antes los cambios, con `save=false` los descarta. | path: string<br>save: boolean = true |
| `scene_save` `[idempotente]` | Guarda la escena abierta. | — sin parámetros |
| `scene_create` | Crea una escena nueva con un nodo raíz del tipo dado. | **path**: string<br>root_type: string = "Node2D"<br>root_name: string = "Root" |
| `scene_run` | Ejecuta la escena actual (o la dada) en el editor. | path: string |
| `scene_stop` `[idempotente]` | Detiene el juego en ejecución. | — sin parámetros |
| `scene_list` `[lectura]` | Lista todas las escenas `.tscn` del proyecto: cuál es la principal y cuáles están abiertas. | dir: string = "res://" |
| `scene_instantiate` | Instancia un PackedScene dentro de la escena abierta. | **scene_path**: string<br>parent: string = "."<br>name: string |
| `scene_set_main_scene` | Fija la escena principal del proyecto (`application/run/main_scene`). | **path**: string |
| `scene_get_changes` `[lectura]` | Escenas abiertas, cambios sin guardar y estado de ejecución. | — sin parámetros |

#### Nodos (14)

| Herramienta | Qué hace | Parámetros |
| --- | --- | --- |
| `node_create` | Añade un nodo a la escena abierta bajo un padre (la raíz por defecto). | **name**: string<br>**type**: string<br>parent: string = "."<br>properties: object |
| `node_delete` `[destructiva]` | Elimina un nodo de la escena abierta por su ruta. | **path**: string |
| `node_get_property` `[lectura]` | Lee una propiedad de un nodo de la escena abierta. | **path**: string<br>**property**: string |
| `node_set_property` | Escribe una propiedad de un nodo de la escena abierta. | **path**: string<br>**property**: string<br>**value**: cualquier valor |
| `node_list_properties` `[lectura]` | Lista las propiedades de un nodo (con su valor actual cuando es serializable). | **path**: string |
| `node_call_method` | Llama a un método de un nodo con argumentos JSON. | **path**: string<br>**method**: string<br>args: array = [] |
| `node_set_script` | Adjunta un script a un nodo. | **path**: string<br>**script_path**: string |
| `node_duplicate` | Duplica un nodo (con hijos, scripts y señales) bajo el mismo u otro padre. | **path**: string<br>new_name: string<br>parent: string |
| `node_rename` | Renombra un nodo (sanitiza caracteres no válidos y resuelve colisiones con sufijo numérico). | **path**: string<br>**new_name**: string |
| `node_reparent` | Mueve un nodo a otro padre, opcionalmente conservando la transformación global. | **path**: string<br>**new_parent**: string<br>keep_global_transform: boolean = true |
| `node_move_child` | Reordena un nodo entre sus hermanos (índice de hermano). | **path**: string<br>**index**: integer |
| `node_list_signals` `[lectura]` | Lista las señales de un nodo y sus conexiones actuales. | **path**: string |
| `node_connect_signal` | Conecta una señal de un nodo al método de otro nodo (queda guardada con la escena). | **path**: string<br>**signal**: string<br>**target**: string<br>**method**: string<br>deferred: boolean = false |
| `node_disconnect_signal` | Desconecta una conexión de señal entre dos nodos. | **path**: string<br>**signal**: string<br>**target**: string<br>**method**: string |

#### Scripts (5)

| Herramienta | Qué hace | Parámetros |
| --- | --- | --- |
| `script_read` `[lectura]` | Lee un archivo GDScript con números de línea (paginado). | **path**: string<br>line_start: integer = 1<br>line_count: integer = 400 |
| `script_write` | Escribe un archivo GDScript (crea o sobrescribe). | **path**: string<br>**content**: string |
| `script_check` `[lectura]` | Valida un archivo GDScript: lo parsea y reporta errores con número de línea. | **path**: string |
| `script_list` `[lectura]` | Lista los archivos GDScript bajo un directorio. | dir: string = "res://" |
| `script_run_snippet` | Ejecuta una expresión GDScript corta en el contexto del editor (con binding de `EditorInterface`); para consultas rápidas, no trabajo pesado. | **code**: string |

#### Editor (10)

| Herramienta | Qué hace | Parámetros |
| --- | --- | --- |
| `editor_get_info` `[lectura]` | Versión de Godot, ruta del proyecto, estado de ejecución y escena abierta. | — sin parámetros |
| `editor_refresh_filesystem` `[idempotente]` | Fuerza un reescaneo del sistema de archivos del editor (tras añadir archivos externamente). | — sin parámetros |
| `editor_screenshot` `[lectura]` | Captura el viewport del editor como PNG en base64; `view` elige la pantalla 2D o 3D antes de capturar (y puede guardar el PNG en `output_path`). | view: string (2d \| 3d) = "2d"<br>output_path: string |
| `editor_get_class_info` `[lectura]` | Introspección de ClassDB: métodos, propiedades y señales de una clase. | **class_name**: string |
| `editor_undo` | Deshace la última acción del historial de undo del editor (acciones de la UI; las ediciones MCP directas van por el journal de archivos). | — sin parámetros |
| `editor_redo` | Rehace la última acción deshecha del editor. | — sin parámetros |
| `editor_save_all` `[idempotente]` | Guarda todas las escenas abiertas. | — sin parámetros |
| `editor_get_selection` `[lectura]` | Nodos seleccionados actualmente en el editor. | — sin parámetros |
| `editor_set_selection` | Selecciona nodos en el editor (reemplaza la selección actual). | **nodes**: array de string |
| `editor_reload_scene` `[destructiva]` | Recarga la escena abierta desde disco, descartando los cambios sin guardar. | — sin parámetros |

#### Proyecto (9)

| Herramienta | Qué hace | Parámetros |
| --- | --- | --- |
| `project_get_setting` `[lectura]` | Lee un ajuste del proyecto (ProjectSettings). | **key**: string |
| `project_set_setting` | Escribe un ajuste del proyecto y guarda `project.godot`; los strings se parsean con `str_to_var` (p. ej. `Vector2(10, 5)` o `"hello"`). | **key**: string<br>**value**: cualquier valor |
| `project_list_autoloads` `[lectura]` | Lista los singletons autoload del proyecto. | — sin parámetros |
| `project_add_autoload` | Registra un singleton autoload. | **name**: string<br>**path**: string |
| `project_remove_autoload` `[destructiva]` | Quita un singleton autoload. | **name**: string |
| `project_get_input_map` `[lectura]` | Lista el input map del proyecto: acciones, deadzones y eventos enlazados. | — sin parámetros |
| `project_add_input_action` | Añade una acción de input (o enlaza un evento extra a una existente) y guarda `project.godot`; tipo de evento: `key`, `mouse`, `joypad_button` o `joypad_motion`. | **action**: string<br>**event**: object |
| `project_remove_input_action` `[destructiva]` | Quita una acción de input del input map del proyecto. | **action**: string |
| `project_find_missing_resources` `[lectura]` | Escanea `.tscn`/`.tres`/`.gd` buscando referencias `res://` que apunten a archivos inexistentes. | dir: string = "res://" |

#### Historial MCP (3)

| Herramienta | Qué hace | Parámetros |
| --- | --- | --- |
| `mcp_undo` | Deshace las últimas ediciones del agente registradas en el journal de archivos de MCP (restaura los bytes afectados y recarga las escenas abiertas). | steps: integer = 1 |
| `mcp_redo` | Re-aplica el paso deshecho más reciente del journal de MCP. | steps: integer = 1 |
| `mcp_history` `[lectura]` | Lista el journal de ediciones de MCP (una entrada por llamada del agente que toca disco) con el cursor de undo/redo. | limit: integer = 30 |

#### Panel del editor (3)

| Herramienta | Qué hace | Parámetros |
| --- | --- | --- |
| `panel_elicit` | Ruta interna de `ask_user` hacia el panel del editor: muestra la pregunta en un diálogo y espera al humano (la usa `ask_user` con `target=editor`). | **message**: string<br>kind: string (confirm \| text \| choice) = "confirm"<br>choices: array de string<br>default: cualquier valor<br>title: string |
| `panel_runtime_control` | Ejecuta o detiene el juego desde el editor (los mismos botones que expone el panel); para pausar o avanzar un juego en ejecución usa `runtime_freeze`/`runtime_step`. | **action**: string (run \| run_scene \| stop)<br>path: string |
| `panel_server_info` `[lectura]` | Estado del puente del lado del editor: puerto, uptime, suites de extensión, tamaño del journal y versión de Godot. | — sin parámetros |

#### Agente de runtime (2)

| Herramienta | Qué hace | Parámetros |
| --- | --- | --- |
| `runtime_agent_install` `[idempotente]` | Añade el autoload GodotMCPRuntime al proyecto para que cada ejecución del juego se conecte al hub de runtime (surte efecto en la siguiente ejecución, F5 o `scene_run`). | — sin parámetros |
| `runtime_agent_uninstall` `[destructiva]` | Quita el autoload GodotMCPRuntime del proyecto. | — sin parámetros |

### Grupos a demanda (21 grupos · 189 herramientas)

Invisibles hasta que las necesitas: activa el grupo con `discover_tools` (por nombre o palabra clave) y su emisión `tools/list_changed` avisa a los clientes compatibles. Desactiva todo con `{"request": [], "reset": true}`. Cada grupo lista sus palabras clave de activación.


#### Grupo `tileset` — el recurso TileSet en disco (35 herramientas)

Edita el recurso TileSet (.tres/.res): fuentes atlas, tiles y alternativos, capas de física/oclusión/navegación/datos custom, animaciones y patrones. Los cambios se guardan en el recurso salvo `save=false`.

Activación: `discover_tools {"request": ["tileset"]}` — palabras clave: `tileset`, `atlas`, `source`, `tile`, `alternative`, `physics`, `collision`, `navigation`, `custom data`, `pattern`.

| Herramienta | Qué hace | Parámetros |
| --- | --- | --- |
| `tileset_list` `[lectura]` | Lista recursos TileSet (.tres/.res) bajo un directorio: tamaño de tile y número de fuentes, tiles, capas de física y terrain sets. | **path**: string<br>dir: string = "res://" |
| `tileset_read` `[lectura]` | Lee un TileSet: forma y layout, cada fuente atlas con sus tiles, capas de física/oclusión/navegación/datos custom, terrain sets y número de patrones. | **path**: string |
| `tileset_create` | Crea un archivo TileSet nuevo, opcionalmente con una primera fuente atlas (y un tile por región del atlas cuando `create_tiles=true`); falla si el archivo ya existe. | **path**: string<br>tile_size: cualquier valor<br>tile_shape: cualquier valor<br>tile_layout: cualquier valor<br>tile_offset_axis: cualquier valor<br>texture: string<br>region_size: cualquier valor<br>margins: cualquier valor<br>separation: cualquier valor<br>source_id: integer<br>create_tiles: boolean = false |
| `tileset_update` | Escribe propiedades de nivel superior del TileSet (tile_size, tile_shape, tile_layout, tile_offset_axis, uv_clipping, resource_name); las rechazadas se listan en `failed`. | **path**: string<br>**properties**: object<br>save: boolean = true |
| `tileset_duplicate` | Copia un archivo TileSet tal cual está en disco a una ruta nueva. | **path**: string<br>**new_path**: string |
| `tileset_delete` `[destructiva]` | Borra un archivo TileSet del proyecto. | **path**: string |
| `tileset_source_add` | Añade una fuente atlas (una textura cortada en regiones de tile) a un TileSet. | **path**: string<br>**texture**: string<br>save: boolean = true<br>region_size: cualquier valor<br>margins: cualquier valor<br>separation: cualquier valor<br>use_texture_padding: boolean = true<br>source_id: integer<br>create_tiles: boolean = false |
| `tileset_source_read` `[lectura]` | Lee una fuente atlas: textura, márgenes, separación, tamaño de región, tamaño de rejilla y sus tiles. | **path**: string<br>**source_id**: integer<br>x: integer<br>y: integer<br>alt_id: integer = 0 |
| `tileset_source_update` | Cambia la textura, el tamaño de región, márgenes, separación, padding o el id de una fuente; con `clear_outside=true` elimina los tiles que dejarían de caber (Godot los descarta al recargar el archivo). | **path**: string<br>**source_id**: integer<br>save: boolean = true<br>x: integer<br>y: integer<br>alt_id: integer = 0<br>texture: string<br>region_size: cualquier valor<br>margins: cualquier valor<br>separation: cualquier valor<br>use_texture_padding: boolean<br>new_id: integer<br>clear_outside: boolean = false |
| `tileset_source_remove` `[destructiva]` | Quita una fuente y todos sus tiles de un TileSet. | **path**: string<br>**source_id**: integer<br>save: boolean = true<br>x: integer<br>y: integer<br>alt_id: integer = 0 |
| `tileset_tiles_list` `[lectura]` | Lista los tiles de una fuente atlas: coords de atlas, tamaño en celdas e ids de alternativos; úsalo para elegir tiles antes de pintar. | **path**: string<br>**source_id**: integer<br>x: integer<br>y: integer<br>alt_id: integer = 0 |
| `tileset_tile_create` | Crea un tile en una fuente atlas en las coords dadas (su celda superior izquierda), opcionalmente ocupando w x h celdas. | **path**: string<br>**source_id**: integer<br>save: boolean = true<br>x: integer<br>y: integer<br>alt_id: integer = 0<br>w: integer = 1<br>h: integer = 1 |
| `tileset_tile_create_region` | Crea un tile en cada celda libre de un rect del atlas (w x h celdas desde x, y). | **path**: string<br>**source_id**: integer<br>save: boolean = true<br>x: integer<br>y: integer<br>alt_id: integer = 0<br>w: integer<br>h: integer |
| `tileset_tile_remove` `[destructiva]` | Quita un tile y sus alternativos de una fuente atlas. | **path**: string<br>**source_id**: integer<br>save: boolean = true<br>x: integer<br>y: integer<br>alt_id: integer = 0 |
| `tileset_tile_move` | Mueve un tile a otras coords de atlas, opcionalmente cambiando su tamaño en celdas. | **path**: string<br>**source_id**: integer<br>**new_x**: integer<br>**new_y**: integer<br>save: boolean = true<br>x: integer<br>y: integer<br>alt_id: integer = 0<br>w: integer<br>h: integer |
| `tileset_tile_read` `[lectura]` | Lee todo sobre un tile: flags de renderizado, animación, polígonos de colisión, navegación, oclusores, datos custom y su asignación de terreno con peering bits. | **path**: string<br>**source_id**: integer<br>x: integer<br>y: integer<br>alt_id: integer = 0 |
| `tileset_tile_update` | Escribe propiedades de renderizado de un tile o de un alternativo: flip_h, flip_v, transpose, modulate, z_index, y_sort_origin, probability, texture_origin, material (ruta de recurso). | **path**: string<br>**source_id**: integer<br>**properties**: object<br>save: boolean = true<br>x: integer<br>y: integer<br>alt_id: integer = 0 |
| `tileset_tile_set_animation` | Anima un tile: fotogramas repartidos por el atlas (columns, frames_count, separation), duraciones de fotograma, velocidad y modo; `frames_count=0` quita la animación. | **path**: string<br>**source_id**: integer<br>**frames_count**: integer<br>save: boolean = true<br>x: integer<br>y: integer<br>alt_id: integer = 0<br>columns: integer = 0<br>frame_durations: array<br>speed: number<br>mode: cualquier valor<br>separation: cualquier valor |
| `tileset_tile_add_alternative` | Crea un tile alternativo (variante de un tile: volteado, teñido, con otra colisión...) y devuelve su id. | **path**: string<br>**source_id**: integer<br>save: boolean = true<br>x: integer<br>y: integer<br>alt_id: integer<br>flip_h: boolean = false<br>flip_v: boolean = false<br>transpose: boolean = false<br>properties: object |
| `tileset_tile_remove_alternative` `[destructiva]` | Quita un tile alternativo por id (el tile base, id 0, no se puede quitar). | **path**: string<br>**source_id**: integer<br>**alt_id**: integer = 0<br>save: boolean = true<br>x: integer<br>y: integer |
| `tileset_tile_set_alternative_id` | Cambia el id de un tile alternativo. | **path**: string<br>**source_id**: integer<br>**alt_id**: integer = 0<br>**new_id**: integer<br>save: boolean = true<br>x: integer<br>y: integer |
| `tileset_layer_add` | Añade una capa al TileSet; kind: physics (collision_layer, collision_mask, priority, physics_material), occlusion (light_mask, sdf_collision), navigation (bitmask de layers) o custom_data (name, type). | **path**: string<br>**kind**: string<br>save: boolean = true<br>position: integer<br>collision_layer: integer<br>collision_mask: integer<br>priority: number<br>physics_material: string<br>light_mask: integer<br>sdf_collision: boolean<br>layers: integer<br>name: string<br>type: cualquier valor |
| `tileset_layer_update` | Actualiza una capa del TileSet con los mismos parámetros que `layer_add` para su kind; devuelve las propiedades aplicadas. | **path**: string<br>**kind**: string<br>**layer**: integer<br>save: boolean = true<br>collision_layer: integer<br>collision_mask: integer<br>priority: number<br>physics_material: string<br>light_mask: integer<br>sdf_collision: boolean<br>layers: integer<br>name: string<br>type: cualquier valor |
| `tileset_layer_remove` `[destructiva]` | Quita una capa del TileSet por kind e índice (los datos de tile de esa capa se pierden). | **path**: string<br>**kind**: string<br>**layer**: integer<br>save: boolean = true |
| `tileset_layer_move` | Reordena una capa (de un kind) a otro índice. | **path**: string<br>**kind**: string<br>**layer**: integer<br>**to**: integer<br>save: boolean = true |
| `tileset_tile_set_collision` | Sustituye todos los polígonos de colisión de un tile en una capa de física; `polygons`: una lista de puntos `[x, y]` en píxeles (o `{points, one_way, one_way_margin}`) por polígono; lista vacía quita la colisión. | **path**: string<br>**source_id**: integer<br>**layer**: integer<br>**polygons**: array<br>save: boolean = true<br>x: integer<br>y: integer<br>alt_id: integer = 0 |
| `tileset_tile_add_collision` | Añade un polígono de colisión a un tile en una capa de física. | **path**: string<br>**source_id**: integer<br>**layer**: integer<br>**points**: array<br>save: boolean = true<br>x: integer<br>y: integer<br>alt_id: integer = 0<br>one_way: boolean = false<br>one_way_margin: number = 1.0 |
| `tileset_tile_remove_collision` | Quita un polígono de colisión (`polygon_index`) o todos de un tile en una capa de física. | **path**: string<br>**source_id**: integer<br>**layer**: integer<br>save: boolean = true<br>x: integer<br>y: integer<br>alt_id: integer = 0<br>polygon_index: integer |
| `tileset_tile_set_navigation` | Fija el polígono de navegación de un tile en una capa de navegación desde outlines (cada una una lista de puntos `[x, y]` en píxeles); lista vacía lo quita. | **path**: string<br>**source_id**: integer<br>**layer**: integer<br>**outlines**: array<br>save: boolean = true<br>x: integer<br>y: integer<br>alt_id: integer = 0 |
| `tileset_tile_set_occluder` | Fija el polígono oclusor de luz de un tile en una capa de oclusión desde puntos `[x, y]` en píxeles; lista vacía lo quita. | **path**: string<br>**source_id**: integer<br>**layer**: integer<br>**points**: array<br>save: boolean = true<br>x: integer<br>y: integer<br>alt_id: integer = 0<br>cull_mode: integer = 0 |
| `tileset_tile_set_custom_data` | Escribe un dato custom de un tile; `layer` es el nombre o índice de la capa de datos y el valor debe cumplir el tipo de la capa. | **path**: string<br>**source_id**: integer<br>**layer**: cualquier valor<br>**value**: cualquier valor<br>save: boolean = true<br>x: integer<br>y: integer<br>alt_id: integer = 0 |
| `tileset_tile_clear_custom_data` | Resetea un dato custom de un tile al valor por defecto de su capa (Godot mantiene el slot; es lo más cercano a un borrado que ofrece el motor). | **path**: string<br>**source_id**: integer<br>**layer**: cualquier valor<br>save: boolean = true<br>x: integer<br>y: integer<br>alt_id: integer = 0 |
| `tileset_patterns_list` `[lectura]` | Lista los patrones guardados en un TileSet (grupos de tiles que la paleta coloca de una vez). | **path**: string |
| `tileset_pattern_add` | Guarda un patrón en un TileSet: `cells = [{x, y, source_id, atlas_x, atlas_y, alternative}]`. | **path**: string<br>**cells**: array<br>save: boolean = true<br>index: integer |
| `tileset_pattern_remove` `[destructiva]` | Quita un patrón de un TileSet por índice. | **path**: string<br>**index**: integer<br>save: boolean = true |

#### Grupo `tilemap` — dibujo normal de celdas sobre TileMapLayer (21 herramientas)

Dibuja sobre nodos TileMapLayer: celdas concretas, rects, líneas, patrones, sustituciones y borrado. Las herramientas marcadas con «escena abierta» operan en la escena del editor y la dejan sin guardar (persiste con `scene_save`); `tilemap_list`, `tilemap_read` y `tilemap_stats` leen de los archivos guardados.

Activación: `discover_tools {"request": ["tilemap"]}` — palabras clave: `tilemap`, `tilemaplayer`, `layer`, `cells`, `paint`, `draw`, `erase`, `fill`, `pattern`.

| Herramienta | Qué hace | Parámetros |
| --- | --- | --- |
| `tilemap_list` `[lectura]` | Lista todos los nodos TileMapLayer de las escenas guardadas (o de una escena) con su TileSet y número de celdas. | scene: string |
| `tilemap_read` `[lectura]` | Lee las celdas de un TileMapLayer directamente del archivo de escena guardado: x, y, source_id, atlas_x, atlas_y y alternative por celda. | **scene**: string<br>**node**: string<br>rect: object<br>limit: integer = 5000 |
| `tilemap_stats` `[lectura]` | Por escena: cuántas celdas usan sus nodos TileMapLayer. | scene: string |
| `tilemap_layers_list` `[lectura]` | Lista los nodos TileMapLayer de la escena abierta. | — sin parámetros |
| `tilemap_layer_read` `[lectura]` | Lee un TileMapLayer: su TileSet, flags de visibilidad y renderizado, número de celdas, rect usado y celdas por fuente. | **node**: string |
| `tilemap_layer_create` | Añade un TileMapLayer a la escena abierta. | **name**: string<br>parent: string = "."<br>tile_set: string<br>properties: object |
| `tilemap_layer_update` | Cambia un TileMapLayer: le asigna su TileSet y/o escribe propiedades (position, modulate, z_index, enabled, y_sort_enabled, rendering_quadrant_size...). | **node**: string<br>tile_set: string<br>properties: object |
| `tilemap_layer_duplicate` | Duplica un TileMapLayer con sus celdas y nodos hijos. | **node**: string<br>new_name: string<br>parent: string<br>position: array de number |
| `tilemap_layer_delete` `[destructiva]` | Elimina un TileMapLayer de la escena abierta (sus celdas se pierden). | **node**: string |
| `tilemap_cell_get` `[lectura]` | Lee una celda: qué tile contiene (fuente, coords de atlas, alternativa) o `empty: true`. | **node**: string<br>x: integer<br>y: integer<br>coords: array de integer |
| `tilemap_cells_read` `[lectura]` | Lista las celdas usadas de un TileMapLayer (opcionalmente dentro de un rect o de una fuente), con los datos de cada tile. | **node**: string<br>rect: object<br>source_id: integer<br>limit: integer = 5000 |
| `tilemap_cell_set` | Pinta una celda con un tile. | **node**: string<br>**source_id**: integer<br>**atlas_x**: integer<br>**atlas_y**: integer<br>x: integer<br>y: integer<br>coords: array de integer<br>alternative: integer = 0 |
| `tilemap_cells_set` | Pinta muchas celdas a la vez (`cells = [{x, y, source_id, atlas_x, atlas_y, alternative}]`); si una entrada es inválida no se pinta nada. | **node**: string<br>**cells**: array de object |
| `tilemap_paint_rect` | Rellena un rectángulo de celdas con un tile: `rect = {x, y, w, h}` o x, y, w, h. | **node**: string<br>**source_id**: integer<br>**atlas_x**: integer<br>**atlas_y**: integer<br>rect: object<br>x: integer<br>y: integer<br>w: integer<br>h: integer<br>alternative: integer = 0 |
| `tilemap_paint_line` | Dibuja una línea recta de celdas entre dos celdas con un tile: `from = [x, y]`, `to = [x, y]`. | **node**: string<br>**from**: array de integer<br>**to**: array de integer<br>**source_id**: integer<br>**atlas_x**: integer<br>**atlas_y**: integer<br>alternative: integer = 0 |
| `tilemap_paint_pattern` | Coloca un grupo de tiles a la vez (`pattern = [{x, y, source_id, atlas_x, atlas_y, alternative}]`, coords relativas entre sí) con su celda superior izquierda en x, y. | **node**: string<br>**x**: integer<br>**y**: integer<br>**pattern**: array de object |
| `tilemap_pattern_place` | Estampa un patrón guardado en el TileSet de la capa (índice, o -1 = el último) con su celda superior izquierda en x, y; los patrones se crean con `tileset_pattern_add`. | **node**: string<br>**x**: integer<br>**y**: integer<br>pattern: integer |
| `tilemap_erase_cells` | Vacía una lista de celdas: `cells = [[x, y], ...]`. | **node**: string<br>**cells**: array |
| `tilemap_erase_rect` | Vacía todas las celdas de un rectángulo: `rect = {x, y, w, h}`. | **node**: string<br>**rect**: object |
| `tilemap_replace_tile` | Sustituye todas las celdas que contienen un tile por otro (para cambiar un tile por su variante); omite `from.alternative` o `from.atlas_x`/`atlas_y` para casar cualquiera. | **node**: string<br>**from**: object<br>**to**: object |
| `tilemap_clear` `[destructiva]` | Vacía todas las celdas de un TileMapLayer. | **node**: string |

#### Grupo `autotile` — terrenos nativos de Godot (18 herramientas)

Pinta con los terrain sets nativos de Godot (peering bits): define los terrenos del TileSet y pinta celdas con `paint_connect`/`paint_path`/`paint_rect` para que el motor elija el tile correcto en cada borde.

Activación: `discover_tools {"request": ["autotile"]}` — palabras clave: `autotile`, `terrain`, `terrain set`, `peering`, `connect`, `path`.

| Herramienta | Qué hace | Parámetros |
| --- | --- | --- |
| `autotile_read` `[lectura]` | Lee los terrain sets de un TileSet (`path`) o del TileSet de una capa (`node`): modo, direcciones de peering válidas, terrenos con nombre y color, y cada tile asignado con sus peering bits. | path: string<br>node: string |
| `autotile_tiles_list` `[lectura]` | Lista los tiles asignados a un terreno (opcionalmente de un terrain set o de un terreno concretos) con sus peering bits. | **path**: string<br>terrain_set: integer<br>terrain: integer |
| `autotile_tile_get` `[lectura]` | Lee la asignación de terreno de un tile: su terrain set, su terreno y sus peering bits. | **path**: string<br>**source_id**: integer<br>**x**: integer<br>**y**: integer<br>alt_id: integer = 0 |
| `autotile_set_add` | Añade un terrain set a un TileSet y devuelve su índice; `terrains` crea los terrenos en la misma llamada. | **path**: string<br>mode: string<br>terrains: array de string<br>save: boolean = true |
| `autotile_set_update` | Cambia un terrain set: su modo de matching y/o su posición. | **path**: string<br>**terrain_set**: integer<br>mode: string<br>move_to: integer |
| `autotile_set_remove` `[destructiva]` | Quita un terrain set; los tiles asignados a él pierden su asignación. | **path**: string<br>**terrain_set**: integer |
| `autotile_terrain_add` | Añade un terreno (nombre, color) a un terrain set y devuelve su índice. | **path**: string<br>**terrain_set**: integer<br>**name**: string<br>color: string<br>move_to: integer |
| `autotile_terrain_update` | Renombra un terreno, cambia su color o lo mueve a otro índice. | **path**: string<br>**terrain_set**: integer<br>**terrain**: integer<br>name: string<br>color: string<br>move_to: integer |
| `autotile_terrain_remove` `[destructiva]` | Quita un terreno de un terrain set; los peering bits que lo apuntaban se limpian. | **path**: string<br>**terrain_set**: integer<br>**terrain**: integer |
| `autotile_tile_assign` | Asigna un tile a un terreno (y opcionalmente sus peering bits); cambiar el terrain set de un tile resetea sus peering bits. | **path**: string<br>**source_id**: integer<br>**x**: integer<br>**y**: integer<br>**terrain_set**: integer<br>**terrain**: integer<br>alt_id: integer = 0<br>peering: object<br>save: boolean = true |
| `autotile_tile_peering_set` | Pone o limpia peering bits sueltos de un tile ya asignado a un terreno. | **path**: string<br>**source_id**: integer<br>**x**: integer<br>**y**: integer<br>**peering**: object<br>alt_id: integer = 0 |
| `autotile_tile_unassign` | Quita un tile de su terreno (limpia terrain set, terreno y peering bits). | **path**: string<br>**source_id**: integer<br>**x**: integer<br>**y**: integer<br>alt_id: integer = 0 |
| `autotile_assign_blob` | Asigna un bloque 2x2 o 3x3 de tiles a un terreno con el peering estándar de un blob autotile (esquinas, bordes, centro) para que `paint_connect` elija el tile correcto. | **path**: string<br>**source_id**: integer<br>**rect**: object<br>**terrain_set**: integer<br>**terrain**: integer<br>alt_id: integer = 0<br>save: boolean = true |
| `autotile_paint_connect` | Pinta celdas con un terreno: Godot elige el tile asignado cuyo peering encaja con las celdas pintadas y su entorno (`cells = [[x, y], ...]`). | **node**: string<br>**terrain_set**: integer<br>**terrain**: integer<br>**cells**: array<br>ignore_empty_terrains: boolean = true |
| `autotile_paint_path` | Pinta un camino de celdas vecinas con un terreno (cada celda conecta con la anterior y la siguiente; `path = [[x, y], ...]`). | **node**: string<br>**terrain_set**: integer<br>**terrain**: integer<br>**path**: array<br>ignore_empty_terrains: boolean = true |
| `autotile_paint_rect` | Pinta todas las celdas de un rectángulo con un terreno como una única área conectada (`rect = {x, y, w, h}`). | **node**: string<br>**terrain_set**: integer<br>**terrain**: integer<br>**rect**: object |
| `autotile_cell_get` `[lectura]` | Lee una celda de una capa: el tile que contiene y el terreno que ese tile representa. | **node**: string<br>x: integer<br>y: integer<br>coords: array de integer |
| `autotile_cells_read` `[lectura]` | Lista las celdas usadas de una capa con el terreno que muestra cada una (opcionalmente dentro de un rect). | **node**: string<br>rect: object<br>limit: integer = 5000 |

#### Grupo `animation` — AnimationPlayer (9 herramientas)

Pistas, claves y parámetros de las animaciones de un AnimationPlayer de la escena abierta (recursos Animation nativos; persiste la escena con `scene_save`).

Activación: `discover_tools {"request": ["animation"]}` — palabras clave: `animation`, `anim`, `keyframe`, `track`, `tween`.

| Herramienta | Qué hace | Parámetros |
| --- | --- | --- |
| `animation_list` `[lectura]` | Lista las animaciones de un AnimationPlayer de la escena abierta (librerías, autoplay, la actual). | **player_path**: string |
| `animation_read` `[lectura]` | Lee una animación: duración, modo de bucle, step y cada pista con sus claves. | **player_path**: string<br>**animation**: string |
| `animation_create` | Crea una animación vacía en una librería (la de por defecto si se omite). | **player_path**: string<br>**animation**: string<br>library: string = ""<br>length: number = 1.0<br>loop: boolean = false |
| `animation_add_track` | Añade una pista a una animación (`value`, `position_3d`, `rotation_3d`, `scale_3d`, `blend_shape`, `method`, `bezier`, `audio`, `animation`); el path de pista es `<nodo>:<propiedad>`. | **player_path**: string<br>**animation**: string<br>**track_type**: string<br>**node_path**: string<br>property: string |
| `animation_set_keyframe` | Inserta una clave: las pistas de valor toman `value` (decodificado de dicts x/y o r/g/b); las de método toman `method` (+ `args` opcional). | **player_path**: string<br>**animation**: string<br>**track_index**: integer<br>**time**: number<br>value: cualquier valor<br>method: string<br>args: array |
| `animation_remove_keyframe` `[destructiva]` | Quita una clave de una pista: por índice de clave, o todas las del instante dado (la más cercana en 0,001 s). | **player_path**: string<br>**animation**: string<br>**track_index**: integer<br>key_index: integer<br>time: number |
| `animation_remove_track` `[destructiva]` | Quita una pista (y sus claves) de una animación. | **player_path**: string<br>**animation**: string<br>**track_index**: integer |
| `animation_set_param` | Actualiza los ajustes de la animación: `length` (segundos), `loop_mode` (0=none, 1=linear, 2=pingpong), `step` (intervalo de snap). | **player_path**: string<br>**animation**: string<br>length: number<br>loop_mode: integer<br>step: number |
| `animation_remove` `[destructiva]` | Quita una animación de su librería. | **player_path**: string<br>**animation**: string |

#### Grupo `audio` — buses de audio (7 herramientas)

Buses de audio del proyecto: lista, crea, ajusta y borra buses y efectos; persiste el layout con `audio_save_layout`.

Activación: `discover_tools {"request": ["audio"]}` — palabras clave: `audio`, `bus`, `sound`, `volume`, `effect`, `mixer`.

| Herramienta | Qué hace | Parámetros |
| --- | --- | --- |
| `audio_get_buses` `[lectura]` | Lista los buses de audio: volumen, flags solo/mute/bypass, sends y efectos. | — sin parámetros |
| `audio_add_bus` | Añade un bus de audio (opcionalmente en un índice dado) y le pone nombre. | name: string<br>at: integer<br>send: string |
| `audio_set_bus` | Actualiza un bus: nombre, `volume_db`, solo, mute, `bypass_fx` o send de destino. | bus: string<br>name: string<br>volume_db: number<br>solo: boolean<br>mute: boolean<br>bypass_fx: boolean<br>send: string |
| `audio_add_effect` | Añade un efecto de audio a un bus por nombre de clase (`AudioEffectReverb`, `AudioEffectDelay`, `AudioEffectCompressor`...). | **bus**: string<br>**effect**: string |
| `audio_remove_effect` `[destructiva]` | Quita un efecto de un bus por índice. | **bus**: string<br>**effect_index**: integer |
| `audio_remove_bus` `[destructiva]` | Quita un bus por nombre o índice; los buses que le enviaban se redirigen a Master (Master no se puede quitar); persiste el layout con `audio_save_layout`. | **bus**: string |
| `audio_save_layout` | Persiste el layout de buses actual en `default_bus_layout.tres` (el referenciado por los ajustes del proyecto). | path: string = "res://default_bus_layout.tres" |

#### Grupo `resources` — recursos genéricos (6 herramientas)

Creación y edición genérica de recursos .tres/.res de cualquier clase (materiales, curvas, gradientes, fuentes, environments, shapes...).

Activación: `discover_tools {"request": ["resources"]}` — palabras clave: `resource`, `material`, `theme`, `tres`, `curve`, `gradient`.

| Herramienta | Qué hace | Parámetros |
| --- | --- | --- |
| `resources_list` `[lectura]` | Lista archivos de recurso (.tres/.res) bajo un directorio con su clase de recurso. | dir: string = "res://"<br>limit: integer = 100 |
| `resources_read` `[lectura]` | Lee un recurso: clase, script y todas las propiedades serializables de almacenamiento. | **path**: string |
| `resources_write` | Escribe propiedades en un recurso y lo guarda; los strings se parsean con `str_to_var` (p. ej. `Vector3(1, 2, 3)` o `Color(1, 0, 0)`). | **path**: string<br>**properties**: object |
| `resources_create` | Crea un archivo de recurso nuevo desde un nombre de clase (BaseMaterial3D, StandardMaterial3D, ORMMaterial3D, ShaderMaterial, Theme, Curve, Gradient, Curve2D/3D, Font, LabelSettings, Environment, Sky, BoxShape3D, SphereShape3D, RectangleShape2D, CircleShape2D, PhysicsMaterial). | **path**: string<br>**class_name**: string |
| `resources_set_material_param` | Escribe un parámetro de shader o de material base en un recurso material y lo guarda. | **path**: string<br>**param**: string<br>**value**: cualquier valor |
| `resources_read_theme` `[lectura]` | Lee un recurso Theme: tipos con sus colores, fuentes, tamaños de fuente y estilos. | **path**: string |

#### Grupo `domain` — recursos de dominio (10 herramientas)

Recursos con geometría/datos específicos: Curve/Curve2D/Curve3D, Gradient, Path2D/Path3D, Skeleton3D, MultiMeshInstance3D, probes y FastNoiseLite.

Activación: `discover_tools {"request": ["domain"]}` — palabras clave: `domain`, `curve`, `gradient`, `path`, `skeleton`, `multimesh`, `probe`, `noise`, `fastnoiselite`.

| Herramienta | Qué hace | Parámetros |
| --- | --- | --- |
| `domain_curve_read` `[lectura]` | Lee un recurso Curve/Curve2D/Curve3D: puntos y rangos. | **path**: string |
| `domain_curve_create` | Crea un recurso Curve (.tres) desde puntos de control (dicts `{x: tiempo, y: valor}`). | **path**: string<br>**points**: array de object<br>min_value: number = 0.0<br>max_value: number = 1.0 |
| `domain_gradient_read` `[lectura]` | Lee un recurso Gradient: offsets y colores. | **path**: string |
| `domain_gradient_create` | Crea un recurso Gradient (.tres) desde paradas: `[{offset, color: {r, g, b}}]`. | **path**: string<br>**stops**: array de object |
| `domain_path_list` `[lectura]` | Lista todos los nodos Path2D/Path3D de las escenas del proyecto (o de una escena). | scene: string |
| `domain_path_read` `[lectura]` | Lee la curva de un nodo Path2D/Path3D de una escena: cada punto de control. | **scene**: string<br>**node**: string |
| `domain_skeleton_read` `[lectura]` | Lee un nodo Skeleton3D de una escena: huesos con nombre, padre y transformación de reposo. | **scene**: string<br>**node**: string |
| `domain_multimesh_read` `[lectura]` | Lee un nodo MultiMeshInstance3D: número de instancias, formato de transformación y resumen del mesh. | **scene**: string<br>**node**: string |
| `domain_probe_read` `[lectura]` | Lee las propiedades de almacenamiento de un ReflectionProbe/LightmapProbe de una escena. | **scene**: string<br>**node**: string |
| `domain_noise_create` | Crea un recurso FastNoiseLite (.tres); `noise_type`: opensimplex2, opensimplex2s, cellular, perlin, valuecubic o value. | **path**: string<br>seed: integer = 0<br>noise_type: string = "opensimplex2"<br>frequency: number = 0.01 |

#### Grupo `environment` — entornos (5 herramientas)

Recursos Environment (.tres) y el entorno del World3D de una escena (environment + atributos de cámara).

Activación: `discover_tools {"request": ["environment"]}` — palabras clave: `environment`, `world`, `sky`, `fog`, `glow`, `ambient`, `ssao`, `ssr`, `gl_compatibility`.

| Herramienta | Qué hace | Parámetros |
| --- | --- | --- |
| `environment_list` `[lectura]` | Lista recursos Environment (.tres) y escenas con entorno en su World3D. | dir: string = "res://"<br>limit: integer = 100 |
| `environment_read` `[lectura]` | Lee un recurso Environment: todas sus propiedades de almacenamiento. | **path**: string |
| `environment_create` | Crea un recurso Environment (.tres) desde una plantilla: `basic`, `day`, `night` o `studio`. | **path**: string<br>preset: string = "basic" |
| `environment_set_param` | Escribe una propiedad de almacenamiento de un Environment y guarda (p. ej. `fog_enabled`, `glow_enabled`). | **path**: string<br>**property**: string<br>**value**: cualquier valor |
| `environment_read_scene_world` `[lectura]` | Lee el entorno del World3D de una escena (environment + atributos de cámara). | **scene**: string |

#### Grupo `shader` — archivos de shader (7 herramientas)

Archivos .gdshader/.gdshaderinc: lectura, escritura, creación desde plantillas, validación estática y extracción de uniforms.

Activación: `discover_tools {"request": ["shader"]}` — palabras clave: `shader`, `gdshader`, `shaderinc`, `fragment`, `vertex`, `light`, `uniform`, `spatial`, `canvas_item`.

| Herramienta | Qué hace | Parámetros |
| --- | --- | --- |
| `shader_list` `[lectura]` | Lista archivos de shader (.gdshader, .gdshaderinc) con su `shader_type`. | dir: string = "res://" |
| `shader_read` `[lectura]` | Lee un archivo de shader (o uno de sus includes). | **path**: string |
| `shader_write` | Escribe el código de un shader (sobrescribe; valida antes con `shader_validate`). | **path**: string<br>**code**: string |
| `shader_create` | Crea un shader desde una plantilla: `canvas_item`, `spatial`, `particles`, `sky` o `fog`, o con código propio. | **path**: string<br>template: string = "canvas_item"<br>code: string |
| `shader_include_create` | Crea un archivo de include `.gdshaderinc`. | **path**: string<br>code: string = "// shared helpers\n" |
| `shader_validate` `[lectura]` | Valida código de shader: `shader_type`, estructura de funciones, llaves balanceadas y declaraciones de uniforms (no compila el código GPU). | path: string<br>code: string |
| `shader_params` `[lectura]` | Extrae los uniforms de un shader: nombre, tipo, hint y valor por defecto; además los render modes. | **path**: string |

#### Grupo `shader_graph` — VisualShader (8 herramientas)

VisualShader (.tres): nodos del grafo, conexiones entre puertos y parámetros de nodo. Los nombres de herramienta son `vshader_*`.

Activación: `discover_tools {"request": ["shader_graph"]}` — palabras clave: `visualshader`, `shader`, `graph`, `node`, `connect`, `vshader`, `visual`.

| Herramienta | Qué hace | Parámetros |
| --- | --- | --- |
| `vshader_list` `[lectura]` | Lista recursos VisualShader (.tres) con su modo. | dir: string = "res://" |
| `vshader_read` `[lectura]` | Lee el grafo de un VisualShader: modo, ids de nodo con posición y cada conexión (las clases de nodo completas están en el `.tres`, con `resources_read`). | **path**: string |
| `vshader_node_types` `[lectura]` | Catálogo de clases VisualShaderNode usables con `vshader_node_add`. | filter: string |
| `vshader_node_add` | Añade una clase VisualShaderNode (p. ej. `VisualShaderNodeTexture2D`) en una posición del grafo y guarda. | **path**: string<br>**class_name**: string<br>x: number = 0.0<br>y: number = 0.0<br>id: integer |
| `vshader_node_remove` | Quita un nodo (y sus conexiones) de un VisualShader y guarda. | **path**: string<br>**id**: integer |
| `vshader_connect` | Conecta los puertos de dos nodos (`from_node`/`from_port` → `to_node`/`to_port`) y guarda. | **path**: string<br>**from_node**: integer<br>**from_port**: integer<br>**to_node**: integer<br>**to_port**: integer |
| `vshader_disconnect` | Desconecta los puertos de dos nodos y guarda. | **path**: string<br>**from_node**: integer<br>**from_port**: integer<br>**to_node**: integer<br>**to_port**: integer |
| `vshader_set_node_param` | Escribe una propiedad de un nodo del grafo (p. ej. `constant` en constantes de color/vec, `function` en nodos func) y guarda. | **path**: string<br>**id**: integer<br>**property**: string<br>**value**: cualquier valor |

#### Grupo `navigation` — navegación (4 herramientas)

NavigationRegion2D/3D y sus meshes: listado, lectura y creación de NavigationMesh/NavigationPolygon.

Activación: `discover_tools {"request": ["navigation"]}` — palabras clave: `navigation`, `navmesh`, `nav`, `region`, `polygon`, `agent`, `pathfinding`.

| Herramienta | Qué hace | Parámetros |
| --- | --- | --- |
| `navigation_list_regions` `[lectura]` | Lista nodos NavigationRegion2D/3D en todas las escenas (o en una). | scene: string |
| `navigation_read_region` `[lectura]` | Lee una región de navegación: vértices del navmesh y número de polígonos. | **scene**: string<br>**node**: string |
| `navigation_read_mesh` `[lectura]` | Lee un recurso NavigationMesh/NavigationPolygon: vértices y polígonos. | **path**: string |
| `navigation_create_mesh` | Crea un recurso NavigationMesh (3D) o NavigationPolygon (2D) (.tres) desde vértices y listas de índices de polígonos. | **path**: string<br>dimension: string (2d \| 3d) = "3d"<br>vertices: array de object<br>polygons: array de array |

#### Grupo `translation` — traducciones (9 herramientas)

Tablas CSV de traducción, generación de .po (gettext) y registro/desregistro de traducciones en `project.godot`.

Activación: `discover_tools {"request": ["translation"]}` — palabras clave: `translation`, `locale`, `csv`, `po`, `i18n`, `gettext`, `localization`, `language`.

| Herramienta | Qué hace | Parámetros |
| --- | --- | --- |
| `translation_list` `[lectura]` | Lista archivos de traducción (.csv, .po) más las traducciones registradas en `project.godot`. | dir: string = "res://" |
| `translation_read` `[lectura]` | Lee una tabla CSV de traducciones: claves con todas las columnas de locale. | **path**: string |
| `translation_create` | Crea una tabla CSV de traducciones con cabeceras `[key, locale1, locale2, ...]`. | **path**: string<br>**locales**: array de string |
| `translation_add_key` | Añade una fila (clave + traducciones por locale) a una tabla CSV. | **path**: string<br>**key**: string<br>values: object |
| `translation_remove_key` `[destructiva]` | Quita una fila (clave y sus traducciones) de una tabla CSV. | **path**: string<br>**key**: string |
| `translation_write` | Escribe una tabla CSV completa (reemplaza las filas): `rows = [{key, values: {locale: texto}}]`. | **path**: string<br>**rows**: array de object |
| `translation_create_po` | Crea un archivo .po (gettext) desde una tabla CSV: msgid = clave, msgstr por locale. | **path**: string<br>**csv**: string<br>**locale**: string |
| `translation_register` | Registra un archivo de traducción en `project.godot` (internationalization/locale/translations). | **path**: string |
| `translation_unregister` | Quita un archivo de traducción de la lista registrada de `project.godot`. | **path**: string |

#### Grupo `physics` — física (9 herramientas)

Juntas físicas de la escena, materiales de física, capas de colisión del proyecto y polígonos de colisión.

Activación: `discover_tools {"request": ["physics"]}` — palabras clave: `physics`, `joint`, `pin`, `hinge`, `spring`, `groove`, `damped`, `physics_material`, `friction`, `bounce`, `collision`, `layer`, `polygon`.

| Herramienta | Qué hace | Parámetros |
| --- | --- | --- |
| `physics_joint_create` | Añade un nodo de junta física a la escena abierta (PinJoint2D, HingeJoint3D, ...); posición vía `{x,y(,z)}`. | **class_name**: string<br>name: string<br>parent: string = "."<br>position: object |
| `physics_joint_list` `[lectura]` | Lista nodos de junta en las escenas del proyecto (o en una) con sus parámetros. | scene: string |
| `physics_joint_set_param` | Escribe un parámetro de un nodo de junta de la escena abierta (p. ej. `softness`, `bias`, `angular_limit`). | **scene_node**: string<br>**property**: string<br>value: cualquier valor |
| `physics_joint_delete` `[destructiva]` | Elimina un nodo de junta de la escena abierta. | **scene_node**: string |
| `physics_material_list` `[lectura]` | Lista recursos PhysicsMaterial (.tres) con fricción y rebote. | dir: string = "res://" |
| `physics_material_read` `[lectura]` | Lee un recurso PhysicsMaterial: friction, bounce, rough, absorbent. | **path**: string |
| `physics_material_create` | Crea un recurso PhysicsMaterial (.tres) con fricción y rebote. | **path**: string<br>friction: number = 1.0<br>bounce: number = 0.0<br>rough: boolean = true<br>absorbent: boolean = false |
| `physics_collision_layers_read` `[lectura]` | Lee las capas de colisión nombradas y los ajustes de física 2D/3D de `project.godot`. | — sin parámetros |
| `physics_collision_polygon_set_points` | Fija los puntos del polígono de un CollisionPolygon2D de la escena abierta desde `[[x,y], ...]`. | **scene_node**: string<br>**points**: array de array |

#### Grupo `uid` — registro de ResourceUID (4 herramientas)

Registro UID ⇄ ruta de recursos: consulta, resolución, detección de faltantes y registro.

Activación: `discover_tools {"request": ["uid"]}` — palabras clave: `uid`, `unique`, `id`, `resource`, `uid_file`, `sidecar`, `missing`.

| Herramienta | Qué hace | Parámetros |
| --- | --- | --- |
| `uid_get` `[lectura]` | Devuelve el `uid://` de un archivo res:// (sidecar `.uid` o cabecera de `.tscn`/`.tres`; vacío si no tiene). Nunca registra. | **path**: string |
| `uid_lookup` `[lectura]` | Resuelve un UID numérico a su ruta res:// (vacío si se desconoce). | **uid**: integer |
| `uid_list_missing` `[lectura]` | Lista los assets res:// que aún no tienen UID (sin sidecar ni uid en cabecera). | limit: integer = 100 |
| `uid_update` | Registra en ResourceUID los assets sin UID (el editor escribe los sidecars al guardar/escanear). Idempotente. | — sin parámetros |

#### Grupo `utility` — utilidades del editor (7 herramientas)

Utilidades varias: texturas, atlas, styleboxes, catálogo de señales, GDExtension y proyectos C#.

Activación: `discover_tools {"request": ["utility"]}` — palabras clave: `utility`, `texture`, `atlas`, `stylebox`, `signals`, `gdextension`, `csproj`, `csharp`.

| Herramienta | Qué hace | Parámetros |
| --- | --- | --- |
| `utility_texture_list` `[lectura]` | Lista archivos de textura (png, jpg, webp, svg, tga, bmp) con su tamaño. | dir: string = "res://" |
| `utility_texture_info` `[lectura]` | Lee una textura o imagen: tamaño, formato, mipmaps y alpha. | **path**: string |
| `utility_atlas_create` | Crea un recurso AtlasTexture (.tres) sobre un archivo de textura con una región `{x, y, w, h}`. | **path**: string<br>**atlas**: string<br>**region**: object |
| `utility_stylebox_read` `[lectura]` | Lee un recurso StyleBox (.tres): tipo y propiedades de almacenamiento. | **path**: string |
| `utility_signal_catalog` `[lectura]` | Lista todas las señales de una clase (builtin o scripteada) con los nombres y tipos de sus argumentos. | **class_name**: string<br>script: string |
| `utility_gdextension_read` `[lectura]` | Lee un archivo .gdextension: configuración, librerías de entrada y compatibilidades. | **path**: string |
| `utility_csproj_list` `[lectura]` | Lista los archivos .csproj y el estado de C# del proyecto. | — sin parámetros |

#### Grupo `diff` — comparaciones (4 herramientas)

Diffs de escenas, recursos y texto; y diff viva de la escena abierta contra su último guardado.

Activación: `discover_tools {"request": ["diff"]}` — palabras clave: `diff`, `compare`, `changes`, `delta`, `version`, `scene`, `resource`, `text`.

| Herramienta | Qué hace | Parámetros |
| --- | --- | --- |
| `diff_scenes` `[lectura]` | Compara dos archivos `.tscn`: nodos añadidos/eliminados y propiedades cambiadas. | **from**: string<br>**to**: string |
| `diff_resources` `[lectura]` | Compara dos recursos `.tres`: propiedades de almacenamiento añadidas/eliminadas/cambiadas. | **from**: string<br>**to**: string |
| `diff_scene_live` `[lectura]` | Compara la escena abierta del editor con su último archivo guardado: cambios de nodos y propiedades sin guardar. | — sin parámetros |
| `diff_text` `[lectura]` | Compara dos archivos de texto línea a línea (resumen unificado de los cambios). | **from**: string<br>**to**: string |

#### Grupo `import` — importadores (3 herramientas)

Archivos .import: listado, lectura de opciones y escritura de opciones de importador.

Activación: `discover_tools {"request": ["import"]}` — palabras clave: `import`, `importer`, `options`, `texture`, `sidecar`, `reimport`, `flags`.

| Herramienta | Qué hace | Parámetros |
| --- | --- | --- |
| `import_list` `[lectura]` | Lista los archivos `.import` (o los de un asset) con su tipo de importador. | asset: string |
| `import_read` `[lectura]` | Lee un archivo `.import`: importador, archivo fuente y todos los valores de opciones. | **path**: string |
| `import_write` | Escribe opciones del importador en un `.import` (p. ej. `compress/mode`, `mipmaps/generate`); el editor las aplica en el siguiente reimport. | **path**: string<br>**options**: object |

#### Grupo `logs` — logs del proyecto (4 herramientas)

Logs de `user://logs/`: listar, leer (última ejecución por defecto), limpiar y localizar el directorio.

Activación: `discover_tools {"request": ["logs"]}` — palabras clave: `logs`, `log`, `output`, `console`, `print`, `errors`, `tail`, `user`, `debug`.

| Herramienta | Qué hace | Parámetros |
| --- | --- | --- |
| `logs_list` `[lectura]` | Lista los logs bajo `user://logs/` (un `godot.log` por ejecución del juego, más backups). | — sin parámetros |
| `logs_read` `[lectura]` | Lee un archivo de log (por defecto `user://logs/godot.log`, la última ejecución): texto completo o las últimas N líneas. | path: string<br>tail: integer<br>filter: string |
| `logs_clear` `[destructiva]` | Borra todos los archivos bajo `user://logs/`. | — sin parámetros |
| `logs_user_dir` `[lectura]` | Localiza el directorio `user://` del proyecto (donde viven los logs). | — sin parámetros |

#### Grupo `debugger` — métricas del editor (2 herramientas)

Métricas en vivo del proceso del editor: rendimiento y memoria.

Activación: `discover_tools {"request": ["debugger"]}` — palabras clave: `debug`, `debugger`, `performance`, `fps`, `memory`, `video`, `monitor`, `profiler`.

| Herramienta | Qué hace | Parámetros |
| --- | --- | --- |
| `debugger_performance` `[lectura]` | Rendimiento en vivo del proceso del editor: FPS, física, draw calls, objetos, memoria de vídeo y de texturas. | — sin parámetros |
| `debugger_memory` `[lectura]` | Memoria del proceso del editor: RAM física, libre y disponible según el SO. | — sin parámetros |

#### Grupo `engine` — motor y exportación (3 herramientas)

Información del motor, presets de exportación y exportación del proyecto.

Activación: `discover_tools {"request": ["engine"]}` — palabras clave: `engine`, `godot`, `version`, `export`, `templates`, `build`, `binary`.

| Herramienta | Qué hace | Parámetros |
| --- | --- | --- |
| `engine_info` `[lectura]` | Versión del motor, features, ruta del ejecutable y rutas del proyecto. | — sin parámetros |
| `engine_export` | Exporta el proyecto con un preset de exportación (se ejecuta en el proceso del editor; necesita las plantillas de exportación instaladas). | **preset**: string<br>output_path: string<br>debug: boolean = true |
| `engine_presets` `[lectura]` | Lista los presets de exportación de `export_presets.cfg`: nombres, plataformas, destinos y modo de exportación de scripts. | — sin parámetros |

#### Grupo `runtime` — el juego en ejecución (14 herramientas)

Controla el juego EN EJECUCIÓN a través del hub de runtime al que el juego se conecta con el autoload GodotMCPRuntime. Bootstrap: `runtime_install` una vez por proyecto y ejecuta el juego (F5 o `scene_run`); con el juego arriba no hace falta el editor. `runtime_eval` compila en caliente, así que necesita builds de debug (las ejecuciones del editor lo son).

Activación: `discover_tools {"request": ["runtime"]}` — palabras clave: `runtime`, `game`, `playing`, `input`, `pause`, `screenshot`, `debug`.

| Herramienta | Qué hace | Parámetros |
| --- | --- | --- |
| `runtime_install` | Añade al proyecto el autoload GodotMCPRuntime (vía addon del editor): a partir de entonces cada ejecución del juego se conecta sola al hub de runtime. | — sin parámetros |
| `runtime_uninstall` | Quita el autoload GodotMCPRuntime del proyecto (vía addon del editor). | — sin parámetros |
| `runtime_ping` `[lectura]` | Comprueba el canal de runtime: versión de Godot, pid, escena actual, estado de pausa y FPS del juego EN EJECUCIÓN. | — sin parámetros |
| `runtime_get_tree` `[lectura]` | Serializa el árbol de escenas vivo del juego en ejecución (nombre, clase, ruta, hijos). | from: string<br>max_depth: integer<br>max_nodes: integer |
| `runtime_get_node` `[lectura]` | Lee propiedades de un nodo del juego en ejecución; sin `properties` devuelve todas las de tipo simple. | **path**: string<br>properties: array de string |
| `runtime_set_node` | Escribe una propiedad de un nodo del juego en ejecución; vectores/colores como dicts `{x,y}` / `{r,g,b,a}`. | **path**: string<br>**property**: string<br>**value**: cualquier valor |
| `runtime_call_method` | Llama a un método de un nodo del juego en ejecución y devuelve su resultado. | **path**: string<br>**method**: string<br>args: array |
| `runtime_emit_signal` | Emite una señal en un nodo del juego en ejecución con los argumentos dados. | **path**: string<br>**signal**: string<br>args: array |
| `runtime_input` | Inyecta entrada al juego en ejecución: `key`, `mouse_button`, `mouse_motion` o `action` (especificación completa en la descripción del esquema). | **event**: object |
| `runtime_freeze` | Pausa el juego en ejecución (`SceneTree.paused`); los nodos con `PROCESS_MODE_ALWAYS` (UI, el propio agente) siguen corriendo. | — sin parámetros |
| `runtime_unfreeze` | Reanuda el juego pausado. | — sin parámetros |
| `runtime_step` | Avanza exactamente un fotograma renderizado de un juego congelado y vuelve a congelarlo; falla si el juego no está congelado. | — sin parámetros |
| `runtime_screenshot` `[lectura]` | Captura el viewport del juego en ejecución como PNG (base64, opcionalmente guardado en `output_path`); falla con gracia en ejecuciones headless. | output_path: string |
| `runtime_eval` | Ejecuta un fragmento GDScript dentro del juego en ejecución (cuerpo de `_run()` en un nodo temporal bajo la escena ACTUAL; usa `return` para devolver un valor). | **code**: string |

## Deshacer/rehacer los cambios del agente

Dos capas que trabajan juntas:

1. **Journal de archivos (MCP)** — antes de cada llamada que modifica, se toman snapshots de los archivos candidatos (los `res://` presentes en los parámetros + la escena abierta + `project.godot`); después se compara y solo se registran los archivos que cambiaron (before/after en `res://.godot-mcp/history/`). `mcp_undo` restaura los bytes anteriores y recarga las escenas abiertas; `mcp_redo` re-aplica. El journal persiste entre sesiones (límite de 100 entradas) y el panel lo muestra paso a paso.
2. **Historial nativo de Godot** — las mutaciones del árbol de nodos (`node_*`, `scene_instantiate`) se envuelven en acciones del `EditorUndoRedoManager`: Ctrl+Z en el editor deshace lo que hizo el agente como cualquier edición manual, y el panel lo expone con botones dedicados.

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

`refresh_tools` y las herramientas aparecen (con `with_group` serían un grupo a demanda propio). El cargador descubre extensiones en:

- `res://addons/godot_mcp_extended/extensions/**` (builtin),
- `res://addons/*/mcp_extensions/**` (addons de extensión instalables — los del marketplace entran aquí),
- `res://mcp_extensions/**` (sueltas del proyecto),

y respeta el estado de habilitación por suite en `res://.godot-mcp/extensions.cfg` (el panel lo edita por ti). Guía completa de autoría en [docs/EXTENDING.md](docs/EXTENDING.md); extensiones para addons de terceros en [godot-mcp-extensions](https://github.com/reaver961025/godot-mcp-extensions).

## Flujo de trabajo típico

```text
Tú:       "Añade una plataforma StaticBody2D a la escena principal y hazla de 64px de alto."
Agente →  get_status()
          ← editor conectado, Godot 4.7
Agente →  scene_get_tree()                       ← encuentra el nodo padre
Agente →  node_create {"name": "Platform", "type": "StaticBody2D", "parent": "World"}
Agente →  node_set_property {"path": "World/Platform", "property": "scale", "value": {"x": 1, "y": 4}}
Agente →  scene_save()

Tú:       "Ahora pinta el suelo del nivel con hierba autotile."
Agente →  discover_tools {"request": ["tilemap", "autotile"]}
Agente →  autotile_paint_connect {"node": "World/Ground", "terrain_set": 0, "terrain": 0,
                                    "cells": [[0, 0], [1, 0], [2, 0]]}

Tú:       "Esto rompió la escena; vuelve atrás."
Agente →  mcp_undo {}                            ← journal de archivos
```

Si el agente duda, `ask_user` te pregunta directamente (por elicitation de tu cliente o por un diálogo en el panel); y si el trabajo toca un addon de terceros, `detect_addons` + `discover_tools` desbloquean su suite.

## Seguridad

- El bridge del editor escucha en `127.0.0.1` (banda 6650–6669) con **token por instancia** (256 bits) publicado solo en el registro local de la máquina; el hub de runtime (banda 6670–6689) valida el mismo registro.
- Las herramientas de archivo están **sandboxeadas** al directorio del proyecto; `project.godot`, `.godot/` y `.git/` están protegidos contra escritura y borrado.
- HTTP fuera de loopback exige `--token` explícito.
- El journal y el token viven en el proyecto/registro local; nada sale de tu máquina.

## Solución de problemas

| Síntoma | Solución |
| --- | --- |
| `no running Godot editor found` | Abre el proyecto en Godot con el addon habilitado y llama `refresh_tools`. |
| El catálogo no tiene las suites de una extensión | Instálala desde el panel (**Catálogo**), comprueba `addons/mcp_ext_*/`, llama `detect_addons`, y verifica que la suite no esté deshabilitada (`res://.godot-mcp/extensions.cfg` / sub-pestaña Extensiones). |
| `unknown tool` para una herramienta documentada | Su grupo está desactivado: actívalo con `discover_tools` (cada tabla de abajo indica el grupo). |
| Las ediciones no aparecen en el journal | Solo las llamadas que tocan disco generan entradas; las mutaciones del árbol de nodos van por el historial nativo (Ctrl+Z o botones del panel). |
| `ask_user` devuelve `input_required` | Tu cliente no declaró elicitation y el panel no está conectado: reintenta con `requestState` + `inputResponses` (MRTR) o abre el editor. |
| El panel no aparece | Revisa el ajuste de proyecto `godot_mcp_extended/panel_enabled` y que la pestaña **Godot MCP** esté visible en la barra del editor. |
| Headless / CI | Arranca con `GODOT_MCP_ALLOW_HEADLESS=1` para levantar el bridge dentro de un editor headless. |

## Desarrollo

```bash
go build ./... && go vet ./... && go test ./...
```

Los tests incluyen un simulador del protocolo del editor (e2e). Estructura:

```text
cmd/godot-mcp-extended/   servidor MCP (stdio + HTTP streamable)
internal/mcp              tipos del protocolo (revisión 2026-07-28)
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

MIT — ver [LICENSE](LICENSE). Aviso de terceros en [NOTICE.md](NOTICE.md). Las extensiones para addons de terceros viven en [godot-mcp-extensions](https://github.com/reaver961025/godot-mcp-extensions) (MIT).

## Documentación

- [docs/TOOL_REFERENCE.md](docs/TOOL_REFERENCE.md) — las 259 herramientas con la tabla completa de parámetros (tipo, obligatoriedad, por defecto y descripción de cada parámetro, tal como viaja en el esquema).
- [docs/EXTENDING.md](docs/EXTENDING.md) — escribir suites y packs en GDScript.
- [docs/PROTOCOL.md](docs/PROTOCOL.md) — protocolo del cable (Go ⇄ addon) y del canal MCP (tasks/skills/elicitation/MRTR).
- [docs/PANEL.md](docs/PANEL.md) — el panel del editor y sus eventos.
- [docs/clients.md](docs/clients.md) — configs para clientes MCP.
