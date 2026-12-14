# godot-mcp-extended

Servidor MCP (Model Context Protocol) para **Godot 4.7+** que permite a agentes de código IA abrir, inspeccionar y editar tu proyecto de juego — con **adaptadores de extensión** para los addons **Better Terrain**, **Dialogic 2** y **Nexus Quest Weaver**, y grupos de herramientas del motor (dominio, shaders, i18n, física, navegación, depuración, export...).

- **299 herramientas** en total: 12 que funcionan con el editor cerrado, 51 del editor cuando está abierto y 222 en **24 grupos a demanda** que se activan con una llamada.
- **Superficie siempre visible mínima**: al arrancar solo se ven las herramientas meta y de archivos; los grupos a demanda se activan cuando hacen falta para que la lista de herramientas siga siendo legible.
- **Extensible en GDScript**: suelta un archivo `.gd` en tu proyecto y sus herramientas aparecen en el servidor — sin código Go, sin recompilar.
- **Seguro por defecto**: el addon escucha en loopback con token por instancia; las operaciones de archivo están sandboxadas al directorio del proyecto y `.git`/`.godot`/`project.godot` están protegidos.

## Cómo funciona

```text
┌──────────────┐   MCP (stdio o HTTP streamable)   ┌──────────────────────┐
│  Cliente IA  │ ◄────────────────────────────────► │  Servidor MCP en Go  │
│              │                                    │  godot-mcp-extended  │
└──────────────┘                    12 herramientas └─────────┬────────────┘
                                     (sin editor)             │ WebSocket + JSON-RPC 2.0,
                                                              │ token por instancia
                                                              ▼
                                                 ┌─────────────────────────┐
                                                 │  Addon del editor Godot  │
                                                 │  addons/godot_mcp_ext…   │
                                                 │  • 51 comandos integrados│
                                                 │  • 24 grupos a demanda   │
                                                 │  • extensiones GDScript  │
                                                 └─────────────────────────┘

    ┌──────────────────────┐   WebSocket (hub de runtime, banda 6670-6689) ┌─────────────┐
    │  Servidor MCP en Go  │ ◄─────────────────────────────────────────── │ JUGANDO     │
    │  (grupo runtime)     │      el agente autoload se conecta           │ GodotMCPRun │
    └──────────────────────┘                                              └─────────────┘
```

El **servidor Go** habla MCP con tu cliente IA y JSON-RPC 2.0 sobre WebSocket con el editor. El **addon** corre dentro del editor, ejecuta las herramientas en el hilo principal (tocan `EditorInterface`) y publica su dirección + token en un registro de la máquina que el servidor detecta automáticamente.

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

### 3. Apunta tu cliente al servidor

```json
{
  "mcpServers": {
    "godot": {
      "command": "godot-mcp-extended",
      "args": ["--project", "/ruta/a/tu/juego"]
    }
  }
}
```

Si ejecutas el servidor desde la raíz del proyecto puedes omitir `--project` (sube hasta el `project.godot` más cercano). Configs completas para cada cliente: [docs/clients.md](docs/clients.md).

### Verifica la instalación

Ejecuta el servidor y en tu cliente llama a `get_status` — debe reportar el puente conectado con la versión de Godot. Si no: abre el proyecto en Godot (con el addon activado) y llama a `refresh_tools`.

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

1. **Meta (4) y archivos (8)** — siempre visibles; los archivos funcionan **sin editor**.
2. **Editor (51)** — aparecen solas cuando el editor Godot está conectado (escenas, nodos, scripts, ajustes del proyecto...).
3. **Grupos a demanda (222 herramientas en 24 grupos)** — invisible hasta que el modelo (o tú) las activa con `discover_tools`: grupos del motor, tiles, extensiones de terceros y runtime.

Los nombres en el cable usan `_`: el addon registra `tilemap.cell_set` y tu cliente ve `tilemap_cell_set`. La activación de un grupo emite `tools/list_changed`, así que los clientes que lo soportan actualizan su lista en vivo. `{"request": [], "reset": true}` desactiva todo.

```text
> discover_tools {"request": ["tileset"]}
Grupos: 24
- animation (9 herramientas) [inactivo]
- audio (7 herramientas) [inactivo]
- autotile (18 herramientas) [inactivo]
- better_terrain (25 herramientas) [inactivo]
- debugger (2 herramientas) [inactivo]
- dialogic (11 herramientas) [inactivo]
- diff (4 herramientas) [inactivo]
- domain (10 herramientas) [inactivo]
- engine (3 herramientas) [inactivo]
- environment (5 herramientas) [inactivo]
- import (3 herramientas) [inactivo]
- logs (4 herramientas) [inactivo]
- navigation (4 herramientas) [inactivo]
- physics (9 herramientas) [inactivo]
- quest_weaver (11 herramientas) [inactivo]
- resources (6 herramientas) [inactivo]
- runtime (14 herramientas) [inactivo]
- shader (7 herramientas) [inactivo]
- shader_graph (8 herramientas) [inactivo]
- tilemap (21 herramientas) [inactivo]
- tileset (35 herramientas) [inactivo]
- translation (9 herramientas) [inactivo]
- uid (4 herramientas) [inactivo]
- utility (7 herramientas) [inactivo]

Activado: tileset
Herramientas visibles ahora: 47 (12 base + 35 tileset; con el editor conectado, más)
```

> **Leyenda usada en toda la documentación:** 🔎 solo lectura · ♻️ idempotente · ⚠️ destructivo · 🖥️ **requiere editor**: opera sobre la escena abierta en el editor y la marca como sin guardar.

## Herramientas meta (4) — siempre visibles

#### `discover_tools`

Activa grupos de herramientas a demanda por nombre o palabra clave, o lista los grupos disponibles. Los grupos activados pasan a verse en tools/list y sus herramientas a poder llamarse. · ♻️ idempotente

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `request` | array de string | no | Group names or keywords to activate (empty to just list). |
| `activate` | boolean | no | Mark matched groups active (default true). |
| `reset` | boolean \| array | no | Deactivate groups first: true = all, or a list of names. |
#### `get_status`

Estado del puente con el editor Godot, número de herramientas visibles/totales, grupos activos y ruta del proyecto. · 🔎 solo lectura

_Sin parámetros._
#### `refresh_tools`

Vuelve a leer el catálogo desde el addon del editor Godot; úsala tras instalar o recargar en caliente una extensión GDScript. · ♻️ idempotente

_Sin parámetros._
#### `search_tools`

Busca en el catálogo de herramientas por palabra clave; devuelve nombres rankeados, sus parámetros obligatorios y su grupo. · 🔎 solo lectura

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `query` | string | **sí** | Keywords to search for (space-separated, all must match). |
| `limit` | integer | no | Maximum results to return (default 25). |

## Herramientas de archivos (8) — sin editor

#### `delete_file`

Borra un archivo del proyecto. Se niega a borrar .git, .godot y project.godot. · ⚠️ destructivo

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | File path, res:// or project-relative |

#### `detect_addons`

Informa qué addons acompañantes (Better Terrain, Dialogic, Nexus Quest Weaver) están instalados y qué grupos desbloquean. · 🔎 solo lectura

_Sin parámetros._

#### `get_godot_version`

Versión del binario de Godot que usará el servidor (GODOT_BIN o PATH), o la del editor conectado si no hay binario configurado. · 🔎 solo lectura

_Sin parámetros._

#### `list_project_files`

Lista archivos y directorios bajo una ruta del proyecto (por defecto res://), con filtro glob opcional. · 🔎 solo lectura

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | no | Directory to list, res:// or relative (default res://) |
| `pattern` | string | no | Optional glob filter matched against file names |
| `recursive` | boolean | no | Recurse into subdirectories (default false) |

#### `read_file`

Lee un archivo de texto del proyecto (scripts, escenas, recursos, configs), paginado por líneas. · 🔎 solo lectura

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | File path, res:// or project-relative |
| `line_start` | integer | no | 1-based first line to return (default 1) |
| `line_count` | integer | no | Number of lines to return (default 400) |

#### `read_project_config`

Lee project.godot con todas sus secciones (autoloads, display, capas de física, plugins del editor...). · 🔎 solo lectura

_Sin parámetros._

#### `search_in_project`

Búsqueda por regex o texto literal en los archivos de texto del proyecto; omite .git, .godot y binarios. · 🔎 solo lectura

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `query` | string | **sí** | Text or regular expression to find |
| `pattern` | string | no | Optional glob limiting which files are searched, e.g. "*.gd" |
| `is_regex` | boolean | no | Treat query as regex (default true) |
| `max_results` | integer | no | Stop after this many matches (default 100) |

#### `write_file`

Escribe (crea o sobrescribe) un archivo de texto en el proyecto; crea los directorios padre si hacen falta. · ♻️ idempotente

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | File path, res:// or project-relative |
| `content` | string | **sí** | Full file content |

## Herramientas del editor (51) — con el editor conectado

### Escenas (11)

| Herramienta | Qué hace | Parámetros obligatorios |
| --- | --- | --- |
| `scene_close` | Cierra la pestaña de escena actual (o la escena indicada). Los cambios sin guardar se guardan primero si save=true (por defecto); con save=false se descartan. | — |
| `scene_create` | Crea una escena nueva con un nodo raíz del tipo indicado (por defecto Node2D llamado Root). | `path` |
| `scene_get_changes` | Informa de las escenas abiertas, los cambios sin guardar y el estado de ejecución. | — |
| `scene_get_tree` | Devuelve el árbol de nodos de la escena abierta (nombre, clase, hijos). | — |
| `scene_instantiate` | Instancia una PackedScene dentro de la escena abierta. | `scene_path` |
| `scene_list` | Lista todas las escenas (.tscn) del proyecto, cuál es la principal y cuáles están abiertas. | — |
| `scene_open` | Abre una escena en el editor como pestaña activa. | `path` |
| `scene_run` | Ejecuta la escena actual (o la escena indicada) en el editor. | — |
| `scene_save` | Guarda la escena abierta. | — |
| `scene_set_main_scene` | Fija la escena principal del proyecto (application/run/main_scene). | `path` |
| `scene_stop` | Detiene el juego en ejecución. | — |

### Nodos (14)

| Herramienta | Qué hace | Parámetros obligatorios |
| --- | --- | --- |
| `node_call_method` | Llama a un método de un nodo con argumentos JSON. | `path`, `method` |
| `node_connect_signal` | Conecta una señal de un nodo a un método de otro nodo (la conexión se guarda con la escena). | `path`, `signal`, `target`, `method` |
| `node_create` | Añade un nodo a la escena abierta bajo un padre (por defecto la raíz). | `name`, `type` |
| `node_delete` | Elimina un nodo de la escena abierta por su ruta. | `path` |
| `node_disconnect_signal` | Desconecta una conexión de señal entre dos nodos. | `path`, `signal`, `target`, `method` |
| `node_duplicate` | Duplica un nodo (con hijos, scripts y señales) bajo el mismo u otro padre. | `path` |
| `node_get_property` | Lee una propiedad de un nodo de la escena abierta. | `path`, `property` |
| `node_list_properties` | Lista los nombres de propiedades de un nodo (y sus valores actuales cuando son serializables). | `path` |
| `node_list_signals` | Lista las señales de un nodo y sus conexiones actuales. | `path` |
| `node_move_child` | Reordena un nodo entre sus hermanos (índice de hermano). | `path`, `index` |
| `node_rename` | Renombra un nodo (los caracteres inválidos se sane; las colisiones entre hermanos llevan un sufijo numérico). | `path`, `new_name` |
| `node_reparent` | Mueve un nodo a otro padre, opcionalmente conservando su transformada global. | `path`, `new_parent` |
| `node_set_property` | Escribe una propiedad de un nodo de la escena abierta. | `path`, `property`, `value` |
| `node_set_script` | Asocia un script a un nodo. | `path`, `script_path` |

### Scripts (5)

| Herramienta | Qué hace | Parámetros obligatorios |
| --- | --- | --- |
| `script_check` | Valida un archivo GDScript: lo parsea y reporta errores con número de línea. | `path` |
| `script_list` | Lista los archivos GDScript bajo un directorio. | — |
| `script_read` | Lee un archivo GDScript con números de línea (paginado). | `path` |
| `script_run_snippet` | Ejecuta una expresión GDScript corta en el contexto del editor (con un binding de `EditorInterface`); para consultas rápidas, no trabajo pesado. | `code` |
| `script_write` | Escribe un archivo GDScript (crea o sobrescribe). | `path`, `content` |

### Editor (10)

| Herramienta | Qué hace | Parámetros obligatorios |
| --- | --- | --- |
| `editor_get_class_info` | Introspección de ClassDB: métodos, propiedades y señales de una clase. | `class_name` |
| `editor_get_info` | Versión de Godot, ruta del proyecto, estado de ejecución y escena abierta. | — |
| `editor_get_selection` | Devuelve los nodos seleccionados actualmente en el editor. | — |
| `editor_redo` | Rehace la última acción deshecha del editor. | — |
| `editor_refresh_filesystem` | Fuerza un reescaneo del sistema de archivos (tras añadir archivos desde fuera del editor). | — |
| `editor_reload_scene` | Recarga la escena abierta desde disco, descartando los cambios sin guardar. | — |
| `editor_save_all` | Guarda todas las escenas actualmente abiertas. | — |
| `editor_screenshot` | Captura el viewport del editor como PNG (base64). view: "2d" (por defecto) o "3d"; elige la pantalla principal antes de capturar. | — |
| `editor_set_selection` | Selecciona nodos en el editor (reemplaza la selección actual). | `nodes` |
| `editor_undo` | Deshace la última acción del historial de undo del editor (acciones de la UI del editor; las ediciones vía MCP no pasan por él). | — |

### Proyecto (9)

| Herramienta | Qué hace | Parámetros obligatorios |
| --- | --- | --- |
| `project_add_autoload` | Registra un singleton autoload. | `name`, `path` |
| `project_add_input_action` | Añade una acción de entrada (o asocia otro evento a una existente) y guarda project.godot. Tipo de evento: key \| mouse \| joypad_button \| joypad_motion. | `action`, `event` |
| `project_find_missing_resources` | Escanea texto .tscn/.tres/.gd buscando referencias res:// que apuntan a archivos inexistentes. | — |
| `project_get_input_map` | Lista el input map del proyecto: acciones, deadzones y eventos asociados. | — |
| `project_get_setting` | Lee un ajuste del proyecto (ProjectSettings). | `key` |
| `project_list_autoloads` | Lista los singleton autoload. | — |
| `project_remove_autoload` | Elimina un singleton autoload. | `name` |
| `project_remove_input_action` | Elimina una acción del input map del proyecto. | `action` |
| `project_set_setting` | Escribe un ajuste del proyecto y guarda project.godot. Los strings se parsean con str_to_var, p.ej. `Vector2(10, 5)` o `"hola"` para valores con tipo. | `key`, `value` |

### Agente de runtime (2)

| Herramienta | Qué hace | Parámetros obligatorios |
| --- | --- | --- |
| `runtime_agent_install` | Añade el autoload GodotMCPRuntime al proyecto para que cada ejecución del juego se conecte al hub de runtime. Surte efecto en la siguiente ejecución (F5 o scene.run). | — |
| `runtime_agent_uninstall` | Elimina el autoload GodotMCPRuntime del proyecto. | — |

## Tiles: TileSet, TileMapLayer, autotile y Better Terrain

Los cuatro grupos de tiles se reparten el trabajo para que no tengas que adivinar cuál usar. Primero el modelo mental de Godot, luego cada grupo.

### El modelo mental

- Un **TileSet** es un *recurso* (`.tres`): guarda la textura (cortada en **fuentes de atlas**, cada una con su `source_id`), cómo se recorta en **tiles**, y los datos por tile: colisión, navegación, oclusión, animaciones, datos personalizados y asignaciones de terreno. No vive en ninguna escena.
- Un **TileMapLayer** es un *nodo* de la escena: dibuja **celdas** `(x, y)` y cada celda apunta a un tile de su TileSet por `(source_id, atlas_x, atlas_y, alternative)`. El mapa dibujado vive aquí, no en el TileSet. Puedes tener varias capas (suelo, decoración, objetos) compartiendo un mismo TileSet.
- Los **terrenos** (autotiling) son una capa *lógica* sobre el TileSet: defines qué terreno representa cada tile y **cómo conecta con sus vecinos** (los *bits de conexión* o *peering bits*), y al pintar con un terreno el motor/solver elige el tile cuyo encaje coincide con los vecinos pintados.

### Los cuatro grupos y cuándo usar cada uno

| Quiero... | Grupo | Necesita |
| --- | --- | --- |
| Crear o editar el TileSet: atlas, tiles, colisión por tile, animaciones, patrones | `tileset` | Solo archivos (35 de sus 35 herramientas operan sobre `.tres` guardados) |
| Pintar, leer, reemplazar o borrar celdas concretas de un mapa | `tilemap` | Editor con escena abierta (para leer, también archivos) |
| Que Godot elija el tile según los vecinos (terrenos **nativos**) | `autotile` | `tileset` para definir + editor para pintar |
| Lo mismo pero con el addon **Better Terrain** (categorías, simetría, `match_vertices`) | `better_terrain` | El addon instalado; sin él responde `UNSUPPORTED` |

### Receta completa: de cero a terreno pintado

Paso a paso con las llamadas reales (los parámetros obligatorios están en las tablas de abajo):

**1. Crear el TileSet con una fuente de atlas y un tile por región:**

```json
> tileset_create {"path": "res://tiles/main.tres", "tile_size": [16, 16], "texture": "res://tiles/tileset.png", "create_tiles": true}
```

**2. Añadirle una capa de física (para que los tiles colisionen):**

```json
> tileset_layer_add {"path": "res://tiles/main.tres", "kind": "physics", "collision_layer": 1}
```

**3. Crear la capa del mapa en la escena usando ese TileSet:**

```json
> tilemap_layer_create {"name": "Ground", "parent": "World", "tile_set": "res://tiles/main.tres"}
```

**4. Pintar celdas sueltas o bloques (dibujo normal, sin terreno):**

```json
> tilemap_cells_set {"node": "World/Ground", "cells": [{"x": 0, "y": 0, "source_id": 0, "atlas_x": 2, "atlas_y": 5}]}
```

**5. Autotiling con los terrenos nativos — definir el conjunto de terrenos:**

```json
> autotile_set_add {"path": "res://tiles/main.tres", "terrains": ["Grass", "Dirt"]}
```

**6. Asignar un bloque de tiles al terreno de golpe (blob 3x3 con la conexión estándar: centro, bordes, esquinas):**

```json
> autotile_assign_blob {"path": "res://tiles/main.tres", "terrain_set": 0, "terrain": 0, "rect": {"x": 0, "y": 0, "w": 3, "h": 3}}
```

**7. Pintar con el terreno — Godot elige el tile que encaja con los vecinos:**

```json
> autotile_paint_connect {"node": "World/Ground", "terrain_set": 0, "terrain": 0, "cells": [[0, 0], [1, 0], [2, 0]]}
```

Con **Better Terrain** los pasos 5-7 son equivalentes (`better_terrain_terrain_add`, `better_terrain_assign_blob`, `better_terrain_cells_set`), con la ventaja de categorías (un terreno puede emparejar *como* otro), simetría por tile y `match_vertices`. El parámetro `index` de pintado acepta el **nombre** del terreno (`"Grass"`), no solo el índice:

```json
> better_terrain_terrain_add {"path": "res://tiles/main.tres", "name": "Grass", "type": "match_tiles"}
```

```json
> better_terrain_assign_blob {"path": "res://tiles/main.tres", "index": 0, "rect": {"x": 0, "y": 0, "w": 3, "h": 3}}
```

```json
> better_terrain_cells_set {"node": "World/Ground", "index": "Grass", "cells": [[0, 0], [1, 0]]}
```

### Parámetros de las 99 herramientas de tiles

Referencia completa por grupo (todas las tablas, con tipo, obligatoriedad y descripción de cada parámetro):


### Grupo `tileset` — recursos TileSet (35)

#### `tileset_create`

Crea un archivo de recurso TileSet nuevo, opcionalmente con una primera fuente de atlas (y un tile por región del atlas cuando create_tiles=true). Falla si el archivo ya existe.

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | TileSet resource path (res://...tres) |
| `tile_size` | cualquier valor | no | [width, height], default [16, 16] |
| `tile_shape` | cualquier valor | no | square (default), isometric, half_offset_square or hexagon |
| `tile_layout` | cualquier valor | no | stacked (default), stacked_offset, stairs_right, stairs_down, diamond_right or diamond_down |
| `tile_offset_axis` | cualquier valor | no | horizontal (default) or vertical |
| `texture` | string | no | texture of a first atlas source |
| `region_size` | cualquier valor | no | atlas region [w, h], default: tile_size |
| `margins` | cualquier valor | no | [w, h], default [0, 0] |
| `separation` | cualquier valor | no | [w, h], default [0, 0] |
| `source_id` | integer | no | id of the new source (default: next free) |
| `create_tiles` | boolean | no (por defecto false) | — |

#### `tileset_delete`

Borra un archivo de recurso TileSet del proyecto. · ⚠️ destructivo

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | TileSet resource path (res://...tres) |

#### `tileset_duplicate`

Copia un archivo TileSet tal como está guardado en disco a una nueva ruta.

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | TileSet resource path (res://...tres) |
| `new_path` | string | **sí** | res:// path of the copy |

#### `tileset_layer_add`

Añade una capa a un TileSet. kind: physics (collision_layer, collision_mask, priority, physics_material), occlusion (light_mask, sdf_collision), navigation (máscara de bits de capas) o custom_data (name, type).

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | TileSet resource path (res://...tres) |
| `save` | boolean | no (por defecto true) | save the resource after the change |
| `kind` | string | **sí** | physics, occlusion, navigation or custom_data |
| `position` | integer | no | insert at this index (default: end) |
| `collision_layer` | integer | no | — |
| `collision_mask` | integer | no | — |
| `priority` | number | no | — |
| `physics_material` | string | no | PhysicsMaterial resource path |
| `light_mask` | integer | no | — |
| `sdf_collision` | boolean | no | — |
| `layers` | integer | no | navigation layers bitmask |
| `name` | string | no | custom data layer name |
| `type` | cualquier valor | no | custom data value type: int, float, string, bool, Vector2, Vector2i, Color... |

#### `tileset_layer_move`

Reordena una capa de un TileSet (de un tipo dado) a otro índice.

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | TileSet resource path (res://...tres) |
| `save` | boolean | no (por defecto true) | save the resource after the change |
| `kind` | string | **sí** | — |
| `layer` | integer | **sí** | — |
| `to` | integer | **sí** | — |

#### `tileset_layer_remove`

Elimina una capa de un TileSet por tipo e índice (los datos de tile de esa capa se pierden). · ⚠️ destructivo

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | TileSet resource path (res://...tres) |
| `save` | boolean | no (por defecto true) | save the resource after the change |
| `kind` | string | **sí** | — |
| `layer` | integer | **sí** | — |

#### `tileset_layer_update`

Actualiza una capa de un TileSet con los mismos parámetros que layer_add para su tipo. Devuelve las propiedades aplicadas.

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | TileSet resource path (res://...tres) |
| `save` | boolean | no (por defecto true) | save the resource after the change |
| `kind` | string | **sí** | — |
| `layer` | integer | **sí** | — |
| `collision_layer` | integer | no | — |
| `collision_mask` | integer | no | — |
| `priority` | number | no | — |
| `physics_material` | string | no | — |
| `light_mask` | integer | no | — |
| `sdf_collision` | boolean | no | — |
| `layers` | integer | no | — |
| `name` | string | no | — |
| `type` | cualquier valor | no | — |

#### `tileset_list`

Lista los recursos TileSet (.tres/.res) bajo un directorio: tamaño de tile y número de fuentes, tiles, capas de física y conjuntos de terrenos. · 🔎 solo lectura

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | TileSet resource path (res://...tres) |
| `dir` | string | no (por defecto `res://`) | — |

#### `tileset_pattern_add`

Guarda un patrón en un TileSet: cells como [{x, y, source_id, atlas_x, atlas_y, alternative}].

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | TileSet resource path (res://...tres) |
| `save` | boolean | no (por defecto true) | save the resource after the change |
| `cells` | array | **sí** | [{x, y, source_id, atlas_x, atlas_y, alternative}, ...] |
| `index` | integer | no | insert at this index (default: end) |

#### `tileset_pattern_remove`

Elimina un patrón de un TileSet por índice. · ⚠️ destructivo

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | TileSet resource path (res://...tres) |
| `save` | boolean | no (por defecto true) | save the resource after the change |
| `index` | integer | **sí** | — |

#### `tileset_patterns_list`

Lista los patrones guardados en un TileSet (grupos de tiles que la paleta coloca de una vez). · 🔎 solo lectura

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | TileSet resource path (res://...tres) |

#### `tileset_read`

Lee un TileSet: forma y layout, cada fuente de atlas con sus tiles, capas de física/oclusión/navegación/datos personalizados, conjuntos de terrenos y número de patrones. · 🔎 solo lectura

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | TileSet resource path (res://...tres) |

#### `tileset_source_add`

Añade una fuente de atlas (una textura cortada en regiones de tile) a un TileSet.

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | TileSet resource path (res://...tres) |
| `save` | boolean | no (por defecto true) | save the resource after the change |
| `texture` | string | **sí** | texture resource path |
| `region_size` | cualquier valor | no | region [w, h], default: the TileSet tile_size |
| `margins` | cualquier valor | no | [w, h], default [0, 0] |
| `separation` | cualquier valor | no | [w, h], default [0, 0] |
| `use_texture_padding` | boolean | no (por defecto true) | — |
| `source_id` | integer | no | id of the new source (default: next free) |
| `create_tiles` | boolean | no (por defecto false) | create one tile per atlas region |

#### `tileset_source_read`

Lee una fuente de atlas: textura, márgenes, separación, tamaño de región, tamaño de rejilla y sus tiles. · 🔎 solo lectura

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | TileSet resource path (res://...tres) |
| `source_id` | integer | **sí** | atlas source id |
| `x` | integer | no | atlas column of the tile (its top-left cell) |
| `y` | integer | no | atlas row of the tile (its top-left cell) |
| `alt_id` | integer | no (por defecto 0) | alternative tile id (0 = the base tile) |

#### `tileset_source_remove`

Elimina una fuente y todos sus tiles de un TileSet. · ⚠️ destructivo

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | TileSet resource path (res://...tres) |
| `save` | boolean | no (por defecto true) | save the resource after the change |
| `source_id` | integer | **sí** | atlas source id |
| `x` | integer | no | atlas column of the tile (its top-left cell) |
| `y` | integer | no | atlas row of the tile (its top-left cell) |
| `alt_id` | integer | no (por defecto 0) | alternative tile id (0 = the base tile) |

#### `tileset_source_update`

Cambia la textura, tamaño de región, márgenes, separación, padding de textura o id de una fuente de atlas. Se rechaza si los tiles ya no caben en la textura salvo que clear_outside=true los elimine (Godot descarta esos tiles al recargar el archivo).

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | TileSet resource path (res://...tres) |
| `save` | boolean | no (por defecto true) | save the resource after the change |
| `source_id` | integer | **sí** | atlas source id |
| `x` | integer | no | atlas column of the tile (its top-left cell) |
| `y` | integer | no | atlas row of the tile (its top-left cell) |
| `alt_id` | integer | no (por defecto 0) | alternative tile id (0 = the base tile) |
| `texture` | string | no | — |
| `region_size` | cualquier valor | no | [w, h] |
| `margins` | cualquier valor | no | [w, h] |
| `separation` | cualquier valor | no | [w, h] |
| `use_texture_padding` | boolean | no | — |
| `new_id` | integer | no | give the source a new id |
| `clear_outside` | boolean | no (por defecto false) | remove tiles that no longer fit the texture |

#### `tileset_tile_add_alternative`

Crea un tile alternativo (una variante de un tile: volteado, teñido, con otra colisión...). Devuelve su id.

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | TileSet resource path (res://...tres) |
| `save` | boolean | no (por defecto true) | save the resource after the change |
| `source_id` | integer | **sí** | atlas source id |
| `x` | integer | no | atlas column of the tile (its top-left cell) |
| `y` | integer | no | atlas row of the tile (its top-left cell) |
| `alt_id` | integer | no | id of the new alternative (default: next free) |
| `flip_h` | boolean | no (por defecto false) | — |
| `flip_v` | boolean | no (por defecto false) | — |
| `transpose` | boolean | no (por defecto false) | — |
| `properties` | object | no | tile_update properties for the new alternative |

#### `tileset_tile_add_collision`

Añade un polígono de colisión a un tile en una capa de física.

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | TileSet resource path (res://...tres) |
| `save` | boolean | no (por defecto true) | save the resource after the change |
| `source_id` | integer | **sí** | atlas source id |
| `x` | integer | no | atlas column of the tile (its top-left cell) |
| `y` | integer | no | atlas row of the tile (its top-left cell) |
| `alt_id` | integer | no (por defecto 0) | alternative tile id (0 = the base tile) |
| `layer` | integer | **sí** | physics layer index |
| `points` | array | **sí** | [[x, y], ...] in pixels relative to the tile |
| `one_way` | boolean | no (por defecto false) | — |
| `one_way_margin` | number | no (por defecto 1.0) | — |

#### `tileset_tile_clear_custom_data`

Restablece un dato personalizado de un tile al valor por defecto del tipo de su capa (`layer` es el nombre o índice de la capa). Godot conserva el hueco, así que esto es lo más cercano a una eliminación que ofrece el motor.

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | TileSet resource path (res://...tres) |
| `save` | boolean | no (por defecto true) | save the resource after the change |
| `source_id` | integer | **sí** | atlas source id |
| `x` | integer | no | atlas column of the tile (its top-left cell) |
| `y` | integer | no | atlas row of the tile (its top-left cell) |
| `alt_id` | integer | no (por defecto 0) | alternative tile id (0 = the base tile) |
| `layer` | cualquier valor | **sí** | custom data layer name or index |

#### `tileset_tile_create`

Crea un tile en una fuente de atlas en unas coordenadas de atlas (su celda superior izquierda), opcionalmente abarcando w x h celdas.

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | TileSet resource path (res://...tres) |
| `save` | boolean | no (por defecto true) | save the resource after the change |
| `source_id` | integer | **sí** | atlas source id |
| `x` | integer | no | atlas column of the tile (its top-left cell) |
| `y` | integer | no | atlas row of the tile (its top-left cell) |
| `alt_id` | integer | no (por defecto 0) | alternative tile id (0 = the base tile) |
| `w` | integer | no (por defecto 1) | size in cells |
| `h` | integer | no (por defecto 1) | size in cells |

#### `tileset_tile_create_region`

Crea un tile en cada celda libre de un rectángulo del atlas (w x h celdas empezando en x, y).

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | TileSet resource path (res://...tres) |
| `save` | boolean | no (por defecto true) | save the resource after the change |
| `source_id` | integer | **sí** | atlas source id |
| `x` | integer | no | atlas column of the tile (its top-left cell) |
| `y` | integer | no | atlas row of the tile (its top-left cell) |
| `alt_id` | integer | no (por defecto 0) | alternative tile id (0 = the base tile) |
| `w` | integer | no | width in cells |
| `h` | integer | no | height in cells |

#### `tileset_tile_move`

Mueve un tile a otras coordenadas de atlas, opcionalmente cambiando su tamaño en celdas.

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | TileSet resource path (res://...tres) |
| `save` | boolean | no (por defecto true) | save the resource after the change |
| `source_id` | integer | **sí** | atlas source id |
| `x` | integer | no | atlas column of the tile (its top-left cell) |
| `y` | integer | no | atlas row of the tile (its top-left cell) |
| `alt_id` | integer | no (por defecto 0) | alternative tile id (0 = the base tile) |
| `new_x` | integer | **sí** | — |
| `new_y` | integer | **sí** | — |
| `w` | integer | no | new size in cells |
| `h` | integer | no | — |

#### `tileset_tile_read`

Lee todo sobre un tile: flags de render, animación, polígonos de colisión, navegación, oclusores, datos personalizados y su asignación de terreno con bits de conexión (peering). · 🔎 solo lectura

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | TileSet resource path (res://...tres) |
| `source_id` | integer | **sí** | atlas source id |
| `x` | integer | no | atlas column of the tile (its top-left cell) |
| `y` | integer | no | atlas row of the tile (its top-left cell) |
| `alt_id` | integer | no (por defecto 0) | alternative tile id (0 = the base tile) |

#### `tileset_tile_remove`

Elimina un tile y sus tiles alternativos de una fuente de atlas. · ⚠️ destructivo

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | TileSet resource path (res://...tres) |
| `save` | boolean | no (por defecto true) | save the resource after the change |
| `source_id` | integer | **sí** | atlas source id |
| `x` | integer | no | atlas column of the tile (its top-left cell) |
| `y` | integer | no | atlas row of the tile (its top-left cell) |
| `alt_id` | integer | no (por defecto 0) | alternative tile id (0 = the base tile) |

#### `tileset_tile_remove_alternative`

Elimina un tile alternativo por id (el tile base, id 0, no se puede eliminar). · ⚠️ destructivo

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | TileSet resource path (res://...tres) |
| `save` | boolean | no (por defecto true) | save the resource after the change |
| `source_id` | integer | **sí** | atlas source id |
| `x` | integer | no | atlas column of the tile (its top-left cell) |
| `y` | integer | no | atlas row of the tile (its top-left cell) |
| `alt_id` | integer | **sí** | alternative tile id (0 = the base tile) |

#### `tileset_tile_remove_collision`

Elimina un polígono de colisión (polygon_index) o todos los de un tile en una capa de física.

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | TileSet resource path (res://...tres) |
| `save` | boolean | no (por defecto true) | save the resource after the change |
| `source_id` | integer | **sí** | atlas source id |
| `x` | integer | no | atlas column of the tile (its top-left cell) |
| `y` | integer | no | atlas row of the tile (its top-left cell) |
| `alt_id` | integer | no (por defecto 0) | alternative tile id (0 = the base tile) |
| `layer` | integer | **sí** | physics layer index |
| `polygon_index` | integer | no | omit to remove every polygon |

#### `tileset_tile_set_alternative_id`

Cambia el id de un tile alternativo.

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | TileSet resource path (res://...tres) |
| `save` | boolean | no (por defecto true) | save the resource after the change |
| `source_id` | integer | **sí** | atlas source id |
| `x` | integer | no | atlas column of the tile (its top-left cell) |
| `y` | integer | no | atlas row of the tile (its top-left cell) |
| `alt_id` | integer | **sí** | alternative tile id (0 = the base tile) |
| `new_id` | integer | **sí** | — |

#### `tileset_tile_set_animation`

Convierte un tile en animado: fotogramas dispuestos en el atlas (columns, frames_count, separation), duraciones, velocidad y modo. frames_count=0 quita la animación.

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | TileSet resource path (res://...tres) |
| `save` | boolean | no (por defecto true) | save the resource after the change |
| `source_id` | integer | **sí** | atlas source id |
| `x` | integer | no | atlas column of the tile (its top-left cell) |
| `y` | integer | no | atlas row of the tile (its top-left cell) |
| `alt_id` | integer | no (por defecto 0) | alternative tile id (0 = the base tile) |
| `columns` | integer | no (por defecto 0) | frames per row in the atlas; 0 = all frames in one row |
| `frames_count` | integer | **sí** | — |
| `frame_durations` | array | no | one duration in seconds per frame |
| `speed` | number | no | playback speed multiplier |
| `mode` | cualquier valor | no | default or random_start_times |
| `separation` | cualquier valor | no | [w, h] between frames |

#### `tileset_tile_set_collision`

Reemplaza todos los polígonos de colisión de un tile en una capa de física. polygons: una entrada por polígono, cada una una lista de puntos [x, y] en píxeles relativos al tile, o {points, one_way, one_way_margin}. Una lista vacía quita la colisión.

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | TileSet resource path (res://...tres) |
| `save` | boolean | no (por defecto true) | save the resource after the change |
| `source_id` | integer | **sí** | atlas source id |
| `x` | integer | no | atlas column of the tile (its top-left cell) |
| `y` | integer | no | atlas row of the tile (its top-left cell) |
| `alt_id` | integer | no (por defecto 0) | alternative tile id (0 = the base tile) |
| `layer` | integer | **sí** | physics layer index |
| `polygons` | array | **sí** | [[[x, y], ...], ...] |

#### `tileset_tile_set_custom_data`

Fija un valor de dato personalizado de un tile. `layer` es el nombre o índice de la capa de datos personalizados; el valor debe coincidir con el tipo de la capa.

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | TileSet resource path (res://...tres) |
| `save` | boolean | no (por defecto true) | save the resource after the change |
| `source_id` | integer | **sí** | atlas source id |
| `x` | integer | no | atlas column of the tile (its top-left cell) |
| `y` | integer | no | atlas row of the tile (its top-left cell) |
| `alt_id` | integer | no (por defecto 0) | alternative tile id (0 = the base tile) |
| `layer` | cualquier valor | **sí** | custom data layer name or index |
| `value` | cualquier valor | **sí** | — |

#### `tileset_tile_set_navigation`

Fija el polígono de navegación de un tile en una capa de navegación desde contornos (cada uno una lista de puntos [x, y] en píxeles relativos al tile). Una lista vacía lo elimina.

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | TileSet resource path (res://...tres) |
| `save` | boolean | no (por defecto true) | save the resource after the change |
| `source_id` | integer | **sí** | atlas source id |
| `x` | integer | no | atlas column of the tile (its top-left cell) |
| `y` | integer | no | atlas row of the tile (its top-left cell) |
| `alt_id` | integer | no (por defecto 0) | alternative tile id (0 = the base tile) |
| `layer` | integer | **sí** | navigation layer index |
| `outlines` | array | **sí** | [[[x, y], ...], ...]; a single [[x, y], ...] is one outline |

#### `tileset_tile_set_occluder`

Fija el polígono oclusor de luz de un tile en una capa de oclusión desde puntos [x, y] en píxeles relativos al tile. Una lista vacía lo elimina.

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | TileSet resource path (res://...tres) |
| `save` | boolean | no (por defecto true) | save the resource after the change |
| `source_id` | integer | **sí** | atlas source id |
| `x` | integer | no | atlas column of the tile (its top-left cell) |
| `y` | integer | no | atlas row of the tile (its top-left cell) |
| `alt_id` | integer | no (por defecto 0) | alternative tile id (0 = the base tile) |
| `layer` | integer | **sí** | occlusion layer index |
| `points` | array | **sí** | [[x, y], ...] |
| `cull_mode` | integer | no (por defecto 0) | OccluderPolygon2D cull mode: 0 disabled, 1 clockwise, 2 counter-clockwise |

#### `tileset_tile_update`

Fija propiedades de render de un tile o alternativo: flip_h, flip_v, transpose, modulate, z_index, y_sort_origin, probability, texture_origin, material (ruta de recurso).

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | TileSet resource path (res://...tres) |
| `save` | boolean | no (por defecto true) | save the resource after the change |
| `source_id` | integer | **sí** | atlas source id |
| `x` | integer | no | atlas column of the tile (its top-left cell) |
| `y` | integer | no | atlas row of the tile (its top-left cell) |
| `alt_id` | integer | no (por defecto 0) | alternative tile id (0 = the base tile) |
| `properties` | object | **sí** | {property: value} |

#### `tileset_tiles_list`

Lista los tiles de una fuente de atlas: coordenadas de atlas, tamaño en celdas e ids alternativos. Úsala para elegir tiles antes de pintar. · 🔎 solo lectura

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | TileSet resource path (res://...tres) |
| `source_id` | integer | **sí** | atlas source id |
| `x` | integer | no | atlas column of the tile (its top-left cell) |
| `y` | integer | no | atlas row of the tile (its top-left cell) |
| `alt_id` | integer | no (por defecto 0) | alternative tile id (0 = the base tile) |

#### `tileset_update`

Fija propiedades de primer nivel de un TileSet (tile_size, tile_shape, tile_layout, tile_offset_axis, uv_clipping, resource_name). Las propiedades desconocidas y los valores rechazados se listan en `failed`.

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | TileSet resource path (res://...tres) |
| `save` | boolean | no (por defecto true) | save the resource after the change |
| `properties` | object | **sí** | {property: value}; tile_shape, tile_layout and tile_offset_axis accept their names |

### Grupo `tilemap` — nodos TileMapLayer y celdas (21)

#### `tilemap_cell_get`

Lee una celda: qué tile contiene (fuente, coordenadas de atlas, alternativo) o empty: true. · 🔎 solo lectura · 🖥️ requiere editor

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `node` | string | **sí** | TileMapLayer path relative to the root of the open scene ("." when the root is the layer) |
| `x` | integer | no | — |
| `y` | integer | no | — |
| `coords` | array de integer | no | — |

#### `tilemap_cell_set`

Pinta una celda con un tile. · 🖥️ requiere editor

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `node` | string | **sí** | TileMapLayer path relative to the root of the open scene ("." when the root is the layer) |
| `x` | integer | no | — |
| `y` | integer | no | — |
| `coords` | array de integer | no | — |
| `source_id` | integer | **sí** | atlas source id in the layer's TileSet |
| `atlas_x` | integer | **sí** | tile column in the atlas source |
| `atlas_y` | integer | **sí** | tile row in the atlas source |
| `alternative` | integer | no (por defecto 0) | alternative tile id (flipped tiles need an alternative: tileset.tile_add_alternative) |

#### `tilemap_cells_read`

Lista las celdas usadas de un TileMapLayer (opcionalmente dentro de un rect o de una fuente); x, y, source_id, atlas_x, atlas_y, alternative por celda. · 🔎 solo lectura · 🖥️ requiere editor

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `node` | string | **sí** | TileMapLayer path relative to the root of the open scene ("." when the root is the layer) |
| `rect` | object | no | — |
| `source_id` | integer | no | — |
| `limit` | integer | no (por defecto 5000) | — |

#### `tilemap_cells_set`

Pinta muchas celdas a la vez: cells = [{x, y, source_id, atlas_x, atlas_y, alternative}]. No se pinta nada si una entrada es inválida. · 🖥️ requiere editor

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `node` | string | **sí** | TileMapLayer path relative to the root of the open scene ("." when the root is the layer) |
| `cells` | array de object | **sí** | — |

#### `tilemap_clear`

Vacía todas las celdas de un TileMapLayer. · ⚠️ destructivo · 🖥️ requiere editor

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `node` | string | **sí** | TileMapLayer path relative to the root of the open scene ("." when the root is the layer) |

#### `tilemap_erase_cells`

Vacía una lista de celdas: cells = [[x, y], ...]. · 🖥️ requiere editor

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `node` | string | **sí** | TileMapLayer path relative to the root of the open scene ("." when the root is the layer) |
| `cells` | array | **sí** | — |

#### `tilemap_erase_rect`

Vacía todas las celdas de un rectángulo: rect = {x, y, w, h}. · 🖥️ requiere editor

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `node` | string | **sí** | TileMapLayer path relative to the root of the open scene ("." when the root is the layer) |
| `rect` | object | **sí** | — |

#### `tilemap_layer_create`

Añade un TileMapLayer a la escena abierta. · 🖥️ requiere editor

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `name` | string | **sí** | — |
| `parent` | string | no (por defecto `.`) | — |
| `tile_set` | string | no | TileSet resource path (res://...tres) |
| `properties` | object | no | TileMapLayer properties set after creation, e.g. position, z_index, modulate |

#### `tilemap_layer_delete`

Elimina un TileMapLayer de la escena abierta (sus celdas se pierden). · ⚠️ destructivo · 🖥️ requiere editor

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `node` | string | **sí** | TileMapLayer path relative to the root of the open scene ("." when the root is the layer) |

#### `tilemap_layer_duplicate`

Duplica un TileMapLayer con sus celdas y nodos hijos. · 🖥️ requiere editor

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `node` | string | **sí** | TileMapLayer path relative to the root of the open scene ("." when the root is the layer) |
| `new_name` | string | no | — |
| `parent` | string | no | where to add the copy (default: next to the original) |
| `position` | array de number | no | [x, y] of the copy |

#### `tilemap_layer_read`

Lee un TileMapLayer: su TileSet, flags de visibilidad y render, número de celdas, rect usado y celdas por fuente. · 🔎 solo lectura · 🖥️ requiere editor

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `node` | string | **sí** | TileMapLayer path relative to the root of the open scene ("." when the root is the layer) |

#### `tilemap_layer_update`

Cambia un TileMapLayer: le asigna su TileSet y/o fija propiedades (position, modulate, z_index, enabled, y_sort_enabled, rendering_quadrant_size...). · 🖥️ requiere editor

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `node` | string | **sí** | TileMapLayer path relative to the root of the open scene ("." when the root is the layer) |
| `tile_set` | string | no | TileSet resource path; "" to remove the current one |
| `properties` | object | no | — |

#### `tilemap_layers_list`

Lista los nodos TileMapLayer de la escena abierta. · 🔎 solo lectura · 🖥️ requiere editor

_Sin parámetros._

#### `tilemap_list`

Lista todos los nodos TileMapLayer de las escenas guardadas del proyecto (o de una escena) con su TileSet y número de celdas. · 🔎 solo lectura

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `scene` | string | no | limit to this scene (res://...tscn) |

#### `tilemap_paint_line`

Dibuja una línea recta de celdas entre dos celdas con un tile: from = [x, y], to = [x, y]. · 🖥️ requiere editor

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `node` | string | **sí** | TileMapLayer path relative to the root of the open scene ("." when the root is the layer) |
| `from` | array de integer | **sí** | — |
| `to` | array de integer | **sí** | — |
| `source_id` | integer | **sí** | atlas source id in the layer's TileSet |
| `atlas_x` | integer | **sí** | tile column in the atlas source |
| `atlas_y` | integer | **sí** | tile row in the atlas source |
| `alternative` | integer | no (por defecto 0) | alternative tile id (flipped tiles need an alternative: tileset.tile_add_alternative) |

#### `tilemap_paint_pattern`

Coloca un grupo de tiles a la vez: pattern = [{x, y, source_id, atlas_x, atlas_y, alternative}] con x, y relativos entre sí, colocado con su celda superior izquierda en x, y. · 🖥️ requiere editor

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `node` | string | **sí** | TileMapLayer path relative to the root of the open scene ("." when the root is the layer) |
| `x` | integer | **sí** | — |
| `y` | integer | **sí** | — |
| `pattern` | array de object | **sí** | — |

#### `tilemap_paint_rect`

Rellena un rectángulo de celdas con un tile: rect = {x, y, w, h} o x, y, w, h. · 🖥️ requiere editor

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `node` | string | **sí** | TileMapLayer path relative to the root of the open scene ("." when the root is the layer) |
| `rect` | object | no | — |
| `x` | integer | no | — |
| `y` | integer | no | — |
| `w` | integer | no | — |
| `h` | integer | no | — |
| `source_id` | integer | **sí** | atlas source id in the layer's TileSet |
| `atlas_x` | integer | **sí** | tile column in the atlas source |
| `atlas_y` | integer | **sí** | tile row in the atlas source |
| `alternative` | integer | no (por defecto 0) | alternative tile id (flipped tiles need an alternative: tileset.tile_add_alternative) |

#### `tilemap_pattern_place`

Estampa un patrón guardado en el TileSet de la capa (ver tileset.pattern_add): índice del patrón (o -1 = último) colocado con su celda superior izquierda en x, y. · 🖥️ requiere editor

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `node` | string | **sí** | TileMapLayer path relative to the root of the open scene ("." when the root is the layer) |
| `x` | integer | **sí** | — |
| `y` | integer | **sí** | — |
| `pattern` | integer | no | pattern index in the layer's TileSet (tileset.patterns_list); -1 = the last one |

#### `tilemap_read`

Lee las celdas de un TileMapLayer directamente de un archivo de escena guardado: x, y, source_id, atlas_x, atlas_y, alternative por celda. · 🔎 solo lectura

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `scene` | string | **sí** | — |
| `node` | string | **sí** | — |
| `rect` | object | no | — |
| `limit` | integer | no (por defecto 5000) | — |

#### `tilemap_replace_tile`

Reemplaza cada celda que contiene un tile por otro (para cambiar un tile por su variante); omite from.alternative o from.atlas_x/atlas_y para coincidir con cualquiera. · 🖥️ requiere editor

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `node` | string | **sí** | TileMapLayer path relative to the root of the open scene ("." when the root is the layer) |
| `from` | object | **sí** | — |
| `to` | object | **sí** | — |

#### `tilemap_stats`

Por escena: cuántas celdas usan sus nodos TileMapLayer. · 🔎 solo lectura

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `scene` | string | no | — |

### Grupo `autotile` — terrenos nativos de Godot (18)

#### `autotile_assign_blob`

Asigna un bloque de tiles de 2x2 o 3x3 a un terreno con la conexión estándar de un autotile blob (esquinas, bordes, centro), para que set_cells_terrain_connect elija el tile correcto. rect = {x, y, w, h} es el bloque en celdas de atlas.

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | TileSet resource path (res://...tres or .res) |
| `source_id` | integer | **sí** | atlas source id in the TileSet |
| `alt_id` | integer | no (por defecto 0) | alternative tile id (0 = the base tile) |
| `rect` | object | **sí** | — |
| `terrain_set` | integer | **sí** | index of the terrain set (autotile.read lists them) |
| `terrain` | integer | **sí** | index of a terrain inside the terrain set |
| `save` | boolean | no (por defecto true) | — |

#### `autotile_cell_get`

Lee una celda de una capa: el tile que contiene y el terreno que ese tile representa. · 🔎 solo lectura · 🖥️ requiere editor

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `node` | string | **sí** | TileMapLayer path relative to the root of the open scene |
| `x` | integer | no | — |
| `y` | integer | no | — |
| `coords` | array de integer | no | — |

#### `autotile_cells_read`

Lista las celdas usadas de una capa con el terreno que muestra cada una (opcionalmente dentro de un rect). · 🔎 solo lectura · 🖥️ requiere editor

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `node` | string | **sí** | TileMapLayer path relative to the root of the open scene |
| `rect` | object | no | — |
| `limit` | integer | no (por defecto 5000) | — |

#### `autotile_paint_connect`

Pinta celdas con un terreno: Godot elige el tile asignado cuyos bits de conexión encajan con las celdas pintadas y su alrededor. cells = [[x, y], ...]. · 🖥️ requiere editor

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `node` | string | **sí** | TileMapLayer path relative to the root of the open scene |
| `terrain_set` | integer | **sí** | index of the terrain set (autotile.read lists them) |
| `terrain` | integer | **sí** | index of a terrain inside the terrain set |
| `cells` | array | **sí** | — |
| `ignore_empty_terrains` | boolean | no (por defecto true) | — |

#### `autotile_paint_path`

Pinta un camino de celdas vecinas con un terreno (cada celda conecta con la anterior y la siguiente). path = [[x, y], ...]. · 🖥️ requiere editor

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `node` | string | **sí** | TileMapLayer path relative to the root of the open scene |
| `terrain_set` | integer | **sí** | index of the terrain set (autotile.read lists them) |
| `terrain` | integer | **sí** | index of a terrain inside the terrain set |
| `path` | array | **sí** | — |
| `ignore_empty_terrains` | boolean | no (por defecto true) | — |

#### `autotile_paint_rect`

Pinta todas las celdas de un rectángulo con un terreno, como una zona conectada. rect = {x, y, w, h}. · 🖥️ requiere editor

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `node` | string | **sí** | TileMapLayer path relative to the root of the open scene |
| `terrain_set` | integer | **sí** | index of the terrain set (autotile.read lists them) |
| `terrain` | integer | **sí** | index of a terrain inside the terrain set |
| `rect` | object | **sí** | — |

#### `autotile_read`

Lee los conjuntos de terrenos de un TileSet (path) o del TileSet de una capa (node): modo, direcciones de conexión válidas, terrenos con nombre y color, y cada tile asignado a un terreno con sus bits de conexión (peering). · 🔎 solo lectura

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | no | TileSet resource path (res://...tres or .res) |
| `node` | string | no | TileMapLayer path relative to the root of the open scene |

#### `autotile_set_add`

Añade un conjunto de terrenos a un TileSet; devuelve su índice. terrains: ["Grass", "Dirt"] crea los terrenos en la misma llamada.

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | TileSet resource path (res://...tres or .res) |
| `mode` | string | no | match_corners_and_sides (default), match_sides or match_corners |
| `terrains` | array de string | no | — |
| `save` | boolean | no (por defecto true) | — |

#### `autotile_set_remove`

Elimina un conjunto de terrenos; los tiles asignados a él pierden su asignación. · ⚠️ destructivo

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | TileSet resource path (res://...tres or .res) |
| `terrain_set` | integer | **sí** | index of the terrain set (autotile.read lists them) |

#### `autotile_set_update`

Cambia un conjunto de terrenos: su modo de emparejamiento y/o su posición.

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | TileSet resource path (res://...tres or .res) |
| `terrain_set` | integer | **sí** | index of the terrain set (autotile.read lists them) |
| `mode` | string | no | — |
| `move_to` | integer | no | new index of the set |

#### `autotile_terrain_add`

Añade un terreno (nombre, color) a un conjunto; devuelve su índice.

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | TileSet resource path (res://...tres or .res) |
| `terrain_set` | integer | **sí** | index of the terrain set (autotile.read lists them) |
| `name` | string | **sí** | — |
| `color` | string | no | #rrggbb or a color name |
| `move_to` | integer | no | — |

#### `autotile_terrain_remove`

Elimina un terreno de un conjunto; los bits de conexión que apuntaban a él se limpian. · ⚠️ destructivo

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | TileSet resource path (res://...tres or .res) |
| `terrain_set` | integer | **sí** | index of the terrain set (autotile.read lists them) |
| `terrain` | integer | **sí** | index of a terrain inside the terrain set |

#### `autotile_terrain_update`

Renombra un terreno, cambia su color o lo mueve a otro índice.

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | TileSet resource path (res://...tres or .res) |
| `terrain_set` | integer | **sí** | index of the terrain set (autotile.read lists them) |
| `terrain` | integer | **sí** | index of a terrain inside the terrain set |
| `name` | string | no | — |
| `color` | string | no | — |
| `move_to` | integer | no | — |

#### `autotile_tile_assign`

Asigna un tile a un terreno (y opcionalmente fija sus bits de conexión). Cambiar el conjunto de un tile reinicia sus bits.

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | TileSet resource path (res://...tres or .res) |
| `source_id` | integer | **sí** | atlas source id in the TileSet |
| `x` | integer | **sí** | tile column in the atlas source |
| `y` | integer | **sí** | tile row in the atlas source |
| `alt_id` | integer | no (por defecto 0) | alternative tile id (0 = the base tile) |
| `terrain_set` | integer | **sí** | index of the terrain set (autotile.read lists them) |
| `terrain` | integer | **sí** | index of a terrain inside the terrain set |
| `peering` | object | no | peering bits to set: {"right_side": 0, "bottom_side": 0, "top_left_corner": null}; a terrain index connects in that direction, null clears the bit |
| `save` | boolean | no (por defecto true) | — |

#### `autotile_tile_get`

Lee la asignación de terreno de un tile: su conjunto de terrenos, terreno y bits de conexión. · 🔎 solo lectura

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | TileSet resource path (res://...tres or .res) |
| `source_id` | integer | **sí** | atlas source id in the TileSet |
| `x` | integer | **sí** | tile column in the atlas source |
| `y` | integer | **sí** | tile row in the atlas source |
| `alt_id` | integer | no (por defecto 0) | alternative tile id (0 = the base tile) |

#### `autotile_tile_peering_set`

Fija o limpia algunos bits de conexión de un tile ya asignado a un terreno.

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | TileSet resource path (res://...tres or .res) |
| `source_id` | integer | **sí** | atlas source id in the TileSet |
| `x` | integer | **sí** | tile column in the atlas source |
| `y` | integer | **sí** | tile row in the atlas source |
| `alt_id` | integer | no (por defecto 0) | alternative tile id (0 = the base tile) |
| `peering` | object | **sí** | peering bits to set: {"right_side": 0, "bottom_side": 0, "top_left_corner": null}; a terrain index connects in that direction, null clears the bit |

#### `autotile_tile_unassign`

Quita un tile de su terreno (limpia conjunto, terreno y bits de conexión).

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | TileSet resource path (res://...tres or .res) |
| `source_id` | integer | **sí** | atlas source id in the TileSet |
| `x` | integer | **sí** | tile column in the atlas source |
| `y` | integer | **sí** | tile row in the atlas source |
| `alt_id` | integer | no (por defecto 0) | alternative tile id (0 = the base tile) |

#### `autotile_tiles_list`

Lista los tiles asignados a un terreno (opcionalmente de un conjunto o un terreno concretos) con sus bits de conexión. · 🔎 solo lectura

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | TileSet resource path (res://...tres or .res) |
| `terrain_set` | integer | no | index of the terrain set (autotile.read lists them) |
| `terrain` | integer | no | index of a terrain inside the terrain set |

### Grupo `better_terrain` — extensión Better Terrain (25)

#### `better_terrain_assign_blob`

Convierte un bloque de tiles (rect = {x, y, w, h}, 2x2 o 3x3) en el autotile de un terreno: cada tile recibe las reglas de emparejamiento de su lugar en el bloque (centro, borde, esquina), para que el solver elija el tile correcto. Funciona con terrenos match_tiles y match_vertices.

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | TileSet resource path (res://...tres or .res) |
| `source_id` | integer | **sí** | atlas source id in the TileSet |
| `alt_id` | integer | no (por defecto 0) | alternative tile id (0 = the base tile) |
| `rect` | object | **sí** | — |
| `index` | string | **sí** | terrain index, or the (unique) name of a terrain (better_terrain.terrain_list) |
| `save` | boolean | no (por defecto true) | write the TileSet back to its file (false = keep the change in memory only) |

#### `better_terrain_categories`

Lista las categorías de un TileSet: los terrenos de tipo "category" con los que otros terrenos pueden emparejar. · 🔎 solo lectura

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | no | TileSet resource path (res://...tres or .res) |
| `node` | string | no | TileMapLayer path relative to the root of the open scene; its TileSet is edited |

#### `better_terrain_cell_get`

Lee el terreno de una celda de una capa: el índice de terreno o empty / non_terrain, y el tile que contiene. · 🔎 solo lectura · 🖥️ requiere editor

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `node` | string | **sí** | TileMapLayer path relative to the root of the open scene; its TileSet is edited |
| `x` | integer | no | — |
| `y` | integer | no | — |
| `coords` | array de integer | no | — |

#### `better_terrain_cell_set`

Pinta una celda con un terreno ("decoration" o una celda vacía con -1 / "empty"); el solver de autotile corre sobre la celda y sus vecinas salvo que update sea false. · 🖥️ requiere editor

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `node` | string | **sí** | TileMapLayer path relative to the root of the open scene; its TileSet is edited |
| `x` | integer | no | — |
| `y` | integer | no | — |
| `coords` | array de integer | no | — |
| `index` | string | **sí** | terrain index or name; -1 / "empty" erases the cell |
| `update` | boolean | no (por defecto true) | — |

#### `better_terrain_cells_read`

Lista las celdas usadas de una capa con el terreno que contiene cada una (opcionalmente dentro de un rect). · 🔎 solo lectura · 🖥️ requiere editor

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `node` | string | **sí** | TileMapLayer path relative to the root of the open scene; its TileSet is edited |
| `rect` | object | no | — |
| `limit` | integer | no (por defecto 5000) | — |

#### `better_terrain_cells_replace`

Cambia las celdas que ya muestran un tile de otro terreno a la misma forma del terreno dado (un borde de hierba pasa a borde de piedra), sin correr el solver. · 🖥️ requiere editor

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `node` | string | **sí** | TileMapLayer path relative to the root of the open scene; its TileSet is edited |
| `cells` | array | no | — |
| `rect` | object | no | — |
| `index` | string | **sí** | terrain index, or the (unique) name of a terrain (better_terrain.terrain_list) |

#### `better_terrain_cells_set`

Pinta celdas con un terreno (cells = [[x, y], ...] o rect = {x, y, w, h}); el solver corre sobre ellas y sus vecinas salvo que update sea false. · 🖥️ requiere editor

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `node` | string | **sí** | TileMapLayer path relative to the root of the open scene; its TileSet is edited |
| `cells` | array | no | — |
| `rect` | object | no | — |
| `index` | string | **sí** | terrain index or name; -1 / "empty" erases the cells |
| `update` | boolean | no (por defecto true) | — |

#### `better_terrain_decoration_update`

Cambia la decoración integrada (el nombre, color e icono que muestran los tiles que rellenan celdas vacías junto a un terreno). Los tiles se convierten en decoración con better_terrain.tile_type_set.

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | no | TileSet resource path (res://...tres or .res) |
| `node` | string | no | TileMapLayer path relative to the root of the open scene; its TileSet is edited |
| `name` | string | no | — |
| `color` | string | no | — |
| `icon` | cualquier valor | no | resource path, {source_id, coord} or null |
| `save` | boolean | no (por defecto true) | write the TileSet back to its file (false = keep the change in memory only) |

#### `better_terrain_fill`

Relleno por propagación desde una celda: cada celda conectada a ella que contenga el mismo terreno pasa al terreno nuevo, y luego el solver corre sobre la zona rellenada. · 🖥️ requiere editor

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `node` | string | **sí** | TileMapLayer path relative to the root of the open scene; its TileSet is edited |
| `x` | integer | **sí** | — |
| `y` | integer | **sí** | — |
| `index` | string | **sí** | — |
| `max_cells` | integer | no (por defecto 20000) | — |
| `update` | boolean | no (por defecto true) | — |

#### `better_terrain_read`

Lee la configuración de Better Terrain de un TileSet (path) o del TileSet de una capa (node): terrenos con nombre, color, tipo, categorías e icono, las categorías, la decoración y las direcciones de conexión que usa cada tipo de terreno. · 🔎 solo lectura

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | no | TileSet resource path (res://...tres or .res) |
| `node` | string | no | TileMapLayer path relative to the root of the open scene; its TileSet is edited |

#### `better_terrain_save`

Escribe un recurso TileSet a disco tras ediciones hechas con save = false.

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | TileSet resource path (res://...tres or .res) |

#### `better_terrain_terrain_add`

Añade un terreno a un TileSet y devuelve su índice. type: match_tiles (por defecto), match_vertices o category; categories nombra las categorías con las que el terreno empareja. Un icono es una ruta de recurso o {source_id, coord}.

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | no | TileSet resource path (res://...tres or .res) |
| `node` | string | no | TileMapLayer path relative to the root of the open scene; its TileSet is edited |
| `name` | string | **sí** | — |
| `color` | string | no | #rrggbb or a color name (a color is picked when omitted) |
| `type` | string | no | — |
| `categories` | array de ? | no | categories this terrain matches as: category names or indexes (only terrains of type "category") |
| `icon` | cualquier valor | no | — |
| `move_to` | integer | no | insert at this index instead of the end |
| `save` | boolean | no (por defecto true) | write the TileSet back to its file (false = keep the change in memory only) |

#### `better_terrain_terrain_get`

Lee un terreno (el índice -1 es la decoración). · 🔎 solo lectura

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | no | TileSet resource path (res://...tres or .res) |
| `node` | string | no | TileMapLayer path relative to the root of the open scene; its TileSet is edited |
| `index` | string | **sí** | terrain index, or the (unique) name of a terrain (better_terrain.terrain_list) |

#### `better_terrain_terrain_list`

Lista los terrenos de un TileSet (índice, nombre, color, tipo, categorías, número de tiles), opcionalmente solo los de un tipo. · 🔎 solo lectura

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | no | TileSet resource path (res://...tres or .res) |
| `node` | string | no | TileMapLayer path relative to the root of the open scene; its TileSet is edited |
| `type` | string | no | match_tiles, match_vertices or category |

#### `better_terrain_terrain_remove`

Elimina un terreno. Los tiles que lo representan pasan a ser tiles normales y los demás terrenos se renumeran. · ⚠️ destructivo

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | no | TileSet resource path (res://...tres or .res) |
| `node` | string | no | TileMapLayer path relative to the root of the open scene; its TileSet is edited |
| `index` | string | **sí** | terrain index, or the (unique) name of a terrain (better_terrain.terrain_list) |
| `save` | boolean | no (por defecto true) | write the TileSet back to its file (false = keep the change in memory only) |

#### `better_terrain_terrain_swap`

Intercambia las posiciones de dos terrenos; los tiles y reglas que los usan los siguen.

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | no | TileSet resource path (res://...tres or .res) |
| `node` | string | no | TileMapLayer path relative to the root of the open scene; its TileSet is edited |
| `index` | string | **sí** | terrain index, or the (unique) name of a terrain (better_terrain.terrain_list) |
| `other` | string | **sí** | terrain index, or the (unique) name of a terrain (better_terrain.terrain_list) |
| `save` | boolean | no (por defecto true) | write the TileSet back to its file (false = keep the change in memory only) |

#### `better_terrain_terrain_update`

Cambia un terreno: renombrarlo, cambiar su color o tipo, fijar las categorías con las que empareja, darle un icono (null lo quita) o moverlo a otro índice. Lo que no se pasa queda como está.

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | no | TileSet resource path (res://...tres or .res) |
| `node` | string | no | TileMapLayer path relative to the root of the open scene; its TileSet is edited |
| `index` | string | **sí** | terrain index, or the (unique) name of a terrain (better_terrain.terrain_list) |
| `name` | string | no | — |
| `color` | string | no | — |
| `type` | string | no | — |
| `categories` | array de ? | no | categories this terrain matches as: category names or indexes (only terrains of type "category") |
| `icon` | cualquier valor | no | resource path, {source_id, coord} or null |
| `move_to` | integer | no | — |
| `save` | boolean | no (por defecto true) | write the TileSet back to its file (false = keep the change in memory only) |

#### `better_terrain_tile_get`

Lee los datos de Better Terrain de un tile: el terreno que representa, sus direcciones de conexión y su simetría. · 🔎 solo lectura

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | TileSet resource path (res://...tres or .res) |
| `source_id` | integer | **sí** | atlas source id in the TileSet |
| `x` | integer | **sí** | tile column in the atlas source |
| `y` | integer | **sí** | tile row in the atlas source |
| `alt_id` | integer | no (por defecto 0) | alternative tile id (0 = the base tile) |

#### `better_terrain_tile_peering_add`

Añade reglas de emparejamiento a un tile: en cada dirección indicada, la celda vecina debe contener uno de los terrenos dados. Los tiles sin reglas encajan en cualquier sitio.

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | TileSet resource path (res://...tres or .res) |
| `source_id` | integer | **sí** | atlas source id in the TileSet |
| `x` | integer | **sí** | tile column in the atlas source |
| `y` | integer | **sí** | tile row in the atlas source |
| `alt_id` | integer | no (por defecto 0) | alternative tile id (0 = the base tile) |
| `peering` | array de string | **sí** | peering directions: right_side, bottom_right_corner, ... (better_terrain.read lists the valid ones) |
| `types` | array de ? | **sí** | terrain indexes or names that may sit in that direction; "empty" for an empty cell |
| `save` | boolean | no (por defecto true) | write the TileSet back to its file (false = keep the change in memory only) |

#### `better_terrain_tile_peering_remove`

Elimina reglas de emparejamiento de un tile: las direcciones indicadas, bien todos sus terrenos, bien solo los dados.

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | TileSet resource path (res://...tres or .res) |
| `source_id` | integer | **sí** | atlas source id in the TileSet |
| `x` | integer | **sí** | tile column in the atlas source |
| `y` | integer | **sí** | tile row in the atlas source |
| `alt_id` | integer | no (por defecto 0) | alternative tile id (0 = the base tile) |
| `peering` | array de string | **sí** | peering directions: right_side, bottom_right_corner, ... (better_terrain.read lists the valid ones) |
| `types` | array | no | — |
| `save` | boolean | no (por defecto true) | write the TileSet back to its file (false = keep the change in memory only) |

#### `better_terrain_tile_peering_set`

Reemplaza todas las reglas de emparejamiento de un tile: peering = {"right_side": ["Grass"], "bottom_side": ["Grass"]} (las direcciones que se omiten no tienen regla).

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | TileSet resource path (res://...tres or .res) |
| `source_id` | integer | **sí** | atlas source id in the TileSet |
| `x` | integer | **sí** | tile column in the atlas source |
| `y` | integer | **sí** | tile row in the atlas source |
| `alt_id` | integer | no (por defecto 0) | alternative tile id (0 = the base tile) |
| `peering` | object | **sí** | direction -> array of terrain indexes or names |
| `save` | boolean | no (por defecto true) | write the TileSet back to its file (false = keep the change in memory only) |

#### `better_terrain_tile_symmetry_set`

Fija cómo puede espejarse o rotarse un tile al colocarse: none, mirror, flip, reflect, rotate_clockwise, rotate_counter_clockwise, rotate_180, rotate_all o all.

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | TileSet resource path (res://...tres or .res) |
| `source_id` | integer | **sí** | atlas source id in the TileSet |
| `x` | integer | **sí** | tile column in the atlas source |
| `y` | integer | **sí** | tile row in the atlas source |
| `alt_id` | integer | no (por defecto 0) | alternative tile id (0 = the base tile) |
| `symmetry` | string | **sí** | — |
| `save` | boolean | no (por defecto true) | write the TileSet back to its file (false = keep the change in memory only) |

#### `better_terrain_tile_type_set`

Convierte tiles en representantes de un terreno ("decoration" para los que rellenan celdas vacías, "none" para sacarlos de todos los terrenos). Pasa x, y para un tile o rect = {x, y, w, h} para un bloque.

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | TileSet resource path (res://...tres or .res) |
| `source_id` | integer | **sí** | atlas source id in the TileSet |
| `alt_id` | integer | no (por defecto 0) | alternative tile id (0 = the base tile) |
| `x` | integer | no | tile column in the atlas source |
| `y` | integer | no | tile row in the atlas source |
| `rect` | object | no | — |
| `index` | string | **sí** | a terrain index or name, "decoration" (tiles that fill empty cells next to a terrain) or "none" (the tile belongs to no terrain) |
| `save` | boolean | no (por defecto true) | write the TileSet back to its file (false = keep the change in memory only) |

#### `better_terrain_tiles_list`

Lista los tiles de un TileSet que representan un terreno (opcionalmente de un terreno, incluida "decoration") con su conexión y simetría. · 🔎 solo lectura

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | no | TileSet resource path (res://...tres or .res) |
| `index` | string | no | a terrain index or name, "decoration" (tiles that fill empty cells next to a terrain) or "none" (the tile belongs to no terrain) |

#### `better_terrain_update`

Ejecuta el solver de Better Terrain sobre celdas (cells = [[x, y], ...] o rect), o sobre toda la capa si no se da ninguna. · 🖥️ requiere editor

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `node` | string | **sí** | TileMapLayer path relative to the root of the open scene; its TileSet is edited |
| `cells` | array | no | — |
| `rect` | object | no | — |


## Grupos del motor (17 grupos, 101 herramientas) — a demanda

Herramientas del propio motor, sin addons de terceros. Se activan con `discover_tools` cuando el trabajo las necesita.


### Grupo `animation` (9)

| Herramienta | Qué hace | Parámetros obligatorios |
| --- | --- | --- |
| `animation_add_track` | Añade una pista a una animación. track_type: value, position_3d, rotation_3d, scale_3d, blend_shape, method, bezier, audio, animation. La ruta de pista es <nodo>:<propiedad> en las de valor. | `player_path`, `animation`, `track_type`, `node_path` |
| `animation_create` | Crea una animación vacía en una librería (la librería por defecto si se omite). | `player_path`, `animation` |
| `animation_list` | Lista las animaciones de un AnimationPlayer de la escena abierta (librerías, autoplay, animación actual). | `player_path` |
| `animation_read` | Lee una animación: duración, modo de loop, step y todas las pistas con sus claves. | `player_path`, `animation` |
| `animation_remove` | Elimina una animación de su librería. | `player_path`, `animation` |
| `animation_remove_keyframe` | Elimina un keyframe de una pista: por índice de clave, o todas las claves en un instante dado (la más cercana en 0.001s). | `player_path`, `animation`, `track_index` |
| `animation_remove_track` | Elimina una pista (y sus claves) de una animación. | `player_path`, `animation`, `track_index` |
| `animation_set_keyframe` | Inserta un keyframe: las pistas de valor toman `value` (decodificado de dicts x/y o r/g/b); las de método toman `method` (+ `args`). | `player_path`, `animation`, `track_index`, `time` |
| `animation_set_param` | Actualiza ajustes de una animación: length (segundos), loop_mode (0=ninguno, 1=lineal, 2=pingpong), step (intervalo). | `player_path`, `animation` |

### Grupo `audio` (7)

| Herramienta | Qué hace | Parámetros obligatorios |
| --- | --- | --- |
| `audio_add_bus` | Añade un bus de audio (opcionalmente en un índice dado) y lo nombra. | — |
| `audio_add_effect` | Añade un efecto de audio a un bus por nombre de clase (p.ej. AudioEffectReverb, AudioEffectDelay, AudioEffectCompressor). | `bus`, `effect` |
| `audio_get_buses` | Lista los buses de audio con volumen, flags solo/mute/bypass, sends y efectos. | — |
| `audio_remove_bus` | Elimina un bus de audio por nombre o índice. Los buses que le envían se redirigen a Master; Master no se puede eliminar. Usa audio.save_layout para persistir los cambios. | `bus` |
| `audio_remove_effect` | Elimina un efecto de un bus por índice. | `bus`, `effect_index` |
| `audio_save_layout` | Persiste la disposición de buses actual en default_bus_layout.tres (referenciado desde los ajustes del proyecto). | — |
| `audio_set_bus` | Actualiza un bus: name, volume_db, solo, mute, bypass_fx o send. | — |

### Grupo `resources` (6)

| Herramienta | Qué hace | Parámetros obligatorios |
| --- | --- | --- |
| `resources_create` | Crea un archivo de recurso nuevo a partir de una clase (materiales, temas, curvas, gradientes, formas...). | `path`, `class_name` |
| `resources_list` | Lista archivos de recursos (.tres/.res) bajo un directorio con su clase de recurso. | — |
| `resources_read` | Lee un recurso: clase, script y todas las propiedades serializables. | `path` |
| `resources_read_theme` | Lee un recurso Theme: tipos con sus colores, fuentes, tamaños y estilos. | `path` |
| `resources_set_material_param` | Fija un parámetro de material (shader/base) en un recurso de material y lo guarda. | `path`, `param`, `value` |
| `resources_write` | Fija propiedades de un recurso y lo guarda. Los strings se parsean con str_to_var, p.ej. `Vector3(1, 2, 3)` o `Color(1, 0, 0)`. | `path`, `properties` |

### Grupo `domain` (10)

| Herramienta | Qué hace | Parámetros obligatorios |
| --- | --- | --- |
| `domain_curve_create` | Crea un recurso Curve (.tres) desde puntos de control (dicts {"x": time, "y": value}). | `path`, `points` |
| `domain_curve_read` | Lee un recurso Curve/Curve2D/Curve3D: puntos y rangos. | `path` |
| `domain_gradient_create` | Crea un recurso Gradient (.tres) desde paradas: [{"offset": 0.0, "color": {"r":..,"g":..,"b":..}}]. | `path`, `stops` |
| `domain_gradient_read` | Lee un recurso Gradient: offsets y colores. | `path` |
| `domain_multimesh_read` | Lee un nodo MultiMeshInstance3D: número de instancias, formato de transformada y resumen del mesh. | `scene`, `node` |
| `domain_noise_create` | Crea un recurso FastNoiseLite (.tres); noise_type: opensimplex2 \| opensimplex2s \| cellular \| perlin \| valuecubic \| value. | `path` |
| `domain_path_list` | Lista todos los nodos Path2D/Path3D de las escenas del proyecto (o de una escena). | — |
| `domain_path_read` | Lee la curva de un nodo Path2D/Path3D en una escena: todos sus puntos de control. | `scene`, `node` |
| `domain_probe_read` | Lee las propiedades de un ReflectionProbe/LightmapProbe desde una escena. | `scene`, `node` |
| `domain_skeleton_read` | Lee un nodo Skeleton3D en una escena: huesos con nombres, padres y transformadas rest. | `scene`, `node` |

### Grupo `environment` (5)

| Herramienta | Qué hace | Parámetros obligatorios |
| --- | --- | --- |
| `environment_create` | Crea un Environment (.tres) desde un preset: basic \| day \| night \| studio. | `path` |
| `environment_list` | Lista recursos Environment (.tres) y escenas con environment en su World3D. | — |
| `environment_read` | Lee un recurso Environment: todas las propiedades de almacenamiento. | `path` |
| `environment_read_scene_world` | Lee el environment del World3D de una escena (environment + camera attributes). | `scene` |
| `environment_set_param` | Fija una propiedad de un Environment y guarda (p.ej. fog_enabled, glow_enabled). | `path`, `property`, `value` |

### Grupo `shader` (7)

| Herramienta | Qué hace | Parámetros obligatorios |
| --- | --- | --- |
| `shader_create` | Crea un archivo de shader desde una plantilla: canvas_item \| spatial \| particles \| sky \| fog, o código propio. | `path` |
| `shader_include_create` | Crea un archivo include .gdshaderinc. | `path` |
| `shader_list` | Lista archivos de shader (.gdshader, .gdshaderinc) con su shader_type. | — |
| `shader_params` | Extrae los uniforms de un shader: nombre, tipo, hint y valor por defecto; además los render modes. | `path` |
| `shader_read` | Lee el código de un shader (o de uno de sus archivos include). | `path` |
| `shader_validate` | Valida código de shader: shader_type, estructura de funciones, llaves balanceadas y declaración de uniforms. No compila el código GPU. | — |
| `shader_write` | Escribe el código de un shader (sobrescribe; valida antes con shader.validate). | `path`, `code` |

### Grupo `shader_graph` (8)

| Herramienta | Qué hace | Parámetros obligatorios |
| --- | --- | --- |
| `vshader_connect` | Conecta los puertos de dos nodos (from_node/from_port → to_node/to_port) y guarda. | `path`, `from_node`, `from_port`, `to_node`, `to_port` |
| `vshader_disconnect` | Desconecta los puertos de dos nodos y guarda. | `path`, `from_node`, `from_port`, `to_node`, `to_port` |
| `vshader_list` | Lista los recursos VisualShader (.tres) con su modo. | — |
| `vshader_node_add` | Añade una clase VisualShaderNode (p.ej. VisualShaderNodeTexture2D) en una posición del grafo y guarda. | `path`, `class_name` |
| `vshader_node_remove` | Elimina un nodo (y sus conexiones) de un VisualShader y guarda. | `path`, `id` |
| `vshader_node_types` | Catálogo de clases VisualShaderNode utilizables con vshader.node_add. | — |
| `vshader_read` | Lee un grafo VisualShader: modo, ids de nodos con posiciones y todas las conexiones. Las clases de nodo aparecen en el .tres crudo (resources.read). | `path` |
| `vshader_set_node_param` | Fija una propiedad de un nodo del grafo (p.ej. `constant` en constantes de color/vec, `function` en nodos func) y guarda. | `path`, `id`, `property`, `value` |

### Grupo `navigation` (4)

| Herramienta | Qué hace | Parámetros obligatorios |
| --- | --- | --- |
| `navigation_create_mesh` | Crea un recurso NavigationMesh (3D) o NavigationPolygon (2D) (.tres) desde listas de vértices e índices de polígonos. | `path` |
| `navigation_list_regions` | Lista los nodos NavigationRegion2D/3D en las escenas del proyecto (o de una escena). | — |
| `navigation_read_mesh` | Lee un recurso NavigationMesh/NavigationPolygon: vértices y polígonos. | `path` |
| `navigation_read_region` | Lee una región de navegación: vértices del navmesh y número de polígonos. | `scene`, `node` |

### Grupo `translation` (9)

| Herramienta | Qué hace | Parámetros obligatorios |
| --- | --- | --- |
| `translation_add_key` | Añade una fila (clave + traducciones por locale) a una tabla CSV. | `path`, `key` |
| `translation_create` | Crea una tabla CSV con cabecera [key, locale1, locale2, ...]. | `path`, `locales` |
| `translation_create_po` | Crea un archivo .po (gettext) desde una tabla CSV: msgid = clave, msgstr por locale. | `path`, `csv`, `locale` |
| `translation_list` | Lista archivos de traducción (.csv, .po) y las traducciones registradas del proyecto (project.godot). | — |
| `translation_read` | Lee una tabla CSV de traducciones: claves con todas sus columnas de locale. | `path` |
| `translation_register` | Registra un archivo de traducción en project.godot (internationalization/locale/translations). | `path` |
| `translation_remove_key` | Elimina una fila (clave y sus traducciones) de una tabla CSV. | `path`, `key` |
| `translation_unregister` | Quita un archivo de traducción de la lista registrada en project.godot. | `path` |
| `translation_write` | Escribe una tabla CSV completa (reemplaza las filas): rows = [{"key":..,"values":{locale: texto}}]. | `path`, `rows` |

### Grupo `physics` (9)

| Herramienta | Qué hace | Parámetros obligatorios |
| --- | --- | --- |
| `physics_collision_layers_read` | Lee las capas de colisión con nombre y los ajustes de física 2D/3D de project.godot. | — |
| `physics_collision_polygon_set_points` | Fija los puntos del polígono de un nodo CollisionPolygon2D de la escena abierta desde [[x,y], ...]. | `scene_node`, `points` |
| `physics_joint_create` | Añade un nodo de joint de física a la escena abierta (PinJoint2D, HingeJoint3D...). Posición vía {x,y(,z)}. | `class_name` |
| `physics_joint_delete` | Elimina un nodo joint de la escena abierta. | `scene_node` |
| `physics_joint_list` | Lista los nodos joint en las escenas del proyecto (o de una escena) con sus parámetros. | — |
| `physics_joint_set_param` | Fija un parámetro de un joint en la escena abierta (p.ej. softness, bias, angular_limit). | `scene_node`, `property` |
| `physics_material_create` | Crea un recurso PhysicsMaterial (.tres) con fricción y rebote. | `path` |
| `physics_material_list` | Lista recursos PhysicsMaterial (.tres) con su fricción y rebote. | — |
| `physics_material_read` | Lee un recurso PhysicsMaterial: friction, bounce, rough, absorbent. | `path` |

### Grupo `uid` (4)

| Herramienta | Qué hace | Parámetros obligatorios |
| --- | --- | --- |
| `uid_get` | Devuelve el string uid:// de un archivo res:// (sidecar .uid o cabecera de .tscn/.tres; vacío si no tiene). Nunca registra. | `path` |
| `uid_list_missing` | Lista los assets res:// que aún no tienen UID (sin sidecar ni uid en cabecera). | — |
| `uid_lookup` | Resuelve un UID numérico a su ruta res:// (vacío si es desconocido). | `uid` |
| `uid_update` | Registra en ResourceUID los assets sin UID (el editor escribe los sidecars al guardar/escanear). | — |

### Grupo `utility` (7)

| Herramienta | Qué hace | Parámetros obligatorios |
| --- | --- | --- |
| `utility_atlas_create` | Crea un recurso AtlasTexture (.tres) sobre un archivo de textura con una región {x,y,w,h}. | `path`, `atlas`, `region` |
| `utility_csproj_list` | Lista los archivos .csproj y el estado de C# del proyecto. | — |
| `utility_gdextension_read` | Lee un archivo .gdextension: configuración, librerías de entrada y compatibilidades. | `path` |
| `utility_signal_catalog` | Lista todas las señales de una clase (nativa o con script) con los nombres y tipos de sus argumentos. | `class_name` |
| `utility_stylebox_read` | Lee un recurso StyleBox (.tres): tipo y propiedades de almacenamiento. | `path` |
| `utility_texture_info` | Lee una textura o imagen: tamaño, formato, mipmaps y alfa. | `path` |
| `utility_texture_list` | Lista archivos de textura (png, jpg, webp, svg, tga, bmp) con su tamaño. | — |

### Grupo `diff` (4)

| Herramienta | Qué hace | Parámetros obligatorios |
| --- | --- | --- |
| `diff_resources` | Compara dos recursos .tres: propiedades añadidas/eliminadas/cambiadas. | `from`, `to` |
| `diff_scene_live` | Compara la escena abierta en el editor con su último archivo guardado: cambios de nodos y propiedades sin guardar. | — |
| `diff_scenes` | Compara dos archivos .tscn: nodos añadidos/eliminados y propiedades cambiadas. | `from`, `to` |
| `diff_text` | Compara dos archivos de texto línea a línea (resumen de cambios estilo unified). | `from`, `to` |

### Grupo `import` (3)

| Herramienta | Qué hace | Parámetros obligatorios |
| --- | --- | --- |
| `import_list` | Lista archivos .import (o los de un asset) con su tipo de importador. | — |
| `import_read` | Lee un archivo .import: importador, archivo fuente y todos los valores de opciones. | `path` |
| `import_write` | Fija opciones del importador en un archivo .import (p.ej. compress/mode, mipmaps/generate). El editor las aplica en el próximo reimport. | `path`, `options` |

### Grupo `logs` (4)

| Herramienta | Qué hace | Parámetros obligatorios |
| --- | --- | --- |
| `logs_clear` | Borra todos los archivos bajo user://logs/. | — |
| `logs_list` | Lista los archivos de log bajo user://logs/ (un godot.log por cada ejecución del juego, más backups). | — |
| `logs_read` | Lee un log (por defecto user://logs/godot.log, la última ejecución): texto completo o las últimas N líneas. | — |
| `logs_user_dir` | Localiza el directorio user:// del proyecto (donde viven los logs). | — |

### Grupo `debugger` (2)

| Herramienta | Qué hace | Parámetros obligatorios |
| --- | --- | --- |
| `debugger_memory` | Memoria del proceso del editor: RAM física, libre y disponible según el SO. | — |
| `debugger_performance` | Rendimiento en vivo del proceso del editor: FPS, tiempo de física/proceso, draw calls, objetos, huérfanos, memoria de vídeo y texturas. | — |

### Grupo `engine` (3)

| Herramienta | Qué hace | Parámetros obligatorios |
| --- | --- | --- |
| `engine_export` | Exporta el proyecto con un preset de exportación (se ejecuta en el proceso del editor; necesita las plantillas de exportación instaladas). | `preset` |
| `engine_info` | Versión del motor, features, ruta del ejecutable y rutas del proyecto. | — |
| `engine_presets` | Lista los presets de exportación: nombres, plataformas, targets y modo de exportación de scripts (export_presets.cfg). | — |


## Extensiones de terceros (47 herramientas) — a demanda

Cada adaptador expone el modelo de datos de un addon de terceros como herramientas MCP normales: cuando el addon está instalado en el proyecto, `detect_addons` (o `refresh_tools`) desbloquea su grupo automáticamente; sin el addon el grupo no aparece. Better Terrain está documentado con las [tiles](#tiles-tileset-tilemaplayer-autotile-y-better-terrain).


### Extensión `dialogic` — Dialogic 2 (11)

| Herramienta | Qué hace | Parámetros obligatorios |
| --- | --- | --- |
| `dialogic_add_glossary_entry` | Añade una entrada a un glosario (.tres). | `path`, `key`, `name`, `text` |
| `dialogic_create_character` | Crea un personaje (.dch) con nombre visible, color y opcionalmente una imagen de retrato. | `path`, `display_name` |
| `dialogic_get_variables` | Lee el diccionario de variables de Dialogic definido en los ajustes del proyecto. | — |
| `dialogic_list_characters` | Lista los personajes de Dialogic (archivos .dch). | — |
| `dialogic_list_glossary` | Lista los archivos de glosario y sus entradas (nombre, título, texto). | — |
| `dialogic_list_styles` | Lista los estilos de Dialogic (archivos .tres con un script dialogic_style). | — |
| `dialogic_list_timelines` | Lista los timelines de Dialogic (archivos .dtl). | — |
| `dialogic_read_character` | Lee un personaje (.dch): nombre visible, color, retratos, descripción. | `path` |
| `dialogic_read_timeline` | Lee el texto de un timeline (.dtl) con números de línea. | `path` |
| `dialogic_set_variable` | Fija una variable por defecto de Dialogic (una ruta con puntos crea diccionarios anidados). | `name`, `value` |
| `dialogic_write_timeline` | Escribe un timeline (.dtl): un evento por línea; eventos join/leave/text, opciones indentadas con tabs. | `path`, `content` |

### Extensión `quest_weaver` — Nexus Quest Weaver (11)

| Herramienta | Qué hace | Parámetros obligatorios |
| --- | --- | --- |
| `quest_add_node` | Añade un nodo de flujo: branch, random, parallel, synchronize, event_listener, set_variable, jump, anchor, comment. | `path`, `node_type`, `node_id` |
| `quest_add_task` | Añade un nodo Task con objetivos. Disparador del objetivo: MANUAL=0, ITEM_COLLECT=1, LOCATION_ENTER=2, INTERACT=3, KILL=4. | `path`, `task_id` |
| `quest_connect` | Conecta dos nodos (del puerto de salida al puerto de entrada). | `path`, `from`, `to` |
| `quest_create` | Crea un blueprint de misión nuevo con un nodo de contexto (tipo de misión MAIN o SIDE) y un nodo Start. | `path`, `quest_id`, `title` |
| `quest_get_state` | Lee el estado en vivo de las misiones (requiere el juego en ejecución con un QuestController): disponibles/activas/completadas/fallidas. | — |
| `quest_list` | Lista los blueprints de misiones (archivos .quest) con sus ids y títulos. | — |
| `quest_read` | Lee un blueprint: nodo de contexto (id, título, descripción, recompensas, tipo), nodos del grafo y conexiones. | `path` |
| `quest_remove_node` | Elimina un nodo (y sus conexiones) del grafo. | `path`, `node_id` |
| `quest_save` | Guarda un blueprint tras editarlo (también reescanea para que el grafo del editor se actualice). | `path` |
| `quest_set_info` | Actualiza el id, título o descripción de una misión. | `path` |
| `quest_set_rewards` | Fija el array de recompensas de la misión (lista de {label, amount} o diccionarios libres). | `path`, `rewards` |


## Grupo `runtime` — controlar el juego EN EJECUCIÓN (14) — a demanda

Controla el **juego corriendo** a través de un hub WebSocket al que el juego se conecta (banda 6670-6689, fija con `GODOT_MCP_RUNTIME_PORT`). Bootstrap: `runtime_agent_install` una vez por proyecto, luego ejecuta el juego (F5 o `scene_run`). Con el juego arriba no hace falta el editor — el canal es juego ⇄ servidor. `runtime_freeze`/`runtime_step` permiten depurar fotograma a fotograma; `runtime_eval` compila en tiempo de ejecución, así que necesita builds de debug (las ejecuciones del editor lo son).

| Herramienta | Qué hace | Parámetros obligatorios |
| --- | --- | --- |
| `runtime_call_method` | Llama a un método de un nodo del juego en ejecución y devuelve su resultado. | `path`, `method` |
| `runtime_emit_signal` | Emite una señal en un nodo del juego en ejecución con los argumentos dados. | `path`, `signal` |
| `runtime_eval` | Ejecuta un fragmento de GDScript dentro del juego en ejecución. El fragmento se convierte en el cuerpo de `_run()` de un Node temporal añadido bajo la ESCENA ACTUAL (las rutas relativas se resuelven desde ese nodo: usa `../Nombre` o `/root/Escena/Nombre`; usa `return valor` para devolver un resultado). | `code` |
| `runtime_freeze` | Pausa el juego en ejecución (SceneTree.paused). Los nodos con PROCESS_MODE_ALWAYS (la UI, el propio agente) siguen corriendo. | — |
| `runtime_get_node` | Lee propiedades de un nodo del juego en ejecución. Sin `properties`, devuelve todas las de tipos simples. | `path` |
| `runtime_get_tree` | Serializa el árbol de escena en vivo del juego en ejecución (nombre, clase, ruta, hijos). | — |
| `runtime_input` | Inyecta entrada en el juego en ejecución. Una de: {"type":"key","key":"X","pressed":true,...modificadores}, {"type":"mouse_button","button_index":1,"position":{...},"pressed":true}, {"type":"mouse_motion","position":{...},"relative":{...}}, {"type":"action","action":"jump","pressed":true,"strength":1.0}. | `event` |
| `runtime_install` | Añade el agente autoload GodotMCPRuntime al proyecto (vía el addon del editor). Después, cada ejecución del juego (F5 o scene.run) se conecta al hub de runtime automáticamente. El agente solo corre dentro del juego y queda inactivo sin daño cuando el servidor MCP está apagado. | — |
| `runtime_ping` | Comprueba el canal de runtime: devuelve versión de Godot, pid, escena actual, estado de pausa y FPS del juego EN EJECUCIÓN. | — |
| `runtime_screenshot` | Captura el viewport del juego en ejecución como PNG (base64, opcionalmente guardado en output_path). Falla con elegancia en ejecuciones headless. | — |
| `runtime_set_node` | Fija una propiedad de un nodo del juego en ejecución. Vectores/colores como dicts {"x":..,"y":..} / {"r":..,"g":..,"b":..,"a":..}. | `path`, `property`, `value` |
| `runtime_step` | Avanza un juego congelado exactamente un fotograma renderizado y vuelve a congelarlo. Falla si el juego no está congelado. | — |
| `runtime_unfreeze` | Reanuda un juego pausado. | — |
| `runtime_uninstall` | Elimina el autoload GodotMCPRuntime del proyecto (vía el addon del editor). | — |

## Renombrados en 1.5.0 (los nombres viejos siguen respondiendo como alias ocultos)

Los ajustes y autoloads del proyecto son configuración del proyecto, así que pasaron de `editor_*` a `project_*`: `editor_get_setting` → `project_get_setting`, `editor_set_setting` → `project_set_setting`, `editor_list_autoloads` → `project_list_autoloads`, `editor_add_autoload` → `project_add_autoload`, `editor_remove_autoload` → `project_remove_autoload`. `debugger_video_memory` se fundió en `debugger_performance` (ya devolvía ambos números de memoria de vídeo). `project_read_export_presets` es ahora `engine_presets` (mismo archivo, más `script_export_mode`). Los nombres viejos siguen despachando — solo están ocultos en el catálogo — así que los prompts existentes no se rompen.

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
```

El patrón es siempre el mismo: `search_tools` encuentra la herramienta, `discover_tools` desbloquea el grupo si hace falta, y las herramientas de archivos funcionan incluso con el editor cerrado.

## Escribir tus propias herramientas (extensiones GDScript)

Cualquier script con `class_name` que extienda `MCPExtension` en tu proyecto se descubre automáticamente — llama a `refresh_tools` para recargar en caliente:

```gdscript
@tool
class_name MyGameplayTools
extends MCPExtension

func register(registry: MCPToolRegistry, _server: Node) -> void:
    registry.add("gameplay.spawn_wave",
        func(params: Dictionary) -> Dictionary:
            var wave := int(params.get("wave", 1))
            # ... llama a tus sistemas del juego ...
            return {"success": true, "wave": wave},
        MCPToolOptions.new() \
            .with_description("Spawn an enemy wave.") \
            .with_schema({"type": "object", "properties": {"wave": {"type": "integer"}}}) \
            .with_group("my_game", "Project-specific tools", ["wave", "enemy"]))
```

Guía completa con todas las opciones (`mark_read_only`, `mark_destructive`, schemas, grupos, keywords): [docs/EXTENDING.md](docs/EXTENDING.md). Protocolo del cable: [docs/PROTOCOL.md](docs/PROTOCOL.md).

## Seguridad

- El addon escucha solo en `127.0.0.1`, con un token aleatorio por instancia (el servidor Go lo lee del registro de la máquina, nunca de la red).
- Las herramientas de archivos están sandboxadas a la raíz del proyecto; `delete_file` rechaza `.git`, `.godot` y `project.godot`, y `write_file` se niega a sobrescribir `project.godot`.
- El transporte HTTP exige token bearer para cualquier bind fuera de loopback.
- `--read-only` desactiva todas las herramientas que modifican.

## Solución de problemas

| Síntoma | Solución |
| --- | --- |
| `get_status` reporta el editor no conectado | Abre el proyecto en Godot con el addon activado; el panel Output debe mostrar `MCP: godot-mcp-extended listening…`. Luego llama a `refresh_tools`. |
| El servidor no encuentra tu proyecto | Pasa `--project /ruta/al/juego` o fija `GODOT_MCP_PROJECT`; el servidor debe apuntar al mismo directorio que la instancia del editor abierta. |
| Faltan las herramientas de una extensión tras instalar un addon | Llama a `refresh_tools`, luego `detect_addons`, y activa el grupo con `discover_tools`. |
| Las llamadas fallan con `UNSUPPORTED` | El addon acompañante (Better Terrain / Dialogic / Quest Weaver) no está instalado en el proyecto; instálalo o quita esa herramienta de tu petición. |
| Dos editores abiertos con el mismo proyecto | Cada instancia toma su propio puerto en la banda 6650–6669; el registro se indexa por ruta del proyecto, así que usa un editor por proyecto. |
| `get_godot_version` falla | Fija `GODOT_BIN` a tu binario de Godot 4.7+. |
| No hay puente en una ejecución headless del editor (`godot --headless -e ...`) | El plugin no arranca su servidor cuando el display server es headless: importar o reimportar un proyecto recompila scripts y el hilo del servidor crashearía el proceso. Fija `GODOT_MCP_ALLOW_HEADLESS=1` para arrancarlo igualmente (solo para ediciones scriptadas). |

## Desarrollo

```bash
go build ./... && go test ./...
```

La suite de tests incluye un simulador a nivel de protocolo que ejercita el puente: activación de grupos, visibilidad del catálogo, búsqueda de herramientas y enrutado de llamadas. El addon se probó con humo contra Godot **4.7.2-stable** headless: carga del plugin con cero errores de script, catálogo completo de herramientas y llamadas ida y vuelta.

`cmd/e2e-client` es un cliente WebSocket mínimo para el puente del editor — útil al depurar el addon directamente (lee el registro de la máquina, se autentica, envía una llamada JSON-RPC y la imprime).

## Licencia

MIT — ver [LICENSE](LICENSE). Los addons acompañantes (Better Terrain, Dialogic 2, Nexus Quest Weaver) **no vienen incluidos**; los adaptadores solo llaman a sus APIs si los tienes instalados.

## Referencia completa

Todas las herramientas con su tabla completa de parámetros (tipo, obligatorio, valor por defecto y descripción), en una sola página: **[docs/TOOL_REFERENCE.md](docs/TOOL_REFERENCE.md)**.
