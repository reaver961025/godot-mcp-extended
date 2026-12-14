@tool
class_name MCPTilemapSuite
extends MCPExtension
## TileMapLayer nodes: the layers of the open scene and their cells. This is
## the "normal drawing" group: every tool places, reads, replaces or erases
## one given tile per cell. TileSet resources are edited in the "tileset"
## group and terrain (autotile) painting lives in the "autotile" group.
## All tools live in the "tilemap" on-demand group.

const GROUP := "tilemap"
const GROUP_DESC := "TileMapLayer nodes: layers of the open scene and their cells (normal tile drawing: paint, read, replace, erase)"
const GROUP_KW := ["tilemap", "tilemaplayer", "layer", "cells", "paint", "draw", "erase", "fill", "pattern"]
const CELL_LIMIT := 5000
const AREA_LIMIT := 1000000

const NODE := {"type": "string", "description": "TileMapLayer path relative to the root of the open scene (\".\" when the root is the layer)"}
const TILE := {"type": "object", "properties": {
	"source_id": {"type": "integer", "description": "atlas source id in the layer's TileSet"},
	"atlas_x": {"type": "integer", "description": "tile column in the atlas source"},
	"atlas_y": {"type": "integer", "description": "tile row in the atlas source"},
	"alternative": {"type": "integer", "default": 0, "description": "alternative tile id (flipped tiles need an alternative: tileset.tile_add_alternative)"}}}
const CELL = {"type": "object", "properties": {
	"x": {"type": "integer"}, "y": {"type": "integer"},
	"source_id": {"type": "integer"}, "atlas_x": {"type": "integer"}, "atlas_y": {"type": "integer"},
	"alternative": {"type": "integer", "default": 0}},
	"required": ["x", "y", "source_id", "atlas_x", "atlas_y"]}
const RECT = {"type": "object", "properties": {"x": {"type": "integer"}, "y": {"type": "integer"},
	"w": {"type": "integer", "description": "width in cells"}, "h": {"type": "integer", "description": "height in cells"}},
	"required": ["x", "y", "w", "h"]}


func register(registry: MCPToolRegistry, _server: Node) -> void:
	var g := func(desc: String) -> MCPToolOptions:
		return MCPToolOptions.new().with_description(desc).with_group(GROUP, GROUP_DESC, GROUP_KW)
	var live := func(desc: String) -> MCPToolOptions:
		return g.call(desc + " Works on the scene open in the editor and marks it unsaved.")

	# -- scenes on disk (no open scene needed) --
	registry.add("tilemap.list", _list, g.call("List every TileMapLayer node of the project's saved scenes (or of one scene) with its TileSet and cell count.").mark_read_only()
		.with_schema({"type": "object", "properties": {"scene": {"type": "string", "description": "limit to this scene (res://...tscn)"}}}))
	registry.add("tilemap.read", _read, g.call("Read the cells of a TileMapLayer straight from a saved scene file: x, y, source_id, atlas_x, atlas_y, alternative per cell.").mark_read_only()
		.with_schema({"type": "object", "properties": {"scene": {"type": "string"}, "node": {"type": "string"},
			"rect": RECT, "limit": {"type": "integer", "default": CELL_LIMIT}}, "required": ["scene", "node"]}))
	registry.add("tilemap.stats", _stats, g.call("Per scene: how many cells its TileMapLayer nodes use.").mark_read_only()
		.with_schema({"type": "object", "properties": {"scene": {"type": "string"}}}))

	# -- layers of the open scene --
	registry.add("tilemap.layers_list", _layers_list, live.call("List the TileMapLayer nodes of the open scene.")
		.mark_read_only().with_schema({"type": "object", "properties": {}}))
	registry.add("tilemap.layer_read", _layer_read, live.call("Read one TileMapLayer: its TileSet, visibility and rendering flags, cell count, used rect and cells per source.")
		.mark_read_only().with_schema({"type": "object", "properties": {"node": NODE}, "required": ["node"]}))
	registry.add("tilemap.layer_create", _layer_create, live.call("Add a TileMapLayer to the open scene.")
		.with_schema({"type": "object", "properties": {"name": {"type": "string"}, "parent": {"type": "string", "default": "."},
			"tile_set": {"type": "string", "description": "TileSet resource path (res://...tres)"},
			"properties": {"type": "object", "description": "TileMapLayer properties set after creation, e.g. position, z_index, modulate"}},
			"required": ["name"]}))
	registry.add("tilemap.layer_update", _layer_update, live.call("Change a TileMapLayer: assign its TileSet and/or set properties (position, modulate, z_index, enabled, y_sort_enabled, rendering_quadrant_size...).")
		.with_schema({"type": "object", "properties": {"node": NODE,
			"tile_set": {"type": "string", "description": "TileSet resource path; \"\" to remove the current one"},
			"properties": {"type": "object"}}, "required": ["node"]}))
	registry.add("tilemap.layer_duplicate", _layer_duplicate, live.call("Duplicate a TileMapLayer with its cells and child nodes.")
		.with_schema({"type": "object", "properties": {"node": NODE, "new_name": {"type": "string"},
			"parent": {"type": "string", "description": "where to add the copy (default: next to the original)"},
			"position": {"type": "array", "items": {"type": "number"}, "description": "[x, y] of the copy"}}, "required": ["node"]}))
	registry.add("tilemap.layer_delete", _layer_delete, live.call("Delete a TileMapLayer from the open scene (its cells are lost).")
		.mark_destructive().with_schema({"type": "object", "properties": {"node": NODE}, "required": ["node"]}))

	# -- cells --
	registry.add("tilemap.cell_get", _cell_get, live.call("Read one cell: which tile it holds (source, atlas coords, alternative) or empty: true.")
		.mark_read_only().with_schema({"type": "object", "properties": {"node": NODE, "x": {"type": "integer"}, "y": {"type": "integer"},
			"coords": {"type": "array", "items": {"type": "integer"}}}, "required": ["node"]}))
	registry.add("tilemap.cells_read", _cells_read, live.call("List the used cells of a TileMapLayer (optionally inside a rect or from one source); x, y, source_id, atlas_x, atlas_y, alternative per cell.")
		.mark_read_only().with_schema({"type": "object", "properties": {"node": NODE, "rect": RECT,
			"source_id": {"type": "integer"}, "limit": {"type": "integer", "default": CELL_LIMIT}}, "required": ["node"]}))
	registry.add("tilemap.cell_set", _cell_set, live.call("Paint one cell with one tile.")
		.with_schema({"type": "object", "properties": {"node": NODE, "x": {"type": "integer"}, "y": {"type": "integer"},
			"coords": {"type": "array", "items": {"type": "integer"}},
			"source_id": TILE["properties"]["source_id"], "atlas_x": TILE["properties"]["atlas_x"], "atlas_y": TILE["properties"]["atlas_y"],
			"alternative": TILE["properties"]["alternative"]}, "required": ["node", "source_id", "atlas_x", "atlas_y"]}))
	registry.add("tilemap.cells_set", _cells_set, live.call("Paint many cells at once: cells = [{x, y, source_id, atlas_x, atlas_y, alternative}]. Nothing is painted when one entry is invalid.")
		.with_schema({"type": "object", "properties": {"node": NODE, "cells": {"type": "array", "items": CELL}}, "required": ["node", "cells"]}))
	registry.add("tilemap.paint_rect", _paint_rect, live.call("Fill a rectangle of cells with one tile: rect = {x, y, w, h} or x, y, w, h.")
		.with_schema({"type": "object", "properties": {"node": NODE, "rect": RECT, "x": {"type": "integer"}, "y": {"type": "integer"},
			"w": {"type": "integer"}, "h": {"type": "integer"},
			"source_id": TILE["properties"]["source_id"], "atlas_x": TILE["properties"]["atlas_x"], "atlas_y": TILE["properties"]["atlas_y"],
			"alternative": TILE["properties"]["alternative"]}, "required": ["node", "source_id", "atlas_x", "atlas_y"]}))
	registry.add("tilemap.paint_line", _paint_line, live.call("Draw a straight line of cells between two cells with one tile: from = [x, y], to = [x, y].")
		.with_schema({"type": "object", "properties": {"node": NODE,
			"from": {"type": "array", "items": {"type": "integer"}}, "to": {"type": "array", "items": {"type": "integer"}},
			"source_id": TILE["properties"]["source_id"], "atlas_x": TILE["properties"]["atlas_x"], "atlas_y": TILE["properties"]["atlas_y"],
			"alternative": TILE["properties"]["alternative"]}, "required": ["node", "from", "to", "source_id", "atlas_x", "atlas_y"]}))
	registry.add("tilemap.paint_pattern", _paint_pattern, live.call("Place a group of tiles at once: pattern = [{x, y, source_id, atlas_x, atlas_y, alternative}] with x, y relative to each other, placed with its top-left cell at x, y.")
		.with_schema({"type": "object", "properties": {"node": NODE, "x": {"type": "integer"}, "y": {"type": "integer"},
			"pattern": {"type": "array", "items": CELL}}, "required": ["node", "x", "y", "pattern"]}))
	registry.add("tilemap.pattern_place", _pattern_place, live.call("Stamp a pattern saved in the layer's TileSet (see tileset.pattern_add): pattern index (or -1 = last) placed with its top-left cell at x, y.")
		.with_schema({"type": "object", "properties": {"node": NODE, "x": {"type": "integer"}, "y": {"type": "integer"},
			"pattern": {"type": "integer", "description": "pattern index in the layer's TileSet (tileset.patterns_list); -1 = the last one"}}, "required": ["node", "x", "y"]}))
	registry.add("tilemap.erase_cells", _erase_cells, live.call("Empty a list of cells: cells = [[x, y], ...].")
		.with_schema({"type": "object", "properties": {"node": NODE, "cells": {"type": "array"}}, "required": ["node", "cells"]}))
	registry.add("tilemap.erase_rect", _erase_rect, live.call("Empty every cell of a rectangle: rect = {x, y, w, h}.")
		.with_schema({"type": "object", "properties": {"node": NODE, "rect": RECT}, "required": ["node", "rect"]}))
	registry.add("tilemap.replace_tile", _replace_tile, live.call("Replace every cell holding one tile with another (used to swap a tile for its variant); omit from.alternative or from.atlas_x/atlas_y to match any.")
		.with_schema({"type": "object", "properties": {"node": NODE,
			"from": {"type": "object", "properties": TILE["properties"], "required": ["source_id"]},
			"to": {"type": "object", "properties": TILE["properties"], "required": ["source_id", "atlas_x", "atlas_y"]}},
			"required": ["node", "from", "to"]}))
	registry.add("tilemap.clear", _clear, live.call("Empty every cell of a TileMapLayer.")
		.mark_destructive().with_schema({"type": "object", "properties": {"node": NODE}, "required": ["node"]}))


# ---- helpers -------------------------------------------------------------

func _fail(code: String, msg: String) -> Dictionary:
	return MCPSceneUtil.fail(code, msg)


func _bad(r: Dictionary) -> Dictionary:
	return _fail("INVALID_PARAMS", String(r["error"]))


## The TileMapLayer named by params["node"] of the open scene.
func _layer(params: Dictionary) -> Dictionary:
	return MCPSceneUtil.find_typed(String(params.get("node", "")), "TileMapLayer", "TileMapLayer")


## The layer with a usable TileSet.
func _layer_with_tileset(params: Dictionary) -> Dictionary:
	var l := _layer(params)
	if not l["ok"]:
		return l
	var layer: TileMapLayer = l["node"]
	if layer.tile_set == null:
		return _fail("INVALID_PARAMS", "the layer has no TileSet: assign one with tilemap.layer_update (tile_set) first")
	l["tileset"] = layer.tile_set
	return l


## [x, y] / {x, y} from x_key and y_key (or a single "coords" array).
func _coords(spec: Dictionary, x_key := "x", y_key := "y") -> Dictionary:
	if spec.has("coords"):
		return MCPDataUtil.parse_vec2i(spec["coords"], "coords")
	if MCPDataUtil._is_num(spec.get(x_key)) and MCPDataUtil._is_num(spec.get(y_key)):
		return MCPDataUtil.parse_vec2i([spec[x_key], spec[y_key]], "%s/%s" % [x_key, y_key])
	return MCPDataUtil.parse_error("pass the cell as %s and %s (or coords: [x, y])" % [x_key, y_key])


## Validate the tile a cell should hold: {"ok", "source_id", "atlas": Vector2i, "alt"}.
## atlas_x/atlas_y may be omitted when the source holds exactly one tile.
func _tile_ref(ts: TileSet, spec: Dictionary) -> Dictionary:
	if not MCPDataUtil._is_num(spec.get("source_id")):
		return MCPDataUtil.parse_error("source_id must be the id of an atlas source of the layer's TileSet")
	var sid := int(spec["source_id"])
	if not ts.has_source(sid) or not (ts.get_source(sid) is TileSetAtlasSource):
		return _fail("NOT_FOUND", "the TileSet has no atlas source with id %d (tileset.read lists them)" % sid)
	var atlas := ts.get_source(sid) as TileSetAtlasSource
	var atlas_coords: Vector2i
	if spec.has("atlas_x") or spec.has("atlas_y") or spec.has("coords"):
		var c := _coords(spec, "atlas_x", "atlas_y")
		if not c["ok"]:
			return _bad(c)
		atlas_coords = c["value"]
	elif atlas.get_tiles_count() == 1:
		atlas_coords = atlas.get_tile_id(0)
	else:
		return MCPDataUtil.parse_error("atlas_x and atlas_y are needed (source %d holds %d tiles)" % [sid, atlas.get_tiles_count()])
	var alt := int(spec.get("alternative", 0))
	if not atlas.has_tile(atlas_coords):
		return _fail("NOT_FOUND", "source %d has no tile at (%d, %d)" % [sid, atlas_coords.x, atlas_coords.y])
	if not atlas.has_alternative_tile(atlas_coords, alt):
		return _fail("NOT_FOUND", "tile (%d, %d) of source %d has no alternative with id %d" % [atlas_coords.x, atlas_coords.y, sid, alt])
	return {"ok": true, "source_id": sid, "atlas": atlas_coords, "alt": alt}


func _cell_out(layer: TileMapLayer, coords: Vector2i) -> Dictionary:
	var atlas := layer.get_cell_atlas_coords(coords)
	return {"x": coords.x, "y": coords.y, "source_id": layer.get_cell_source_id(coords),
		"atlas_x": atlas.x, "atlas_y": atlas.y,
		"alternative": layer.get_cell_alternative_tile(coords)}


## Used cells, optionally inside a rect and from one source, cut to a limit.
func _cells_out(layer: TileMapLayer, params: Dictionary) -> Dictionary:
	var rect: Rect2i
	var clip := false
	if params.has("rect") or params.has("x"):
		var r := _rect(params)
		if not r["ok"]:
			return r
		rect = r["value"]
		clip = true
	var limit := int(params.get("limit", CELL_LIMIT))
	if limit <= 0:
		return MCPDataUtil.parse_error("limit must be positive")
	var sid := int(params.get("source_id", -1))
	var used := layer.get_used_cells()
	var cells: Array = []
	for coords in used:
		if clip and not rect.has_point(coords):
			continue
		if sid >= 0 and layer.get_cell_source_id(coords) != sid:
			continue
		cells.append(_cell_out(layer, coords))
		if cells.size() >= limit:
			return {"ok": true, "cells": cells, "truncated": used.size() > cells.size()}
	cells.sort_custom(func(a, b) -> bool:
		return a["y"] < b["y"] or (a["y"] == b["y"] and a["x"] < b["x"]))
	return {"ok": true, "cells": cells, "truncated": false}


## rect = {x, y, w, h} / [x, y, w, h], or the top-level x, y, w, h.
func _rect(params: Dictionary) -> Dictionary:
	var rect: Rect2i
	if params.has("rect"):
		var r := MCPDataUtil.parse_recti(params["rect"])
		if not r["ok"]:
			return r
		rect = r["value"]
	else:
		for key in ["x", "y", "w", "h"]:
			if not MCPDataUtil._is_num(params.get(key)):
				return MCPDataUtil.parse_error("pass rect: {x, y, w, h} (or x, y, w and h)")
		rect = Rect2i(int(params["x"]), int(params["y"]), int(params["w"]), int(params["h"]))
	if rect.size.x <= 0 or rect.size.y <= 0:
		return MCPDataUtil.parse_error("the rect width and height must be positive")
	if rect.size.x * rect.size.y > AREA_LIMIT:
		return MCPDataUtil.parse_error("the rect is too large (%d cells; the limit is %d)" % [rect.size.x * rect.size.y, AREA_LIMIT])
	return MCPDataUtil.parsed(rect)


func _paint(layer: TileMapLayer, coords: Vector2i, ref: Dictionary) -> void:
	layer.set_cell(coords, ref["source_id"], ref["atlas"], ref["alt"])


func _painted(layer: TileMapLayer, count: int) -> Dictionary:
	MCPSceneUtil.mark_unsaved()
	return MCPDataUtil.ok({"painted": count, "cells": layer.get_used_cells().size()})


func _layer_summary(layer: TileMapLayer) -> Dictionary:
	var used: Rect2i = layer.get_used_rect()
	return {"path": MCPSceneUtil.relative(layer), "name": String(layer.name),
		"enabled": layer.enabled, "visible": layer.visible,
		"tileset": layer.tile_set.resource_path if layer.tile_set != null else "",
		"cells": layer.get_used_cells().size(),
		"used_rect": [used.position.x, used.position.y, used.size.x, used.size.y],
		"position": [layer.position.x, layer.position.y], "z_index": layer.z_index,
		"modulate": MCPDataUtil.encode(layer.modulate),
		"y_sort_enabled": layer.y_sort_enabled}


# ---- scenes on disk ------------------------------------------------------

func _walk_scenes(params: Dictionary, cb: Callable) -> Dictionary:
	var scene := String(params.get("scene", ""))
	var scenes: Array = []
	if scene != "":
		if not FileAccess.file_exists(scene):
			return _fail("NOT_FOUND", "scene not found: %s" % scene)
		scenes = [scene]
	else:
		MCPDataUtil.walk_files("res://", [".tscn"], scenes, 100)
	var out: Array = []
	for s in scenes:
		var packed := load(s) as PackedScene
		if packed == null:
			continue
		var root := packed.instantiate()
		if root != null:
			cb.call(root, out, s)
			root.free()
	return MCPDataUtil.ok({"results": out, "count": out.size()})


func _collect_layers(root: Node, out: Array, scene: String) -> void:
	var stack: Array = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is TileMapLayer:
			var layer := n as TileMapLayer
			var entry := {"scene": scene, "path": String(root.get_path_to(n)) if n != root else ".", "name": String(n.name),
				"enabled": layer.enabled, "visible": layer.visible, "modulate": MCPDataUtil.encode(layer.modulate)}
			if layer.tile_set != null:
				entry["tileset"] = layer.tile_set.resource_path
			entry["cells"] = layer.get_used_cells().size()
			out.append(entry)
		for c in n.get_children():
			stack.push_back(c)


func _list(params: Dictionary) -> Dictionary:
	var r := _walk_scenes(params, _collect_layers)
	(r as Dictionary)["layers"] = (r as Dictionary).get("results", [])
	return r


func _stats(params: Dictionary) -> Dictionary:
	return _walk_scenes(params, func(root: Node, out: Array, scene: String) -> void:
		var stack: Array = [root]
		var total := 0
		var layers := 0
		while not stack.is_empty():
			var n: Node = stack.pop_back()
			if n is TileMapLayer:
				total += (n as TileMapLayer).get_used_cells().size()
				layers += 1
			for c in n.get_children():
				stack.push_back(c)
		out.append({"scene": scene, "layers": layers, "total_cells": total}))


func _read(params: Dictionary) -> Dictionary:
	var scene_path := String(params.get("scene", ""))
	if not FileAccess.file_exists(scene_path):
		return _fail("NOT_FOUND", "scene not found: %s" % scene_path)
	var packed := load(scene_path) as PackedScene
	if packed == null:
		return _fail("INVALID_RESOURCE", "not a scene: %s" % scene_path)
	var root := packed.instantiate()
	if root == null:
		return _fail("INVALID_RESOURCE", "the scene cannot be instantiated: %s" % scene_path)
	var node_path := String(params.get("node", "."))
	var node := root if node_path == "." else root.get_node_or_null(NodePath(node_path))
	if node == null or not (node is TileMapLayer):
		root.free()
		return _fail("NODE_NOT_FOUND", "no TileMapLayer at \"%s\" in %s" % [node_path, scene_path])
	var cells := _cells_out(node as TileMapLayer, params)
	root.free()
	if not cells["ok"]:
		return _bad(cells)
	cells["scene"] = scene_path
	cells["node"] = node_path
	cells["count"] = (cells["cells"] as Array).size()
	return MCPDataUtil.ok(cells)


# ---- layers of the open scene --------------------------------------------

func _layers_list(_params: Dictionary) -> Dictionary:
	var s := MCPSceneUtil.scene()
	if not s["ok"]:
		return s
	var out: Array = []
	var stack: Array = [s["root"]]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is TileMapLayer:
			out.append(_layer_summary(n as TileMapLayer))
		for c in n.get_children():
			stack.push_back(c)
	out.sort_custom(func(a, b) -> bool: return String(a["path"]) < String(b["path"]))
	return MCPDataUtil.ok({"layers": out, "count": out.size()})


func _layer_read(params: Dictionary) -> Dictionary:
	var l := _layer(params)
	if not l["ok"]:
		return l
	var layer: TileMapLayer = l["node"]
	var out := _layer_summary(layer)
	out["collision_enabled"] = layer.collision_enabled
	out["navigation_enabled"] = layer.navigation_enabled
	out["occlusion_enabled"] = layer.occlusion_enabled
	out["x_draw_order_reversed"] = layer.x_draw_order_reversed
	out["y_sort_origin"] = layer.y_sort_origin
	out["rendering_quadrant_size"] = layer.rendering_quadrant_size
	out["physics_quadrant_size"] = layer.physics_quadrant_size
	var per_source := {}
	var empties := 0
	for coords in layer.get_used_cells():
		var sid := layer.get_cell_source_id(coords)
		if sid < 0:
			empties += 1
			continue
		per_source[sid] = int(per_source.get(sid, 0)) + 1
	out["cells_per_source"] = per_source
	if layer.tile_set != null:
		var ts: TileSet = layer.tile_set
		out["tile_size"] = MCPDataUtil.encode(ts.tile_size)
		var sources: Array = []
		for i in ts.get_source_count():
			var sid := ts.get_source_id(i)
			var src = ts.get_source(sid)
			sources.append({"id": sid, "class": src.get_class() if src != null else "null",
				"tiles": (src as TileSetAtlasSource).get_tiles_count() if src is TileSetAtlasSource else 0})
		out["sources"] = sources
		out["terrain_sets"] = ts.get_terrain_sets_count()
	return MCPDataUtil.ok(out)


func _layer_create(params: Dictionary) -> Dictionary:
	var parent_res := MCPSceneUtil.find(String(params.get("parent", ".")))
	if not parent_res["ok"]:
		return parent_res
	var name := String(params.get("name", "")).strip_edges()
	if name.is_empty():
		return _bad(MCPDataUtil.parse_error("name is required"))
	var ts_res := MCPSceneUtil.load_typed(params.get("tile_set"), "TileSet", "TileSet")
	if not ts_res["ok"]:
		return ts_res
	var parent: Node = parent_res["node"]
	var root: Node = parent_res["root"]
	var layer := TileMapLayer.new()
	MCPSceneUtil.attach(layer, parent, root, name, "TileMapLayer")
	if ts_res["resource"] != null:
		layer.tile_set = ts_res["resource"]
	var data := {"path": MCPSceneUtil.relative(layer), "name": String(layer.name)}
	if typeof(params.get("properties")) == TYPE_DICTIONARY:
		var result := MCPDataUtil.apply_properties(layer, params["properties"])
		data["applied"] = result["applied"]
		if not result["failed"].is_empty():
			data["failed"] = result["failed"]
	MCPSceneUtil.mark_unsaved()
	return MCPDataUtil.ok(data)


func _layer_update(params: Dictionary) -> Dictionary:
	var l := _layer(params)
	if not l["ok"]:
		return l
	var layer: TileMapLayer = l["node"]
	var data := {}
	if params.has("tile_set"):
		var ts_res := MCPSceneUtil.load_typed(params.get("tile_set"), "TileSet", "TileSet")
		if not ts_res["ok"]:
			return ts_res
		layer.tile_set = ts_res["resource"]
		data["tile_set"] = layer.tile_set.resource_path if layer.tile_set != null else ""
	if params.has("properties"):
		var result := MCPDataUtil.apply_properties(layer, params["properties"])
		data["applied"] = result["applied"]
		if not result["failed"].is_empty():
			data["failed"] = result["failed"]
	MCPSceneUtil.mark_unsaved()
	return MCPDataUtil.ok(data)


func _layer_duplicate(params: Dictionary) -> Dictionary:
	var l := _layer(params)
	if not l["ok"]:
		return l
	var layer: TileMapLayer = l["node"]
	var root: Node = l["root"]
	if layer == root:
		return _fail("INVALID_PARAMS", "the scene root cannot be duplicated")
	var parent: Node = layer.get_parent()
	if params.has("parent"):
		var p := MCPSceneUtil.find(String(params["parent"]))
		if not p["ok"]:
			return p
		parent = p["node"]
	var copy := layer.duplicate() as TileMapLayer
	MCPSceneUtil.attach(copy, parent, root, String(params.get("new_name", "%s_copy" % layer.name)), "TileMapLayer")
	if params.has("position"):
		var pos := MCPDataUtil.parse_vec2(params["position"], "position")
		if not pos["ok"]:
			copy.queue_free()
			return _bad(pos)
		copy.position = pos["value"]
	MCPSceneUtil.mark_unsaved()
	return MCPDataUtil.ok({"path": MCPSceneUtil.relative(copy), "name": String(copy.name)})


func _layer_delete(params: Dictionary) -> Dictionary:
	var l := _layer(params)
	if not l["ok"]:
		return l
	var layer: TileMapLayer = l["node"]
	if layer == l["root"]:
		return _fail("INVALID_PARAMS", "the scene root cannot be deleted; delete the scene file instead")
	var path := MCPSceneUtil.relative(layer)
	var cells := layer.get_used_cells().size()
	layer.get_parent().remove_child(layer)
	layer.queue_free()
	MCPSceneUtil.mark_unsaved()
	return MCPDataUtil.ok({"deleted": path, "cells": cells})


# ---- cells ---------------------------------------------------------------

func _cell_get(params: Dictionary) -> Dictionary:
	var l := _layer(params)
	if not l["ok"]:
		return l
	var c := _coords(params)
	if not c["ok"]:
		return _bad(c)
	var layer: TileMapLayer = l["node"]
	var coords: Vector2i = c["value"]
	if layer.get_cell_source_id(coords) == -1:
		return MCPDataUtil.ok({"x": coords.x, "y": coords.y, "empty": true})
	return MCPDataUtil.ok({"x": coords.x, "y": coords.y, "empty": false, "cell": _cell_out(layer, coords)})


func _cells_read(params: Dictionary) -> Dictionary:
	var l := _layer(params)
	if not l["ok"]:
		return l
	var cells := _cells_out(l["node"], params)
	if not cells["ok"]:
		return _bad(cells)
	cells["count"] = (cells["cells"] as Array).size()
	return MCPDataUtil.ok(cells)


func _cell_set(params: Dictionary) -> Dictionary:
	var l := _layer_with_tileset(params)
	if not l["ok"]:
		return l
	var c := _coords(params)
	if not c["ok"]:
		return _bad(c)
	var ref := _tile_ref(l["tileset"], params)
	if not ref["ok"]:
		return ref
	_paint(l["node"], c["value"], ref)
	return _painted(l["node"], 1)


func _cells_set(params: Dictionary) -> Dictionary:
	var l := _layer_with_tileset(params)
	if not l["ok"]:
		return l
	var layer: TileMapLayer = l["node"]
	var ts: TileSet = l["tileset"]
	var raw = params.get("cells")
	if typeof(raw) != TYPE_ARRAY:
		return _bad(MCPDataUtil.parse_error("cells must be an array of {x, y, source_id, atlas_x, atlas_y}"))
	# Validate every entry before painting anything.
	var batch: Array = []
	for entry in raw:
		if typeof(entry) != TYPE_DICTIONARY:
			return _bad(MCPDataUtil.parse_error("every cell must be an object with x, y, source_id, atlas_x and atlas_y"))
		var c := _coords(entry)
		if not c["ok"]:
			return _bad(c)
		var ref := _tile_ref(ts, entry)
		if not ref["ok"]:
			return ref
		batch.append([c["value"], ref])
	for item in batch:
		_paint(layer, item[0], item[1])
	return _painted(layer, batch.size())


func _paint_rect(params: Dictionary) -> Dictionary:
	var l := _layer_with_tileset(params)
	if not l["ok"]:
		return l
	var r := _rect(params)
	if not r["ok"]:
		return _bad(r)
	var ref := _tile_ref(l["tileset"], params)
	if not ref["ok"]:
		return ref
	var rect: Rect2i = r["value"]
	for y in range(rect.position.y, rect.end.y):
		for x in range(rect.position.x, rect.end.x):
			_paint(l["node"], Vector2i(x, y), ref)
	return _painted(l["node"], rect.size.x * rect.size.y)


func _paint_line(params: Dictionary) -> Dictionary:
	var l := _layer_with_tileset(params)
	if not l["ok"]:
		return l
	var a := MCPDataUtil.parse_vec2i(params.get("from"), "from")
	if not a["ok"]:
		return _bad(a)
	var b := MCPDataUtil.parse_vec2i(params.get("to"), "to")
	if not b["ok"]:
		return _bad(b)
	var ref := _tile_ref(l["tileset"], params)
	if not ref["ok"]:
		return ref
	var from: Vector2i = a["value"]
	var to: Vector2i = b["value"]
	var steps := maxi(absi(to.x - from.x), absi(to.y - from.y))
	if steps > AREA_LIMIT:
		return _bad(MCPDataUtil.parse_error("the line is too long (%d cells)" % steps))
	# Bresenham from the first cell to the last one, both included.
	var cur := from
	var dx := absi(to.x - from.x)
	var dy := -absi(to.y - from.y)
	var sx := 1 if from.x < to.x else -1
	var sy := 1 if from.y < to.y else -1
	var err := dx + dy
	var painted := 0
	while true:
		_paint(l["node"], cur, ref)
		painted += 1
		if cur == to:
			break
		var e2 := 2 * err
		if e2 >= dy:
			err += dy
			cur.x += sx
		if e2 <= dx:
			err += dx
			cur.y += sy
	return _painted(l["node"], painted)


func _paint_pattern(params: Dictionary) -> Dictionary:
	var l := _layer_with_tileset(params)
	if not l["ok"]:
		return l
	var layer: TileMapLayer = l["node"]
	var ts: TileSet = l["tileset"]
	var origin := _coords(params)
	if not origin["ok"]:
		return _bad(origin)
	var raw = params.get("pattern")
	if typeof(raw) != TYPE_ARRAY or (raw as Array).is_empty():
		return _bad(MCPDataUtil.parse_error("pattern must be a non-empty array of {x, y, source_id, atlas_x, atlas_y}"))
	var parsed: Array = []
	for entry in raw:
		if typeof(entry) != TYPE_DICTIONARY:
			return _bad(MCPDataUtil.parse_error("every pattern cell must be an object with x, y, source_id, atlas_x and atlas_y"))
		var c := _coords(entry)
		if not c["ok"]:
			return _bad(c)
		var ref := _tile_ref(ts, entry)
		if not ref["ok"]:
			return ref
		parsed.append([c["value"], ref])
	# Relative cells inside the pattern; the given x, y is its top-left cell.
	var min: Vector2i = parsed[0][0]
	for item in parsed:
		min = Vector2i(mini(min.x, (item[0] as Vector2i).x), mini(min.y, (item[0] as Vector2i).y))
	var pattern := TileMapPattern.new()
	for item in parsed:
		pattern.set_cell((item[0] as Vector2i) - min, item[1]["source_id"], item[1]["atlas"], item[1]["alt"])
	layer.set_pattern((origin["value"] as Vector2i) + min, pattern)
	return _painted(layer, parsed.size())


func _pattern_place(params: Dictionary) -> Dictionary:
	var l := _layer_with_tileset(params)
	if not l["ok"]:
		return l
	var layer: TileMapLayer = l["node"]
	var ts: TileSet = l["tileset"]
	var count := ts.get_patterns_count()
	if count == 0:
		return _fail("NOT_FOUND", "the layer's TileSet has no patterns: save one with tileset.pattern_add first")
	var index := int(params.get("pattern", -1))
	if index < 0:
		index = count + index  # -1 = the last one, -2 = the one before...
	if index < 0 or index >= count:
		return _fail("NOT_FOUND", "pattern index must be between 0 and %d (the TileSet has %d patterns)" % [count - 1, count])
	var origin := _coords(params)
	if not origin["ok"]:
		return _bad(origin)
	var pattern: TileMapPattern = ts.get_pattern(index)
	var cells := pattern.get_used_cells()
	# TileMapPattern origins can be anywhere; normalize so the stamp's
	# top-left used cell lands exactly on x, y (same rule as paint_pattern).
	var min: Vector2i = cells[0]
	for cell in cells:
		min = Vector2i(mini(min.x, (cell as Vector2i).x), mini(min.y, (cell as Vector2i).y))
	layer.set_pattern((origin["value"] as Vector2i) + min, pattern)
	return _painted(layer, cells.size())


func _erase_cells(params: Dictionary) -> Dictionary:
	var l := _layer(params)
	if not l["ok"]:
		return l
	var cells := MCPDataUtil.parse_cells(params.get("cells"))
	if not cells["ok"]:
		return _bad(cells)
	var layer: TileMapLayer = l["node"]
	var erased := 0
	for coords in cells["value"]:
		if layer.get_cell_source_id(coords) != -1:
			erased += 1
		layer.erase_cell(coords)
	return _painted(layer, erased)


func _erase_rect(params: Dictionary) -> Dictionary:
	var l := _layer(params)
	if not l["ok"]:
		return l
	var r := _rect(params)
	if not r["ok"]:
		return _bad(r)
	var layer: TileMapLayer = l["node"]
	var rect: Rect2i = r["value"]
	var erased := 0
	for coords in layer.get_used_cells():
		if rect.has_point(coords):
			layer.erase_cell(coords)
			erased += 1
	return _painted(layer, erased)


func _replace_tile(params: Dictionary) -> Dictionary:
	var l := _layer_with_tileset(params)
	if not l["ok"]:
		return l
	var layer: TileMapLayer = l["node"]
	var ts: TileSet = l["tileset"]
	var from = params.get("from")
	var to = params.get("to")
	if typeof(from) != TYPE_DICTIONARY or typeof(to) != TYPE_DICTIONARY:
		return _bad(MCPDataUtil.parse_error("from and to must be objects with source_id, atlas_x, atlas_y"))
	var target := _tile_ref(ts, to)
	if not target["ok"]:
		return target
	if not MCPDataUtil._is_num(from.get("source_id")):
		return _bad(MCPDataUtil.parse_error("from.source_id is required"))
	var from_sid := int(from["source_id"])
	var from_atlas := Vector2i(-1, -1)
	if from.has("atlas_x") or from.has("atlas_y"):
		var c := _coords(from, "atlas_x", "atlas_y")
		if not c["ok"]:
			return _bad(c)
		from_atlas = c["value"]
	var from_alt := int(from.get("alternative", -1))
	if from.has("alternative") and not MCPDataUtil._is_num(from["alternative"]):
		return _bad(MCPDataUtil.parse_error("from.alternative must be an integer"))
	var rect: Rect2i
	var clip := false
	if params.has("rect"):
		var r := _rect(params)
		if not r["ok"]:
			return _bad(r)
		rect = r["value"]
		clip = true
	var replaced := 0
	for coords in layer.get_used_cells_by_id(from_sid, from_atlas, from_alt):
		if clip and not rect.has_point(coords):
			continue
		_paint(layer, coords, target)
		replaced += 1
	if replaced > 0:
		MCPSceneUtil.mark_unsaved()
	return MCPDataUtil.ok({"replaced": replaced, "cells": layer.get_used_cells().size()})


func _clear(params: Dictionary) -> Dictionary:
	var l := _layer(params)
	if not l["ok"]:
		return l
	var layer: TileMapLayer = l["node"]
	var cells := layer.get_used_cells().size()
	layer.clear()
	MCPSceneUtil.mark_unsaved()
	return MCPDataUtil.ok({"cleared": cells, "cells": 0})
