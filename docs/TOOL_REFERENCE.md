# Referencia de herramientas — godot-mcp-extended

Las **299 herramientas** del servidor, agrupadas por categoría, con la tabla completa de parámetros de cada una (tipo, obligatoriedad, valor por defecto y descripción). Las descripciones de parámetros se reproducen tal cual viajan en el esquema que tu cliente MCP recibe (en inglés), para que lo que leas aquí sea exactamente lo que ve el modelo al llamar.

**Cómo leer las tablas de parámetros:**

| Columna | Significado |
| --- | --- |
| Parámetro | Nombre del parámetro en la llamada |
| Tipo | Tipo JSON esperado (`array de string` = lista de strings; `cualquier valor` = acepta cualquier JSON) |
| Obligatorio | **sí** = hay que pasarlo; `no` = opcional; con el valor por defecto cuando el esquema lo declara |
| Descripción | Descripción del esquema, tal cual la recibe el cliente |

**Leyenda:** 🔎 solo lectura · ♻️ idempotente · ⚠️ destructivo · 🖥️ requiere editor (opera sobre la escena abierta y la marca como sin guardar).

**Visibilidad:** meta y archivos siempre visibles; editor cuando el editor está conectado; el resto en grupos a demanda que se activan con `discover_tools` y se desactivan con `{"request": [], "reset": true}`.

Los nombres en el cable usan `_` (el addon registra `tilemap.cell_set`, el cliente ve `tilemap_cell_set`).

## Índice


- [Herramientas meta (4)](#herramientas-meta-4) — 4 herramientas
- [Herramientas de archivos (8)](#herramientas-de-archivos-8) — 8 herramientas
- [Herramientas del editor (51)](#herramientas-del-editor-51) — 51 herramientas
- [Grupo `tileset` — recursos TileSet (35)](#grupo-tileset-recursos-tileset-35) — 35 herramientas
- [Grupo `tilemap` — nodos TileMapLayer y celdas (21)](#grupo-tilemap-nodos-tilemaplayer-y-celdas-21) — 21 herramientas
- [Grupo `autotile` — terrenos nativos de Godot (18)](#grupo-autotile-terrenos-nativos-de-godot-18) — 18 herramientas
- [Grupo `better_terrain` — extensión Better Terrain (25)](#grupo-better_terrain-extensión-better-terrain-25) — 25 herramientas
- [Grupo `animation` (9)](#grupo-animation-9) — 9 herramientas
- [Grupo `audio` (7)](#grupo-audio-7) — 7 herramientas
- [Grupo `resources` (6)](#grupo-resources-6) — 6 herramientas
- [Grupo `domain` (10)](#grupo-domain-10) — 10 herramientas
- [Grupo `environment` (5)](#grupo-environment-5) — 5 herramientas
- [Grupo `shader` (7)](#grupo-shader-7) — 7 herramientas
- [Grupo `shader_graph` (8)](#grupo-shader_graph-8) — 8 herramientas
- [Grupo `navigation` (4)](#grupo-navigation-4) — 4 herramientas
- [Grupo `translation` (9)](#grupo-translation-9) — 9 herramientas
- [Grupo `physics` (9)](#grupo-physics-9) — 9 herramientas
- [Grupo `uid` (4)](#grupo-uid-4) — 4 herramientas
- [Grupo `utility` (7)](#grupo-utility-7) — 7 herramientas
- [Grupo `diff` (4)](#grupo-diff-4) — 4 herramientas
- [Grupo `import` (3)](#grupo-import-3) — 3 herramientas
- [Grupo `logs` (4)](#grupo-logs-4) — 4 herramientas
- [Grupo `debugger` (2)](#grupo-debugger-2) — 2 herramientas
- [Grupo `engine` (3)](#grupo-engine-3) — 3 herramientas
- [Extensión `dialogic` — Dialogic 2 (11)](#extensión-dialogic-dialogic-2-11) — 11 herramientas
- [Extensión `quest_weaver` — Nexus Quest Weaver (11)](#extensión-quest_weaver-nexus-quest-weaver-11) — 11 herramientas
- [Grupo `runtime` — el juego en ejecución (14)](#grupo-runtime-el-juego-en-ejecución-14) — 14 herramientas


## Herramientas meta (4)

Siempre visibles. Son el interfaz para explorar y activar el resto del catálogo: buscar, activar grupos, refrescar tras instalar extensiones y consultar el estado del puente.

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


## Herramientas de archivos (8)

Siempre visibles y funcionan **sin editor**: operan sobre los archivos del proyecto en disco. Sandboxadas a la raíz del proyecto.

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


## Herramientas del editor (51)

Visibles cuando el editor Godot está conectado. Operan sobre la escena abierta y el estado del editor; las de escritura marcan la escena como sin guardar (guárdala con scene_save o editor_save_all).


### Escenas (11)

#### `scene_close`

Cierra la pestaña de escena actual (o la escena indicada). Los cambios sin guardar se guardan primero si save=true (por defecto); con save=false se descartan.

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | no | Open scene to close (default: the active one) |
| `save` | boolean | no (por defecto true) | — |

#### `scene_create`

Crea una escena nueva con un nodo raíz del tipo indicado (por defecto Node2D llamado Root).

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | — |
| `root_type` | string | no (por defecto `Node2D`) | — |
| `root_name` | string | no (por defecto `Root`) | — |

#### `scene_get_changes`

Informa de las escenas abiertas, los cambios sin guardar y el estado de ejecución. · 🔎 solo lectura

_Sin parámetros._

#### `scene_get_tree`

Devuelve el árbol de nodos de la escena abierta (nombre, clase, hijos). · 🔎 solo lectura

_Sin parámetros._

#### `scene_instantiate`

Instancia una PackedScene dentro de la escena abierta.

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `scene_path` | string | **sí** | — |
| `parent` | string | no (por defecto `.`) | — |
| `name` | string | no | Node name (default: scene file stem) |

#### `scene_list`

Lista todas las escenas (.tscn) del proyecto, cuál es la principal y cuáles están abiertas. · 🔎 solo lectura

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `dir` | string | no (por defecto `res://`) | — |

#### `scene_open`

Abre una escena en el editor como pestaña activa.

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | Scene path, res://... |

#### `scene_run`

Ejecuta la escena actual (o la escena indicada) en el editor.

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | no | Optional scene to play |

#### `scene_save`

Guarda la escena abierta. · ♻️ idempotente

_Sin parámetros._

#### `scene_set_main_scene`

Fija la escena principal del proyecto (application/run/main_scene).

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | — |

#### `scene_stop`

Detiene el juego en ejecución. · ♻️ idempotente

_Sin parámetros._


### Nodos (14)

#### `node_call_method`

Llama a un método de un nodo con argumentos JSON.

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | — |
| `method` | string | **sí** | — |
| `args` | array | no (por defecto []) | — |

#### `node_connect_signal`

Conecta una señal de un nodo a un método de otro nodo (la conexión se guarda con la escena).

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | — |
| `signal` | string | **sí** | — |
| `target` | string | **sí** | NodePath of the target node |
| `method` | string | **sí** | — |
| `deferred` | boolean | no (por defecto false) | — |

#### `node_create`

Añade un nodo a la escena abierta bajo un padre (por defecto la raíz).

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `name` | string | **sí** | — |
| `type` | string | **sí** | Godot class, e.g. Sprite2D |
| `parent` | string | no (por defecto `.`) | — |
| `properties` | object | no | Property values set after creation |

#### `node_delete`

Elimina un nodo de la escena abierta por su ruta. · ⚠️ destructivo

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | NodePath from scene root |

#### `node_disconnect_signal`

Desconecta una conexión de señal entre dos nodos.

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | — |
| `signal` | string | **sí** | — |
| `target` | string | **sí** | — |
| `method` | string | **sí** | — |

#### `node_duplicate`

Duplica un nodo (con hijos, scripts y señales) bajo el mismo u otro padre.

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | — |
| `new_name` | string | no | Name for the copy (default: original + suffix) |
| `parent` | string | no | New parent NodePath (default: same parent) |

#### `node_get_property`

Lee una propiedad de un nodo de la escena abierta. · 🔎 solo lectura

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | — |
| `property` | string | **sí** | — |

#### `node_list_properties`

Lista los nombres de propiedades de un nodo (y sus valores actuales cuando son serializables). · 🔎 solo lectura

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | — |

#### `node_list_signals`

Lista las señales de un nodo y sus conexiones actuales. · 🔎 solo lectura

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | — |

#### `node_move_child`

Reordena un nodo entre sus hermanos (índice de hermano).

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | — |
| `index` | integer | **sí** | — |

#### `node_rename`

Renombra un nodo (los caracteres inválidos se sane; las colisiones entre hermanos llevan un sufijo numérico).

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | — |
| `new_name` | string | **sí** | — |

#### `node_reparent`

Mueve un nodo a otro padre, opcionalmente conservando su transformada global.

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | — |
| `new_parent` | string | **sí** | — |
| `keep_global_transform` | boolean | no (por defecto true) | — |

#### `node_set_property`

Escribe una propiedad de un nodo de la escena abierta.

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | — |
| `property` | string | **sí** | — |
| `value` | cualquier valor | **sí** | — |

#### `node_set_script`

Asocia un script a un nodo.

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | — |
| `script_path` | string | **sí** | — |


### Scripts (5)

#### `script_check`

Valida un archivo GDScript: lo parsea y reporta errores con número de línea. · 🔎 solo lectura

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | — |

#### `script_list`

Lista los archivos GDScript bajo un directorio. · 🔎 solo lectura

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `dir` | string | no (por defecto `res://`) | — |

#### `script_read`

Lee un archivo GDScript con números de línea (paginado). · 🔎 solo lectura

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | — |
| `line_start` | integer | no (por defecto 1) | — |
| `line_count` | integer | no (por defecto 400) | — |

#### `script_run_snippet`

Ejecuta una expresión GDScript corta en el contexto del editor (con un binding de `EditorInterface`); para consultas rápidas, no trabajo pesado.

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `code` | string | **sí** | — |

#### `script_write`

Escribe un archivo GDScript (crea o sobrescribe).

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | — |
| `content` | string | **sí** | — |


### Editor (10)

#### `editor_get_class_info`

Introspección de ClassDB: métodos, propiedades y señales de una clase. · 🔎 solo lectura

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `class_name` | string | **sí** | — |

#### `editor_get_info`

Versión de Godot, ruta del proyecto, estado de ejecución y escena abierta. · 🔎 solo lectura

_Sin parámetros._

#### `editor_get_selection`

Devuelve los nodos seleccionados actualmente en el editor. · 🔎 solo lectura

_Sin parámetros._

#### `editor_redo`

Rehace la última acción deshecha del editor.

_Sin parámetros._

#### `editor_refresh_filesystem`

Fuerza un reescaneo del sistema de archivos (tras añadir archivos desde fuera del editor). · ♻️ idempotente

_Sin parámetros._

#### `editor_reload_scene`

Recarga la escena abierta desde disco, descartando los cambios sin guardar. · ⚠️ destructivo

_Sin parámetros._

#### `editor_save_all`

Guarda todas las escenas actualmente abiertas. · ♻️ idempotente

_Sin parámetros._

#### `editor_screenshot`

Captura el viewport del editor como PNG (base64). view: "2d" (por defecto) o "3d"; elige la pantalla principal antes de capturar. · 🔎 solo lectura

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `view` | string | no (por defecto `2d`) | Main screen to capture |
| `output_path` | string | no | Optional res:// path to also save the PNG |

#### `editor_set_selection`

Selecciona nodos en el editor (reemplaza la selección actual).

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `nodes` | array de string | **sí** | NodePaths from the scene root of the nodes to select |

#### `editor_undo`

Deshace la última acción del historial de undo del editor (acciones de la UI del editor; las ediciones vía MCP no pasan por él).

_Sin parámetros._


### Proyecto (9)

#### `project_add_autoload`

Registra un singleton autoload.

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `name` | string | **sí** | — |
| `path` | string | **sí** | — |

#### `project_add_input_action`

Añade una acción de entrada (o asocia otro evento a una existente) y guarda project.godot. Tipo de evento: key | mouse | joypad_button | joypad_motion.

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `action` | string | **sí** | — |
| `event` | object | **sí** | — |

#### `project_find_missing_resources`

Escanea texto .tscn/.tres/.gd buscando referencias res:// que apuntan a archivos inexistentes. · 🔎 solo lectura

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `dir` | string | no (por defecto `res://`) | — |

#### `project_get_input_map`

Lista el input map del proyecto: acciones, deadzones y eventos asociados. · 🔎 solo lectura

_Sin parámetros._

#### `project_get_setting`

Lee un ajuste del proyecto (ProjectSettings). · 🔎 solo lectura

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `key` | string | **sí** | — |

#### `project_list_autoloads`

Lista los singleton autoload. · 🔎 solo lectura

_Sin parámetros._

#### `project_remove_autoload`

Elimina un singleton autoload. · ⚠️ destructivo

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `name` | string | **sí** | — |

#### `project_remove_input_action`

Elimina una acción del input map del proyecto. · ⚠️ destructivo

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `action` | string | **sí** | — |

#### `project_set_setting`

Escribe un ajuste del proyecto y guarda project.godot. Los strings se parsean con str_to_var, p.ej. `Vector2(10, 5)` o `"hola"` para valores con tipo.

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `key` | string | **sí** | — |
| `value` | cualquier valor | **sí** | — |


### Agente de runtime (2)

#### `runtime_agent_install`

Añade el autoload GodotMCPRuntime al proyecto para que cada ejecución del juego se conecte al hub de runtime. Surte efecto en la siguiente ejecución (F5 o scene.run). · ♻️ idempotente

_Sin parámetros._

#### `runtime_agent_uninstall`

Elimina el autoload GodotMCPRuntime del proyecto. · ⚠️ destructivo

_Sin parámetros._


## Grupo `tileset` — recursos TileSet (35)

Grupo a demanda (`discover_tools {"request": ["tileset"]}`). Edita el **recurso TileSet** (.tres) en disco: fuentes de atlas, tiles, alternativos, capas de física/navegación/oclusión/datos, animaciones y patrones. Todas sus herramientas operan sobre archivos guardados, no sobre la escena.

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


## Grupo `tilemap` — nodos TileMapLayer y celdas (21)

Grupo a demanda. Dibujo **normal** sobre los nodos TileMapLayer de la escena: pintar, leer, reemplazar y borrar celdas con un tile concreto por celda. Las herramientas en disco (`tilemap_list/read/stats`) funcionan sin editor; el resto requiere la escena abierta.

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


## Grupo `autotile` — terrenos nativos de Godot (18)

Grupo a demanda. Autotiling con los **terrenos nativos de Godot** (terrain sets): conjuntos y terrenos, asignación de tiles con bits de conexión (peering) y pintado que elige el tile que encaja con los vecinos. La definición opera sobre el archivo TileSet; el pintado requiere editor.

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


## Grupo `better_terrain` — extensión Better Terrain (25)

Grupo a demanda. Adaptador del addon **Better Terrain** de Portponky: terrenos con categorías y decoración, tipos de tile con conexión y simetría, y pintado con su solver. Responde `UNSUPPORTED` si el addon no está instalado y activado en el proyecto.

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


## Grupo `animation` (9)

Grupo a demanda. Animaciones de AnimationPlayer en la escena abierta.

#### `animation_add_track`

Añade una pista a una animación. track_type: value, position_3d, rotation_3d, scale_3d, blend_shape, method, bezier, audio, animation. La ruta de pista es <nodo>:<propiedad> en las de valor.

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `player_path` | string | **sí** | — |
| `animation` | string | **sí** | — |
| `track_type` | string | **sí** | — |
| `node_path` | string | **sí** | — |
| `property` | string | no | Sub-property, e.g. position:x (value tracks) |

#### `animation_create`

Crea una animación vacía en una librería (la librería por defecto si se omite).

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `player_path` | string | **sí** | — |
| `animation` | string | **sí** | — |
| `library` | string | no (por defecto ``) | — |
| `length` | number | no (por defecto 1.0) | — |
| `loop` | boolean | no (por defecto false) | — |

#### `animation_list`

Lista las animaciones de un AnimationPlayer de la escena abierta (librerías, autoplay, animación actual). · 🔎 solo lectura

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `player_path` | string | **sí** | — |

#### `animation_read`

Lee una animación: duración, modo de loop, step y todas las pistas con sus claves. · 🔎 solo lectura

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `player_path` | string | **sí** | — |
| `animation` | string | **sí** | — |

#### `animation_remove`

Elimina una animación de su librería. · ⚠️ destructivo

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `player_path` | string | **sí** | — |
| `animation` | string | **sí** | — |

#### `animation_remove_keyframe`

Elimina un keyframe de una pista: por índice de clave, o todas las claves en un instante dado (la más cercana en 0.001s). · ⚠️ destructivo

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `player_path` | string | **sí** | — |
| `animation` | string | **sí** | — |
| `track_index` | integer | **sí** | — |
| `key_index` | integer | no | key position in the track (0..keys-1) |
| `time` | number | no | alternative to key_index: remove the key at this time |

#### `animation_remove_track`

Elimina una pista (y sus claves) de una animación. · ⚠️ destructivo

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `player_path` | string | **sí** | — |
| `animation` | string | **sí** | — |
| `track_index` | integer | **sí** | — |

#### `animation_set_keyframe`

Inserta un keyframe: las pistas de valor toman `value` (decodificado de dicts x/y o r/g/b); las de método toman `method` (+ `args`).

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `player_path` | string | **sí** | — |
| `animation` | string | **sí** | — |
| `track_index` | integer | **sí** | — |
| `time` | number | **sí** | — |
| `value` | cualquier valor | no | — |
| `method` | string | no | — |
| `args` | array | no | — |

#### `animation_set_param`

Actualiza ajustes de una animación: length (segundos), loop_mode (0=ninguno, 1=lineal, 2=pingpong), step (intervalo).

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `player_path` | string | **sí** | — |
| `animation` | string | **sí** | — |
| `length` | number | no | — |
| `loop_mode` | integer | no | — |
| `step` | number | no | — |


## Grupo `audio` (7)

Grupo a demanda. Buses de audio y efectos (AudioServer del editor).

#### `audio_add_bus`

Añade un bus de audio (opcionalmente en un índice dado) y lo nombra.

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `name` | string | no | — |
| `at` | integer | no | Insert position (default: last) |
| `send` | string | no | Target bus name (default Master) |

#### `audio_add_effect`

Añade un efecto de audio a un bus por nombre de clase (p.ej. AudioEffectReverb, AudioEffectDelay, AudioEffectCompressor).

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `bus` | string | **sí** | — |
| `effect` | string | **sí** | — |

#### `audio_get_buses`

Lista los buses de audio con volumen, flags solo/mute/bypass, sends y efectos. · 🔎 solo lectura

_Sin parámetros._

#### `audio_remove_bus`

Elimina un bus de audio por nombre o índice. Los buses que le envían se redirigen a Master; Master no se puede eliminar. Usa audio.save_layout para persistir los cambios. · ⚠️ destructivo

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `bus` | string | **sí** | Bus name or index |

#### `audio_remove_effect`

Elimina un efecto de un bus por índice. · ⚠️ destructivo

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `bus` | string | **sí** | — |
| `effect_index` | integer | **sí** | — |

#### `audio_save_layout`

Persiste la disposición de buses actual en default_bus_layout.tres (referenciado desde los ajustes del proyecto).

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | no (por defecto `res://default_bus_layout.tres`) | — |

#### `audio_set_bus`

Actualiza un bus: name, volume_db, solo, mute, bypass_fx o send.

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `bus` | string | no | Bus name or index |
| `name` | string | no | — |
| `volume_db` | number | no | — |
| `solo` | boolean | no | — |
| `mute` | boolean | no | — |
| `bypass_fx` | boolean | no | — |
| `send` | string | no | — |


## Grupo `resources` (6)

Grupo a demanda. Recursos .tres/.res genéricos: leer, crear y escribir propiedades.

#### `resources_create`

Crea un archivo de recurso nuevo a partir de una clase (materiales, temas, curvas, gradientes, formas...).

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | — |
| `class_name` | string | **sí** | — |

#### `resources_list`

Lista archivos de recursos (.tres/.res) bajo un directorio con su clase de recurso. · 🔎 solo lectura

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `dir` | string | no (por defecto `res://`) | — |
| `limit` | integer | no (por defecto 100) | — |

#### `resources_read`

Lee un recurso: clase, script y todas las propiedades serializables. · 🔎 solo lectura

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | — |

#### `resources_read_theme`

Lee un recurso Theme: tipos con sus colores, fuentes, tamaños y estilos. · 🔎 solo lectura

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | — |

#### `resources_set_material_param`

Fija un parámetro de material (shader/base) en un recurso de material y lo guarda.

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | — |
| `param` | string | **sí** | — |
| `value` | cualquier valor | **sí** | — |

#### `resources_write`

Fija propiedades de un recurso y lo guarda. Los strings se parsean con str_to_var, p.ej. `Vector3(1, 2, 3)` o `Color(1, 0, 0)`.

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | — |
| `properties` | object | **sí** | {name: value} |


## Grupo `domain` (10)

Grupo a demanda. Datos de dominio: curvas, gradientes, rutas, esqueletos, multimesh, probes y ruido.

#### `domain_curve_create`

Crea un recurso Curve (.tres) desde puntos de control (dicts {"x": time, "y": value}).

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | — |
| `points` | array de object | **sí** | — |
| `min_value` | number | no (por defecto 0.0) | — |
| `max_value` | number | no (por defecto 1.0) | — |

#### `domain_curve_read`

Lee un recurso Curve/Curve2D/Curve3D: puntos y rangos. · 🔎 solo lectura

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | — |

#### `domain_gradient_create`

Crea un recurso Gradient (.tres) desde paradas: [{"offset": 0.0, "color": {"r":..,"g":..,"b":..}}].

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | — |
| `stops` | array de object | **sí** | — |

#### `domain_gradient_read`

Lee un recurso Gradient: offsets y colores. · 🔎 solo lectura

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | — |

#### `domain_multimesh_read`

Lee un nodo MultiMeshInstance3D: número de instancias, formato de transformada y resumen del mesh. · 🔎 solo lectura

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `scene` | string | **sí** | — |
| `node` | string | **sí** | — |

#### `domain_noise_create`

Crea un recurso FastNoiseLite (.tres); noise_type: opensimplex2 | opensimplex2s | cellular | perlin | valuecubic | value.

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | — |
| `seed` | integer | no (por defecto 0) | — |
| `noise_type` | string | no (por defecto `opensimplex2`) | — |
| `frequency` | number | no (por defecto 0.01) | — |

#### `domain_path_list`

Lista todos los nodos Path2D/Path3D de las escenas del proyecto (o de una escena). · 🔎 solo lectura

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `scene` | string | no | Limit to one scene path. |

#### `domain_path_read`

Lee la curva de un nodo Path2D/Path3D en una escena: todos sus puntos de control. · 🔎 solo lectura

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `scene` | string | **sí** | — |
| `node` | string | **sí** | — |

#### `domain_probe_read`

Lee las propiedades de un ReflectionProbe/LightmapProbe desde una escena. · 🔎 solo lectura

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `scene` | string | **sí** | — |
| `node` | string | **sí** | — |

#### `domain_skeleton_read`

Lee un nodo Skeleton3D en una escena: huesos con nombres, padres y transformadas rest. · 🔎 solo lectura

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `scene` | string | **sí** | — |
| `node` | string | **sí** | — |


## Grupo `environment` (5)

Grupo a demanda. Recursos Environment y worlds de las escenas 3D.

#### `environment_create`

Crea un Environment (.tres) desde un preset: basic | day | night | studio.

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | — |
| `preset` | string | no (por defecto `basic`) | — |

#### `environment_list`

Lista recursos Environment (.tres) y escenas con environment en su World3D. · 🔎 solo lectura

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `dir` | string | no (por defecto `res://`) | — |
| `limit` | integer | no (por defecto 100) | — |

#### `environment_read`

Lee un recurso Environment: todas las propiedades de almacenamiento. · 🔎 solo lectura

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | — |

#### `environment_read_scene_world`

Lee el environment del World3D de una escena (environment + camera attributes). · 🔎 solo lectura

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `scene` | string | **sí** | — |

#### `environment_set_param`

Fija una propiedad de un Environment y guarda (p.ej. fog_enabled, glow_enabled).

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | — |
| `property` | string | **sí** | — |
| `value` | cualquier valor | **sí** | — |


## Grupo `shader` (7)

Grupo a demanda. Archivos .gdshader: CRUD, plantillas, validación y uniforms.

#### `shader_create`

Crea un archivo de shader desde una plantilla: canvas_item | spatial | particles | sky | fog, o código propio.

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | — |
| `template` | string | no (por defecto `canvas_item`) | — |
| `code` | string | no | Custom code (overrides the template). |

#### `shader_include_create`

Crea un archivo include .gdshaderinc.

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | — |
| `code` | string | no (por defecto `// shared helpers`) | — |

#### `shader_list`

Lista archivos de shader (.gdshader, .gdshaderinc) con su shader_type. · 🔎 solo lectura

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `dir` | string | no (por defecto `res://`) | — |

#### `shader_params`

Extrae los uniforms de un shader: nombre, tipo, hint y valor por defecto; además los render modes. · 🔎 solo lectura

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | — |

#### `shader_read`

Lee el código de un shader (o de uno de sus archivos include). · 🔎 solo lectura

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | — |

#### `shader_validate`

Valida código de shader: shader_type, estructura de funciones, llaves balanceadas y declaración de uniforms. No compila el código GPU. · 🔎 solo lectura

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | no | — |
| `code` | string | no | Inline code (overrides path). |

#### `shader_write`

Escribe el código de un shader (sobrescribe; valida antes con shader.validate).

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | — |
| `code` | string | **sí** | — |


## Grupo `shader_graph` (8)

Grupo a demanda. Grafos VisualShader: nodos, conexiones y parámetros.

#### `vshader_connect`

Conecta los puertos de dos nodos (from_node/from_port → to_node/to_port) y guarda.

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | — |
| `from_node` | integer | **sí** | — |
| `from_port` | integer | **sí** | — |
| `to_node` | integer | **sí** | — |
| `to_port` | integer | **sí** | — |

#### `vshader_disconnect`

Desconecta los puertos de dos nodos y guarda.

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | — |
| `from_node` | integer | **sí** | — |
| `from_port` | integer | **sí** | — |
| `to_node` | integer | **sí** | — |
| `to_port` | integer | **sí** | — |

#### `vshader_list`

Lista los recursos VisualShader (.tres) con su modo. · 🔎 solo lectura

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `dir` | string | no (por defecto `res://`) | — |

#### `vshader_node_add`

Añade una clase VisualShaderNode (p.ej. VisualShaderNodeTexture2D) en una posición del grafo y guarda.

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | — |
| `class_name` | string | **sí** | — |
| `x` | number | no (por defecto 0.0) | — |
| `y` | number | no (por defecto 0.0) | — |
| `id` | integer | no | Optional explicit id. |

#### `vshader_node_remove`

Elimina un nodo (y sus conexiones) de un VisualShader y guarda.

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | — |
| `id` | integer | **sí** | — |

#### `vshader_node_types`

Catálogo de clases VisualShaderNode utilizables con vshader.node_add. · 🔎 solo lectura

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `filter` | string | no | Case-insensitive substring (e.g. texture, color). |

#### `vshader_read`

Lee un grafo VisualShader: modo, ids de nodos con posiciones y todas las conexiones. Las clases de nodo aparecen en el .tres crudo (resources.read). · 🔎 solo lectura

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | — |

#### `vshader_set_node_param`

Fija una propiedad de un nodo del grafo (p.ej. `constant` en constantes de color/vec, `function` en nodos func) y guarda.

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | — |
| `id` | integer | **sí** | — |
| `property` | string | **sí** | — |
| `value` | cualquier valor | **sí** | — |


## Grupo `navigation` (4)

Grupo a demanda. Regiones de navegación y recursos navmesh 2D/3D.

#### `navigation_create_mesh`

Crea un recurso NavigationMesh (3D) o NavigationPolygon (2D) (.tres) desde listas de vértices e índices de polígonos.

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | — |
| `dimension` | string | no (por defecto `3d`) | — |
| `vertices` | array de object | no | {x,y(,z)} points |
| `polygons` | array de array | no | — |

#### `navigation_list_regions`

Lista los nodos NavigationRegion2D/3D en las escenas del proyecto (o de una escena). · 🔎 solo lectura

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `scene` | string | no | — |

#### `navigation_read_mesh`

Lee un recurso NavigationMesh/NavigationPolygon: vértices y polígonos. · 🔎 solo lectura

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | — |

#### `navigation_read_region`

Lee una región de navegación: vértices del navmesh y número de polígonos. · 🔎 solo lectura

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `scene` | string | **sí** | — |
| `node` | string | **sí** | — |


## Grupo `translation` (9)

Grupo a demanda. Traducciones: tablas CSV, archivos .po y registro en project.godot.

#### `translation_add_key`

Añade una fila (clave + traducciones por locale) a una tabla CSV.

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | — |
| `key` | string | **sí** | — |
| `values` | object | no | {locale: text} |

#### `translation_create`

Crea una tabla CSV con cabecera [key, locale1, locale2, ...].

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | — |
| `locales` | array de string | **sí** | — |

#### `translation_create_po`

Crea un archivo .po (gettext) desde una tabla CSV: msgid = clave, msgstr por locale.

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | — |
| `csv` | string | **sí** | — |
| `locale` | string | **sí** | — |

#### `translation_list`

Lista archivos de traducción (.csv, .po) y las traducciones registradas del proyecto (project.godot). · 🔎 solo lectura

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `dir` | string | no (por defecto `res://`) | — |

#### `translation_read`

Lee una tabla CSV de traducciones: claves con todas sus columnas de locale. · 🔎 solo lectura

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | — |

#### `translation_register`

Registra un archivo de traducción en project.godot (internationalization/locale/translations).

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | — |

#### `translation_remove_key`

Elimina una fila (clave y sus traducciones) de una tabla CSV. · ⚠️ destructivo

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | — |
| `key` | string | **sí** | — |

#### `translation_unregister`

Quita un archivo de traducción de la lista registrada en project.godot.

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | — |

#### `translation_write`

Escribe una tabla CSV completa (reemplaza las filas): rows = [{"key":..,"values":{locale: texto}}].

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | — |
| `rows` | array de object | **sí** | — |


## Grupo `physics` (9)

Grupo a demanda. Joints, materiales de física, capas de colisión y polígonos 2D.

#### `physics_collision_layers_read`

Lee las capas de colisión con nombre y los ajustes de física 2D/3D de project.godot. · 🔎 solo lectura

_Sin parámetros._

#### `physics_collision_polygon_set_points`

Fija los puntos del polígono de un nodo CollisionPolygon2D de la escena abierta desde [[x,y], ...].

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `scene_node` | string | **sí** | — |
| `points` | array de array | **sí** | — |

#### `physics_joint_create`

Añade un nodo de joint de física a la escena abierta (PinJoint2D, HingeJoint3D...). Posición vía {x,y(,z)}.

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `class_name` | string | **sí** | — |
| `name` | string | no | — |
| `parent` | string | no (por defecto `.`) | — |
| `position` | object | no | — |

#### `physics_joint_delete`

Elimina un nodo joint de la escena abierta. · ⚠️ destructivo

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `scene_node` | string | **sí** | joint node path in the open scene ("Node/Path") |

#### `physics_joint_list`

Lista los nodos joint en las escenas del proyecto (o de una escena) con sus parámetros. · 🔎 solo lectura

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `scene` | string | no | — |

#### `physics_joint_set_param`

Fija un parámetro de un joint en la escena abierta (p.ej. softness, bias, angular_limit).

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `scene_node` | string | **sí** | "scene.tscn:Node/Path" |
| `property` | string | **sí** | — |
| `value` | cualquier valor | no | — |

#### `physics_material_create`

Crea un recurso PhysicsMaterial (.tres) con fricción y rebote.

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | — |
| `friction` | number | no (por defecto 1.0) | — |
| `bounce` | number | no (por defecto 0.0) | — |
| `rough` | boolean | no (por defecto true) | — |
| `absorbent` | boolean | no (por defecto false) | — |

#### `physics_material_list`

Lista recursos PhysicsMaterial (.tres) con su fricción y rebote. · 🔎 solo lectura

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `dir` | string | no (por defecto `res://`) | — |

#### `physics_material_read`

Lee un recurso PhysicsMaterial: friction, bounce, rough, absorbent. · 🔎 solo lectura

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | — |


## Grupo `uid` (4)

Grupo a demanda. UIDs de recursos (Godot 4.4+): lookup, detección de faltantes y registro.

#### `uid_get`

Devuelve el string uid:// de un archivo res:// (sidecar .uid o cabecera de .tscn/.tres; vacío si no tiene). Nunca registra. · 🔎 solo lectura

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | — |

#### `uid_list_missing`

Lista los assets res:// que aún no tienen UID (sin sidecar ni uid en cabecera). · 🔎 solo lectura

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `limit` | integer | no (por defecto 100) | — |

#### `uid_lookup`

Resuelve un UID numérico a su ruta res:// (vacío si es desconocido). · 🔎 solo lectura

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `uid` | integer | **sí** | — |

#### `uid_update`

Registra en ResourceUID los assets sin UID (el editor escribe los sidecars al guardar/escanear).

_Sin parámetros._


## Grupo `utility` (7)

Grupo a demanda. Utilidades: texturas, atlas, styleboxes, catálogo de señales, GDExtension y C#.

#### `utility_atlas_create`

Crea un recurso AtlasTexture (.tres) sobre un archivo de textura con una región {x,y,w,h}.

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | — |
| `atlas` | string | **sí** | — |
| `region` | object | **sí** | {x, y, w, h} |

#### `utility_csproj_list`

Lista los archivos .csproj y el estado de C# del proyecto. · 🔎 solo lectura

_Sin parámetros._

#### `utility_gdextension_read`

Lee un archivo .gdextension: configuración, librerías de entrada y compatibilidades. · 🔎 solo lectura

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | — |

#### `utility_signal_catalog`

Lista todas las señales de una clase (nativa o con script) con los nombres y tipos de sus argumentos. · 🔎 solo lectura

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `class_name` | string | **sí** | — |
| `script` | string | no | Script path for custom signals (overrides class_name) |

#### `utility_stylebox_read`

Lee un recurso StyleBox (.tres): tipo y propiedades de almacenamiento. · 🔎 solo lectura

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | — |

#### `utility_texture_info`

Lee una textura o imagen: tamaño, formato, mipmaps y alfa. · 🔎 solo lectura

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | — |

#### `utility_texture_list`

Lista archivos de textura (png, jpg, webp, svg, tga, bmp) con su tamaño. · 🔎 solo lectura

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `dir` | string | no (por defecto `res://`) | — |


## Grupo `diff` (4)

Grupo a demanda. Comparaciones: escenas, recursos, escena en vivo y archivos de texto.

#### `diff_resources`

Compara dos recursos .tres: propiedades añadidas/eliminadas/cambiadas. · 🔎 solo lectura

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `from` | string | **sí** | — |
| `to` | string | **sí** | — |

#### `diff_scene_live`

Compara la escena abierta en el editor con su último archivo guardado: cambios de nodos y propiedades sin guardar. · 🔎 solo lectura

_Sin parámetros._

#### `diff_scenes`

Compara dos archivos .tscn: nodos añadidos/eliminados y propiedades cambiadas. · 🔎 solo lectura

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `from` | string | **sí** | — |
| `to` | string | **sí** | — |

#### `diff_text`

Compara dos archivos de texto línea a línea (resumen de cambios estilo unified). · 🔎 solo lectura

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `from` | string | **sí** | — |
| `to` | string | **sí** | — |


## Grupo `import` (3)

Grupo a demanda. Archivos .import: opciones de los importadores aplicadas en el próximo reimport.

#### `import_list`

Lista archivos .import (o los de un asset) con su tipo de importador. · 🔎 solo lectura

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `asset` | string | no | List just this asset (path without .import). |

#### `import_read`

Lee un archivo .import: importador, archivo fuente y todos los valores de opciones. · 🔎 solo lectura

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | — |

#### `import_write`

Fija opciones del importador en un archivo .import (p.ej. compress/mode, mipmaps/generate). El editor las aplica en el próximo reimport.

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | — |
| `options` | object | **sí** | {key: value} inside [params] |


## Grupo `logs` (4)

Grupo a demanda. Logs del juego en user://logs/: listar, leer, limpiar.

#### `logs_clear`

Borra todos los archivos bajo user://logs/. · ⚠️ destructivo

_Sin parámetros._

#### `logs_list`

Lista los archivos de log bajo user://logs/ (un godot.log por cada ejecución del juego, más backups). · 🔎 solo lectura

_Sin parámetros._

#### `logs_read`

Lee un log (por defecto user://logs/godot.log, la última ejecución): texto completo o las últimas N líneas. · 🔎 solo lectura

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | no | user://logs/ relative name |
| `tail` | integer | no | Return only the last N lines (0 = all) |
| `filter` | string | no | Only lines containing this substring |

#### `logs_user_dir`

Localiza el directorio user:// del proyecto (donde viven los logs). · 🔎 solo lectura

_Sin parámetros._


## Grupo `debugger` (2)

Grupo a demanda. Diagnóstico del proceso del editor: rendimiento y memoria.

#### `debugger_memory`

Memoria del proceso del editor: RAM física, libre y disponible según el SO. · 🔎 solo lectura

_Sin parámetros._

#### `debugger_performance`

Rendimiento en vivo del proceso del editor: FPS, tiempo de física/proceso, draw calls, objetos, huérfanos, memoria de vídeo y texturas. · 🔎 solo lectura

_Sin parámetros._


## Grupo `engine` (3)

Grupo a demanda. Información del motor y exportación del proyecto.

#### `engine_export`

Exporta el proyecto con un preset de exportación (se ejecuta en el proceso del editor; necesita las plantillas de exportación instaladas).

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `preset` | string | **sí** | Preset name from export_presets.cfg (default: the first one) |
| `output_path` | string | no | Where to write the exported file (empty = editor default) |
| `debug` | boolean | no (por defecto true) | — |

#### `engine_info`

Versión del motor, features, ruta del ejecutable y rutas del proyecto. · 🔎 solo lectura

_Sin parámetros._

#### `engine_presets`

Lista los presets de exportación: nombres, plataformas, targets y modo de exportación de scripts (export_presets.cfg). · 🔎 solo lectura

_Sin parámetros._


## Extensión `dialogic` — Dialogic 2 (11)

Grupo a demanda (requiere el addon **Dialogic 2** instalado). Timelines, personajes, variables, estilos y glosarios.

#### `dialogic_add_glossary_entry`

Añade una entrada a un glosario (.tres).

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | — |
| `key` | string | **sí** | — |
| `name` | string | **sí** | — |
| `text` | string | **sí** | — |

#### `dialogic_create_character`

Crea un personaje (.dch) con nombre visible, color y opcionalmente una imagen de retrato.

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | — |
| `display_name` | string | **sí** | — |
| `color` | string | no | — |
| `portrait_image` | string | no | — |

#### `dialogic_get_variables`

Lee el diccionario de variables de Dialogic definido en los ajustes del proyecto. · 🔎 solo lectura

_Sin parámetros._

#### `dialogic_list_characters`

Lista los personajes de Dialogic (archivos .dch). · 🔎 solo lectura

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `dir` | string | no (por defecto `res://`) | — |

#### `dialogic_list_glossary`

Lista los archivos de glosario y sus entradas (nombre, título, texto). · 🔎 solo lectura

_Sin parámetros._

#### `dialogic_list_styles`

Lista los estilos de Dialogic (archivos .tres con un script dialogic_style). · 🔎 solo lectura

_Sin parámetros._

#### `dialogic_list_timelines`

Lista los timelines de Dialogic (archivos .dtl). · 🔎 solo lectura

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `dir` | string | no (por defecto `res://`) | — |

#### `dialogic_read_character`

Lee un personaje (.dch): nombre visible, color, retratos, descripción. · 🔎 solo lectura

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | — |

#### `dialogic_read_timeline`

Lee el texto de un timeline (.dtl) con números de línea. · 🔎 solo lectura

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | — |

#### `dialogic_set_variable`

Fija una variable por defecto de Dialogic (una ruta con puntos crea diccionarios anidados).

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `name` | string | **sí** | — |
| `value` | cualquier valor | **sí** | — |

#### `dialogic_write_timeline`

Escribe un timeline (.dtl): un evento por línea; eventos join/leave/text, opciones indentadas con tabs.

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | — |
| `content` | string | **sí** | — |


## Extensión `quest_weaver` — Nexus Quest Weaver (11)

Grupo a demanda (requiere el addon **Nexus Quest Weaver** instalado). Blueprints de misiones: contexto, grafo de nodos, tareas y estado en vivo.

#### `quest_add_node`

Añade un nodo de flujo: branch, random, parallel, synchronize, event_listener, set_variable, jump, anchor, comment.

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | — |
| `node_type` | string | **sí** | — |
| `node_id` | string | **sí** | — |
| `properties` | object | no | — |

#### `quest_add_task`

Añade un nodo Task con objetivos. Disparador del objetivo: MANUAL=0, ITEM_COLLECT=1, LOCATION_ENTER=2, INTERACT=3, KILL=4.

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | — |
| `task_id` | string | **sí** | — |
| `description` | string | no | — |
| `objectives` | array | no | [{id, trigger_type, requirements, trigger_params}] |

#### `quest_connect`

Conecta dos nodos (del puerto de salida al puerto de entrada).

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | — |
| `from` | string | **sí** | — |
| `from_port` | integer | no (por defecto 0) | — |
| `to` | string | **sí** | — |
| `to_port` | integer | no (por defecto 0) | — |

#### `quest_create`

Crea un blueprint de misión nuevo con un nodo de contexto (tipo de misión MAIN o SIDE) y un nodo Start.

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | — |
| `quest_id` | string | **sí** | — |
| `title` | string | **sí** | — |
| `description` | string | no | — |
| `main` | boolean | no (por defecto false) | — |

#### `quest_get_state`

Lee el estado en vivo de las misiones (requiere el juego en ejecución con un QuestController): disponibles/activas/completadas/fallidas. · 🔎 solo lectura

_Sin parámetros._

#### `quest_list`

Lista los blueprints de misiones (archivos .quest) con sus ids y títulos. · 🔎 solo lectura

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `dir` | string | no (por defecto `res://quests`) | — |

#### `quest_read`

Lee un blueprint: nodo de contexto (id, título, descripción, recompensas, tipo), nodos del grafo y conexiones. · 🔎 solo lectura

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | — |

#### `quest_remove_node`

Elimina un nodo (y sus conexiones) del grafo. · ⚠️ destructivo

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | — |
| `node_id` | string | **sí** | — |

#### `quest_save`

Guarda un blueprint tras editarlo (también reescanea para que el grafo del editor se actualice).

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | — |

#### `quest_set_info`

Actualiza el id, título o descripción de una misión.

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | — |
| `title` | string | no | — |
| `description` | string | no | — |
| `quest_id` | string | no | — |

#### `quest_set_rewards`

Fija el array de recompensas de la misión (lista de {label, amount} o diccionarios libres).

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | — |
| `rewards` | array | **sí** | — |


## Grupo `runtime` — el juego en ejecución (14)

Grupo a demanda. Controla el **juego en ejecución** (se conecta al hub de runtime tras runtime_agent_install + ejecutar el juego). Sin editor una vez el juego está arriba; freeze/step para depurar fotograma a fotograma.

#### `runtime_call_method`

Llama a un método de un nodo del juego en ejecución y devuelve su resultado.

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | — |
| `method` | string | **sí** | — |
| `args` | array | no | Positional arguments (decoded like `value`). |

#### `runtime_emit_signal`

Emite una señal en un nodo del juego en ejecución con los argumentos dados.

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | — |
| `signal` | string | **sí** | — |
| `args` | array | no | — |

#### `runtime_eval`

Ejecuta un fragmento de GDScript dentro del juego en ejecución. El fragmento se convierte en el cuerpo de `_run()` de un Node temporal añadido bajo la ESCENA ACTUAL (las rutas relativas se resuelven desde ese nodo: usa `../Nombre` o `/root/Escena/Nombre`; usa `return valor` para devolver un resultado).

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `code` | string | **sí** | GDScript statements, e.g. `var p = get_node("Player"); return p.position`. |

#### `runtime_freeze`

Pausa el juego en ejecución (SceneTree.paused). Los nodos con PROCESS_MODE_ALWAYS (la UI, el propio agente) siguen corriendo.

_Sin parámetros._

#### `runtime_get_node`

Lee propiedades de un nodo del juego en ejecución. Sin `properties`, devuelve todas las de tipos simples. · 🔎 solo lectura

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | NodePath inside the running scene tree, e.g. "Player" or "UI/HealthBar" |
| `properties` | array de string | no | Property names to read (default: all simple ones). |

#### `runtime_get_tree`

Serializa el árbol de escena en vivo del juego en ejecución (nombre, clase, ruta, hijos). · 🔎 solo lectura

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `max_depth` | integer | no | Max tree depth (default 12). |
| `max_nodes` | integer | no | Max nodes serialized (default 2000). |
| `from` | string | no | Subtree root NodePath (default: current scene). |

#### `runtime_input`

Inyecta entrada en el juego en ejecución. Una de: {"type":"key","key":"X","pressed":true,...modificadores}, {"type":"mouse_button","button_index":1,"position":{...},"pressed":true}, {"type":"mouse_motion","position":{...},"relative":{...}}, {"type":"action","action":"jump","pressed":true,"strength":1.0}.

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `event` | object | **sí** | Input event spec (see description). |

#### `runtime_install`

Añade el agente autoload GodotMCPRuntime al proyecto (vía el addon del editor). Después, cada ejecución del juego (F5 o scene.run) se conecta al hub de runtime automáticamente. El agente solo corre dentro del juego y queda inactivo sin daño cuando el servidor MCP está apagado.

_Sin parámetros._

#### `runtime_ping`

Comprueba el canal de runtime: devuelve versión de Godot, pid, escena actual, estado de pausa y FPS del juego EN EJECUCIÓN. · 🔎 solo lectura

_Sin parámetros._

#### `runtime_screenshot`

Captura el viewport del juego en ejecución como PNG (base64, opcionalmente guardado en output_path). Falla con elegancia en ejecuciones headless. · 🔎 solo lectura

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `output_path` | string | no | Absolute or user:// path to also save the PNG. |

#### `runtime_set_node`

Fija una propiedad de un nodo del juego en ejecución. Vectores/colores como dicts {"x":..,"y":..} / {"r":..,"g":..,"b":..,"a":..}.

| Parámetro | Tipo | Obligatorio | Descripción |
| --- | --- | --- | --- |
| `path` | string | **sí** | — |
| `property` | string | **sí** | — |
| `value` | cualquier valor | **sí** | JSON value; x/y(/z) dicts become Vector2/3, r/g/b(/a) becomes Color. |

#### `runtime_step`

Avanza un juego congelado exactamente un fotograma renderizado y vuelve a congelarlo. Falla si el juego no está congelado.

_Sin parámetros._

#### `runtime_unfreeze`

Reanuda un juego pausado.

_Sin parámetros._

#### `runtime_uninstall`

Elimina el autoload GodotMCPRuntime del proyecto (vía el addon del editor). · ⚠️ destructivo

_Sin parámetros._
