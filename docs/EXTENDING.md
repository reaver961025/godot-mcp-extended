# Extender godot-mcp-extended con GDScript

Añadir tus propias herramientas **no requiere cambios en el servidor Go**: basta con soltar un archivo GDScript con `class_name` que extienda `MCPExtension` en una de las ubicaciones que el addon escanea. El addon lo descubre al arrancar y en cada llamada a `refresh_tools` (hot reload). Los derechos de habilitación/deshabilitación por suite viven en `res://.godot-mcp/extensions.cfg` (el panel del editor los gestiona).

## Ubicaciones de descubrimiento (2.0)

| Ubicación | Uso |
| --- | --- |
| `res://addons/godot_mcp_extended/extensions/**` | Suites builtin del core (motor, tiles nativos...). |
| `res://addons/*/mcp_extensions/**` | **Addons de extensión instalables** (p. ej. los de [godot-mcp-extensions](https://github.com/reaver961025/godot-mcp-extensions): `mcp_ext_better_terrain`, `mcp_ext_dialogic`, `mcp_ext_quest_weaver` — cada uno se instala por separado y tiene su release de GitHub). |
| `res://mcp_extensions/**` | Suites sueltas del proyecto. |

Además del escaneo por directorio, cualquier clase global con `base = MCPExtension` se descubre por la lista de clases del editor, así que también valen scripts colocados en cualquier otra carpeta del proyecto.

## Ejemplo mínimo

`my_gameplay_tools.gd` (en cualquier carpeta del proyecto):

```gdscript
@tool
class_name MyGameplayTools
extends MCPExtension


func register(registry: MCPToolRegistry, _server: Node) -> void:
        registry.add("gameplay.spawn_wave", _spawn_wave,
                MCPToolOptions.new() \
                        .with_description("Spawn an enemy wave of the given size at origin.") \
                        .with_schema({
                                "type": "object",
                                "properties": {
                                        "size": {"type": "integer", "default": 5},
                                },
                        }) \
                        .with_group("gameplay", "Project-specific gameplay tools", ["enemy", "wave", "spawn"]))
        # ...más registry.add()


func _spawn_wave(params: Dictionary) -> Dictionary:
        var size := int(params.get("size", 5))
        # Llama aquí a tus sistemas del juego.
        return {"success": true, "spawned": size}
```

Tras añadir (o editar) el archivo, llama a `refresh_tools` desde tu cliente IA; las herramientas de la extensión aparecen al instante en `search_tools` / `tools/list`.

## Empaquetar una extensión instalable

1. Crea el addon `addons/mi_ext_addon/mcp_extensions/` con una o varias suites.
2. Añade el manifest `mcp_extension.json` en la raíz del addon (el marketplace del panel lo usa para detectar la versión instalada):

```json
{
  "id": "mi_ext_addon",
  "name": "MCP Extension: Mi addon",
  "version": "1.0.0",
  "group": "mi_addon",
  "tools": 3,
  "suite_script": "mcp_extensions/mi_suite.gd",
  "requires": {"addon": "el-addon-tercero", "path": "res://addons/el-addon-tercero",
               "url": "https://github.com/..."},
  "min_core_version": "2.0.0"
}
```

3. (Opcional pero recomendado) `plugin.cfg` + `plugin.gd` mínimos para gestionar la extensión desde la UI de Godot — el loader no los necesita.
4. Publica un release en GitHub: tag `<id>-v<semver>` y asset `<id>-<semver>.zip` que contenga `addons/<tu-addon>/…` — el tab **Catálogo** del panel lo listará e instalará a demanda. `scripts/build_release.py` y `scripts/publish_releases.py` de [godot-mcp-extensions](https://github.com/reaver961025/godot-mcp-extensions) hacen exactamente eso y sirven de plantilla.

## Referencia

### `MCPExtension`

| Miembro | Significado |
| --- | --- |
| `register(registry: MCPToolRegistry, server: Node)` | Sobrescríbelo. Registra aquí todas tus herramientas. `server` es el nodo MCP del editor (usa `server.get_undo_redo()` para acciones deshacibles). |
| `MCPExtension.load_all(registry, server)` (static) | Lo llama el addon; normalmente no lo invocas tú. |
| `MCPExtension.set_disabled(path, disabled)` (static) | Habilita/deshabilita una suite escribiendo `res://.godot-mcp/extensions.cfg`. |
| `MCPExtension.DISABLED_CONFIG` (const) | Ruta del archivo de estado. |

### `MCPToolRegistry.add(method, handler, options) -> bool`

- `method` — el id punteado de la herramienta, p. ej. `"gameplay.spawn_wave"`. Los clientes MCP la ven como `gameplay_spawn_wave`. Evita los prefijos builtin (`scene.`, `node.`, `script.`, `editor.`, `project.`, `panel.`, `mcp.`) salvo que estés reemplazando uno.
- `handler` — `func(params: Dictionary) -> Dictionary`. Los parámetros llegan como tipos JSON planos (flotantes para números; arrays de `[x, y]` para vectores). Devuelve un Dictionary; `"success"` se fuerza a `true` si falta. En fallo devuelve `{"success": false, "error": "...", "code": "..."}`.
- `options` — `MCPToolOptions` (abajo). Devuelve `false` (y avisa) en nombres duplicados — gana el primero.

### `MCPToolOptions` (todos encadenables, devuelven `self`)

| Método | Efecto |
| --- | --- |
| `with_description(text)` | Se muestra al modelo en `tools/list` y `search_tools`. |
| `with_schema(json_schema)` | JSON Schema de los parámetros. |
| `with_group(name, desc, keywords)` | Mete la herramienta en un grupo a demanda (oculto hasta `discover_tools`). Las keywords alimentan `search_tools`. Omítelo para una herramienta siempre visible. |
| `mark_read_only()` | Anotación MCP `readOnlyHint` (también evita que la llamada genere entrada en el journal de undo). |
| `mark_destructive()` | Anotación `destructiveHint`. |
| `mark_idempotent()` | Anotación `idempotentHint`. |

### Convenciones de handlers

- Los handlers corren en el **hilo principal del editor** — puedes usar `EditorInterface`, el árbol de escenas y recursos con seguridad. Mantenlos rápidos; un handler lento bloquea el frame del editor.
- Los valores de retorno deben ser JSON-serializables: diccionarios, arrays, strings, números, booleanos. Convierte tú los tipos de Godot (p. ej. `{"x": v.x, "y": v.y}` para un Vector2).
- Si tu extensión depende de otro addon, compruébalo en `register()` (o al llamar, como hacen las suites builtin) y devuelve un sobre limpio `UNSUPPORTED` en vez de fallar al parsear — mira cualquier suite de las extensiones [godot-mcp-extensions](https://github.com/reaver961025/godot-mcp-extensions) como patrón.
- Si tu handler es asíncrono (p. ej. espera al usuario en el panel), decláralo `async`-style: el dispatcher del editor hace `await` del resultado automáticamente (ver `panel.elicit`).

## Undo/redo y journal

Cada llamada que no sea read-only pasa por el journal de archivos (`MCPHistory`): se toman snapshots de los archivos candidatos antes y después, y solo se registran los que cambiaron. Puedes apoyarte en el mismo mecanismo:

- `server.get_undo_redo()` devuelve el `EditorUndoRedoManager` — envuelve mutaciones de árbol de nodos con `MCPSceneUtil.undoable(server, nombre, contexto, do_cb, undo_cb)` para que Ctrl+Z funcione.
- Las escrituras a disco que hagas desde tu suite entran al journal automáticamente si la llamada declara las rutas en sus parámetros (por ejemplo `"path": "res://..."`).

## Las suites builtin como plantillas

| Archivo | Muestra |
| --- | --- |
| `extensions/builtin/tileset_suite.gd`, `tilemap_suite.gd`, `autotile_suite.gd` | Recursos TileSet, dibujo en TileMapLayer y pintura con terrenos de Godot como tres grupos a demanda. |
| `extensions/builtin/resource_suite.gd` | Creación/edición genérica de recursos con tipos complejos. |
| `extensions/builtin/shader_suite.gd` / `visual_shader_suite.gd` | Edición de shaders y grafos visuales. |
| Extensión [mcp_ext_better_terrain](https://github.com/reaver961025/godot-mcp-extensions/tree/main/addons/mcp_ext_better_terrain): `better_terrain_suite.gd` | Suite sobre el autoload de otro addon: terrenos, categorías, peering, simetría y pintura. |
| Extensión [mcp_ext_dialogic](https://github.com/reaver961025/godot-mcp-extensions/tree/main/addons/mcp_ext_dialogic): `dialogic_suite.gd` | Herramientas de archivos de texto (.dtl), recursos (.dch) y variables de project settings. |
| Extensión [mcp_ext_quest_weaver](https://github.com/reaver961025/godot-mcp-extensions/tree/main/addons/mcp_ext_quest_weaver): `quest_weaver_suite.gd` | Recursos binarios (.quest) vía `load`/`ResourceSaver`; edición de grafos y conexiones. |

## Probar tu extensión

```gdscript
# Desde el editor: pégalo en el panel Output o usa script.run_snippet
var reg := MCPToolRegistry.new()
var loaded := MCPExtension.load_all(reg, null)
print(loaded)
for t in reg.tool_meta_list():
        print(t)
```

O headless:

```bash
godot --headless --path /tu/juego --script - <<'EOF'
extends SceneTree
func _init():
        var reg := MCPToolRegistry.new()
        print(MCPExtension.load_all(reg, null))
        quit()
EOF
```
