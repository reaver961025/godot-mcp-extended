@tool
class_name MCPBetterTerrainSuite
extends MCPExtension
## MCP tools for Portponky's Better Terrain addon. All tools are exposed in
## the "better_terrain" on-demand group and check that the addon's
## BetterTerrain autoload exists before doing anything.


const GROUP := "better_terrain"


func register(registry: MCPToolRegistry, _server: Node) -> void:
	var g := func(desc: String) -> MCPToolOptions:
		return MCPToolOptions.new().with_description(desc).with_group(GROUP,
			"Better Terrain autotiling tools (Portponky/better-terrain)",
			["terrain", "tilemap", "autotile", "tiles"])

	registry.add("terrain.list", _list, g.call("List terrains defined in a TileSet resource (index, name, color, type).").mark_read_only()
		.with_schema({"type": "object", "properties": {"tileset_path": {"type": "string"}}, "required": ["tileset_path"]}))
	registry.add("terrain.add", _add, g.call("Add a terrain to a TileSet (type: match_tiles=0, match_vertices=1, category=2, decoration=3).")
		.with_schema({"type": "object", "properties": {
			"tileset_path": {"type": "string"},
			"name": {"type": "string"},
			"color": {"type": "string", "description": "Hex color like #6ab04c"},
			"type": {"type": "integer", "default": 0},
			"categories": {"type": "array"}},
			"required": ["tileset_path", "name", "color"]}))
	registry.add("terrain.get", _get_one, g.call("Get one terrain definition by index.").mark_read_only()
		.with_schema({"type": "object", "properties": {"tileset_path": {"type": "string"}, "index": {"type": "integer"}}, "required": ["tileset_path", "index"]}))
	registry.add("terrain.set", _set_one, g.call("Update a terrain's name/color/type by index.")
		.with_schema({"type": "object", "properties": {
			"tileset_path": {"type": "string"}, "index": {"type": "integer"},
			"name": {"type": "string"}, "color": {"type": "string"}, "type": {"type": "integer"}},
			"required": ["tileset_path", "index"]}))
	registry.add("terrain.remove", _remove, g.call("Remove a terrain by index.").mark_destructive()
		.with_schema({"type": "object", "properties": {"tileset_path": {"type": "string"}, "index": {"type": "integer"}}, "required": ["tileset_path", "index"]}))
	registry.add("terrain.set_tile_type", _set_tile_type, g.call("Assign a tile (source_id + coords + alt) to a terrain type index.")
		.with_schema({"type": "object", "properties": {
			"tileset_path": {"type": "string"},
			"source_id": {"type": "integer"}, "x": {"type": "integer"}, "y": {"type": "integer"},
			"alt_id": {"type": "integer", "default": 0},
			"terrain_index": {"type": "integer"}},
			"required": ["tileset_path", "source_id", "x", "y", "terrain_index"]}))
	registry.add("terrain.get_cell", _get_cell, g.call("Read the terrain type painted at a cell of a TileMapLayer node in the open scene.").mark_read_only()
		.with_schema({"type": "object", "properties": {"node_path": {"type": "string"}, "x": {"type": "integer"}, "y": {"type": "integer"}}, "required": ["node_path", "x", "y"]}))
	registry.add("terrain.paint_cells", _paint, g.call("Paint terrain type on cells of a TileMapLayer and run the autotile solver. type -1 erases. Set update=false to batch then call terrain.update.")
		.with_schema({"type": "object", "properties": {
			"node_path": {"type": "string"},
			"cells": {"type": "array", "description": "[[x,y], ...]"},
			"type": {"type": "integer"},
			"update": {"type": "boolean", "default": true}},
			"required": ["node_path", "cells", "type"]}))
	registry.add("terrain.update", _update, g.call("Run the Better Terrain solver on given cells (or the whole used area when omitted).")
		.with_schema({"type": "object", "properties": {
			"node_path": {"type": "string"},
			"cells": {"type": "array", "description": "[[x,y], ...] optional"}}}))
	registry.add("terrain.fill", _fill, g.call("Flood-fill terrain from a cell (the bucket tool the addon's dock has).")
		.with_schema({"type": "object", "properties": {
			"node_path": {"type": "string"}, "x": {"type": "integer"}, "y": {"type": "integer"},
			"type": {"type": "integer"}, "max_cells": {"type": "integer", "default": 20000}},
			"required": ["node_path", "x", "y", "type"]}))
	registry.add("terrain.save_tileset", _save, g.call("Save a TileSet resource to disk after terrain edits.")
		.with_schema({"type": "object", "properties": {"tileset_path": {"type": "string"}}, "required": ["tileset_path"]}))


# ---- helpers ------------------------------------------------------------

func _bt() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return null
	return tree.root.get_node_or_null(NodePath("BetterTerrain"))


func _load_tileset(path: String) -> TileSet:
	if not ResourceLoader.exists(path):
		return null
	return ResourceLoader.load(path) as TileSet


func _find_layer(node_path: String) -> TileMapLayer:
	var root := EditorInterface.get_edited_scene_root()
	if root == null:
		return null
	return root.get_node_or_null(NodePath(node_path)) as TileMapLayer


func _vec_cells(raw: Array) -> Array:
	var cells := []
	for c in raw:
		if typeof(c) == TYPE_ARRAY and c.size() >= 2:
			cells.append(Vector2i(int(c[0]), int(c[1])))
	return cells


# ---- handlers -----------------------------------------------------------

func _list(params: Dictionary) -> Dictionary:
	var bt := _bt()
	if bt == null:
		return {"success": false, "error": "Better Terrain addon not installed", "code": "UNSUPPORTED"}
	var ts := _load_tileset(String(params["tileset_path"]))
	if ts == null:
		return {"success": false, "error": "tileset not found", "code": "NOT_FOUND"}
	var terrains := []
	for i in bt.terrain_count(ts):
		var t: Dictionary = bt.get_terrain(ts, i)
		t["index"] = i
		terrains.append(t)
	return {"success": true, "terrains": terrains}


func _add(params: Dictionary) -> Dictionary:
	var bt := _bt()
	if bt == null:
		return {"success": false, "error": "Better Terrain addon not installed", "code": "UNSUPPORTED"}
	var ts := _load_tileset(String(params["tileset_path"]))
	if ts == null:
		return {"success": false, "error": "tileset not found", "code": "NOT_FOUND"}
	var color := Color(String(params["color"]))
	var ok: bool = bt.add_terrain(ts, String(params["name"]), color, int(params.get("type", 0)), params.get("categories", []))
	return {"success": ok, "index": bt.terrain_count(ts) - 1 if ok else -1}


func _get_one(params: Dictionary) -> Dictionary:
	var bt := _bt()
	if bt == null:
		return {"success": false, "error": "Better Terrain addon not installed", "code": "UNSUPPORTED"}
	var ts := _load_tileset(String(params["tileset_path"]))
	if ts == null:
		return {"success": false, "error": "tileset not found", "code": "NOT_FOUND"}
	var i := int(params["index"])
	if i < 0 or i >= bt.terrain_count(ts):
		return {"success": false, "error": "terrain index out of range", "code": "NOT_FOUND"}
	var t: Dictionary = bt.get_terrain(ts, i)
	t["index"] = i
	return {"success": true, "terrain": t}


func _set_one(params: Dictionary) -> Dictionary:
	var bt := _bt()
	if bt == null:
		return {"success": false, "error": "Better Terrain addon not installed", "code": "UNSUPPORTED"}
	var ts := _load_tileset(String(params["tileset_path"]))
	if ts == null:
		return {"success": false, "error": "tileset not found", "code": "NOT_FOUND"}
	var i := int(params["index"])
	var current: Dictionary = bt.get_terrain(ts, i)
	if not current.get("valid", false):
		return {"success": false, "error": "terrain index out of range", "code": "NOT_FOUND"}
	var tname := String(params.get("name", current["name"]))
	var color: Color = Color(String(params["color"])) if params.has("color") else current["color"]
	var type := int(params.get("type", current["type"]))
	var ok: bool = bt.set_terrain(ts, i, tname, color, type, params.get("categories", current.get("categories", [])))
	return {"success": ok}


func _remove(params: Dictionary) -> Dictionary:
	var bt := _bt()
	if bt == null:
		return {"success": false, "error": "Better Terrain addon not installed", "code": "UNSUPPORTED"}
	var ts := _load_tileset(String(params["tileset_path"]))
	if ts == null:
		return {"success": false, "error": "tileset not found", "code": "NOT_FOUND"}
	var ok: bool = bt.remove_terrain(ts, int(params["index"]))
	return {"success": ok}


func _set_tile_type(params: Dictionary) -> Dictionary:
	var bt := _bt()
	if bt == null:
		return {"success": false, "error": "Better Terrain addon not installed", "code": "UNSUPPORTED"}
	var ts := _load_tileset(String(params["tileset_path"]))
	if ts == null:
		return {"success": false, "error": "tileset not found", "code": "NOT_FOUND"}
	var source_id := int(params["source_id"])
	var source := ts.get_source(source_id)
	if source == null:
		return {"success": false, "error": "source_id not in tileset", "code": "NOT_FOUND"}
	var coord := Vector2i(int(params["x"]), int(params["y"]))
	if not source.has_tile(coord):
		return {"success": false, "error": "no tile at coords in source", "code": "NOT_FOUND"}
	var alt := int(params.get("alt_id", 0))
	var td: TileData = source.get_tile_data(coord, alt)
	var ok: bool = bt.set_tile_terrain_type(ts, td, int(params["terrain_index"]))
	return {"success": ok}


func _get_cell(params: Dictionary) -> Dictionary:
	var bt := _bt()
	if bt == null:
		return {"success": false, "error": "Better Terrain addon not installed", "code": "UNSUPPORTED"}
	var layer := _find_layer(String(params["node_path"]))
	if layer == null:
		return {"success": false, "error": "TileMapLayer not found in open scene", "code": "NODE_NOT_FOUND"}
	var value: int = bt.get_cell(layer, Vector2i(int(params["x"]), int(params["y"])))
	return {"success": true, "type": value}


func _paint(params: Dictionary) -> Dictionary:
	var bt := _bt()
	if bt == null:
		return {"success": false, "error": "Better Terrain addon not installed", "code": "UNSUPPORTED"}
	var layer := _find_layer(String(params["node_path"]))
	if layer == null:
		return {"success": false, "error": "TileMapLayer not found in open scene", "code": "NODE_NOT_FOUND"}
	var cells := _vec_cells(params["cells"])
	if cells.is_empty():
		return {"success": false, "error": "no cells given", "code": "INVALID_PARAMS"}
	var ok: bool = bt.set_cells(layer, cells, int(params["type"]))
	if ok and params.get("update", true):
		bt.update_terrain_cells(layer, cells, true)
	EditorInterface.mark_scene_as_unsaved()
	# report honestly: set_cells false (layer without BT data setup, invalid
	# terrain index) must not claim painted cells
	return {"success": ok, "painted": cells.size() if ok else 0}


func _update(params: Dictionary) -> Dictionary:
	var bt := _bt()
	if bt == null:
		return {"success": false, "error": "Better Terrain addon not installed", "code": "UNSUPPORTED"}
	var layer := _find_layer(String(params["node_path"]))
	if layer == null:
		return {"success": false, "error": "TileMapLayer not found in open scene", "code": "NODE_NOT_FOUND"}
	var cells := _vec_cells(params.get("cells", []))
	if cells.is_empty():
		bt.update_terrain_area(layer, layer.get_used_rect(), true)
		return {"success": true, "cells": layer.get_used_cells().size()}
	bt.update_terrain_cells(layer, cells, true)
	return {"success": true, "cells": cells.size()}


func _fill(params: Dictionary) -> Dictionary:
	var bt := _bt()
	if bt == null:
		return {"success": false, "error": "Better Terrain addon not installed", "code": "UNSUPPORTED"}
	var layer := _find_layer(String(params["node_path"]))
	if layer == null:
		return {"success": false, "error": "TileMapLayer not found in open scene", "code": "NODE_NOT_FOUND"}
	var start := Vector2i(int(params["x"]), int(params["y"]))
	var target: int = bt.get_cell(layer, start)
	var new_type := int(params["type"])
	if target == new_type:
		return {"success": true, "filled": 0, "note": "cell already has that type"}
	var max_cells := int(params.get("max_cells", 20000))
	# BFS flood fill over cells sharing the same terrain type.
	var stack: Array = [start]
	var filled: Array = []
	var seen := {start: true}
	while not stack.is_empty() and filled.size() < max_cells:
		var cell: Vector2i = stack.pop_back()
		if bt.get_cell(layer, cell) != target:
			continue
		filled.append(cell)
		for peer in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
			var next: Vector2i = cell + peer
			if not seen.has(next) and bt.get_cell(layer, next) == target:
				seen[next] = true
				stack.append(next)
	var ok: bool = bt.set_cells(layer, filled, new_type)
	if ok:
		bt.update_terrain_cells(layer, filled, true)
	EditorInterface.mark_scene_as_unsaved()
	return {"success": ok, "filled": filled.size()}


func _save(params: Dictionary) -> Dictionary:
	var ts := _load_tileset(String(params["tileset_path"]))
	if ts == null:
		return {"success": false, "error": "tileset not found", "code": "NOT_FOUND"}
	var err := ResourceSaver.save(ts, String(params["tileset_path"]))
	if err != OK:
		return {"success": false, "error": "save failed (code %d)" % err, "code": "SAVE_FAILED"}
	return {"success": true, "path": String(params["tileset_path"])}
