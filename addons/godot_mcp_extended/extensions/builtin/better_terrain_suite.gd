@tool
class_name MCPBetterTerrainSuite
extends MCPExtension
## MCP tools for Portponky's Better Terrain addon (res://addons/better-terrain).
## The terrains of a TileSet (including categories and the built-in
## decoration), the terrain type of every tile with its peering and symmetry,
## and terrain painting on the TileMapLayer nodes of the open scene.
## Godot's own terrain sets live in the "autotile" group, plain tile drawing
## in "tilemap" and TileSet editing in "tileset".
## All tools live in the "better_terrain" on-demand group and answer
## UNSUPPORTED when the addon is not installed or enabled.
##
## Tools that edit pass "path" (a .tres/.res TileSet) or "node" (a
## TileMapLayer of the open scene, whose TileSet is edited); tools that paint
## pass "node" and mark the scene unsaved.
##
## The names of the tools this suite had before (terrain.list, terrain.add,
## ...) still answer calls through registry aliases, so nothing breaks.

const GROUP := "better_terrain"
const GROUP_DESC := "Better Terrain addon: terrains, categories, decoration, tile types with peering and symmetry, and terrain painting on layers"
const GROUP_KW := ["better terrain", "terrain", "autotile", "peering", "symmetry", "tilemap", "tiles"]
const CELL_LIMIT := 5000
const AREA_LIMIT := 1000000
const FILL_LIMIT := 20000

const PATH := {"type": "string", "description": "TileSet resource path (res://...tres or .res)"}
const NODE := {"type": "string", "description": "TileMapLayer path relative to the root of the open scene; its TileSet is edited"}
const TARGET := {"path": PATH, "node": NODE}
const INDEX := {"type": "string", "description": "terrain index, or the (unique) name of a terrain (better_terrain.terrain_list)"}
const TILE_TYPE := {"type": "string", "description": "a terrain index or name, \"decoration\" (tiles that fill empty cells next to a terrain) or \"none\" (the tile belongs to no terrain)"}
const TILE := {"source_id": {"type": "integer", "description": "atlas source id in the TileSet"},
	"x": {"type": "integer", "description": "tile column in the atlas source"}, "y": {"type": "integer", "description": "tile row in the atlas source"},
	"alt_id": {"type": "integer", "default": 0, "description": "alternative tile id (0 = the base tile)"}}
const SAVE := {"type": "boolean", "default": true, "description": "write the TileSet back to its file (false = keep the change in memory only)"}
const CATEGORIES := {"type": "array", "items": {"oneOf": [{"type": "string"}, {"type": "integer"}]},
	"description": "categories this terrain matches as: category names or indexes (only terrains of type \"category\")"}
const DIRECTIONS := {"type": "array", "items": {"type": "string"}, "description": "peering directions: right_side, bottom_right_corner, ... (better_terrain.read lists the valid ones)"}


func register(registry: MCPToolRegistry, _server: Node) -> void:
	var g := func(desc: String) -> MCPToolOptions:
		return MCPToolOptions.new().with_description(desc).with_group(GROUP, GROUP_DESC, GROUP_KW)
	var live := func(desc: String) -> MCPToolOptions:
		return g.call(desc + " Works on the scene open in the editor and marks it unsaved.")
	var tile_props := {"path": PATH, "source_id": TILE["source_id"], "x": TILE["x"], "y": TILE["y"], "alt_id": TILE["alt_id"]}
	var tile_req := ["path", "source_id", "x", "y"]

	# -- reading --
	registry.add("better_terrain.read", _read, g.call("Read the Better Terrain setup of a TileSet (path) or of a layer's TileSet (node): terrains with name, color, type, categories and icon, the categories, the decoration and the peering directions each terrain type uses.").mark_read_only()
		.with_schema({"type": "object", "properties": TARGET}))
	registry.add("better_terrain.terrain_list", _terrain_list, g.call("List the terrains of a TileSet (index, name, color, type, categories, number of tiles), optionally only those of one type.").mark_read_only()
		.with_schema({"type": "object", "properties": {"path": PATH, "node": NODE, "type": {"type": "string", "description": "match_tiles, match_vertices or category"}}}))
	registry.add("better_terrain.terrain_get", _terrain_get, g.call("Read one terrain (index -1 is the decoration).").mark_read_only()
		.with_schema({"type": "object", "properties": {"path": PATH, "node": NODE, "index": INDEX}, "required": ["index"]}))
	registry.add("better_terrain.categories", _categories_list, g.call("List the categories of a TileSet: the terrains of type \"category\" that other terrains can match as.").mark_read_only()
		.with_schema({"type": "object", "properties": TARGET}))

	# -- terrains --
	registry.add("better_terrain.terrain_add", _terrain_add, g.call("Add a terrain to a TileSet and return its index. type: match_tiles (default), match_vertices or category; categories name the categories the terrain matches as. An icon is a resource path or {source_id, coord}.")
		.with_schema({"type": "object", "properties": {"path": PATH, "node": NODE, "name": {"type": "string"},
			"color": {"type": "string", "description": "#rrggbb or a color name (a color is picked when omitted)"},
			"type": {"type": "string"}, "categories": CATEGORIES, "icon": {}, "move_to": {"type": "integer", "description": "insert at this index instead of the end"}, "save": SAVE},
			"required": ["name"]}))
	registry.add("better_terrain.terrain_update", _terrain_update, g.call("Change a terrain: rename it, change its color or type, set the categories it matches as, give it an icon (null removes it) or move it to another index. Whatever is not passed stays as it is.")
		.with_schema({"type": "object", "properties": {"path": PATH, "node": NODE, "index": INDEX, "name": {"type": "string"}, "color": {"type": "string"}, "type": {"type": "string"},
			"categories": CATEGORIES, "icon": {"description": "resource path, {source_id, coord} or null"}, "move_to": {"type": "integer"}, "save": SAVE}, "required": ["index"]}))
	registry.add("better_terrain.terrain_swap", _terrain_swap, g.call("Swap the positions of two terrains; the tiles and rules that use them follow.")
		.with_schema({"type": "object", "properties": {"path": PATH, "node": NODE, "index": INDEX, "other": INDEX, "save": SAVE}, "required": ["index", "other"]}))
	registry.add("better_terrain.terrain_remove", _terrain_remove, g.call("Remove a terrain. The tiles that stood for it become plain tiles and the other terrains are renumbered.")
		.mark_destructive().with_schema({"type": "object", "properties": {"path": PATH, "node": NODE, "index": INDEX, "save": SAVE}, "required": ["index"]}))
	registry.add("better_terrain.decoration_update", _decoration_update, g.call("Change the built-in decoration (the name, color and icon shown for tiles that fill empty cells next to a terrain). Tiles become decoration tiles with better_terrain.tile_type_set.")
		.with_schema({"type": "object", "properties": {"path": PATH, "node": NODE, "name": {"type": "string"}, "color": {"type": "string"},
			"icon": {"description": "resource path, {source_id, coord} or null"}, "save": SAVE}}))

	# -- tiles --
	registry.add("better_terrain.tiles_list", _tiles_list, g.call("List the tiles of a TileSet that stand for a terrain (optionally of one terrain, \"decoration\" included) with their peering and symmetry.").mark_read_only()
		.with_schema({"type": "object", "properties": {"path": PATH, "index": TILE_TYPE}}))
	registry.add("better_terrain.tile_get", _tile_get, g.call("Read one tile's Better Terrain data: the terrain it stands for, its peering directions and its symmetry.").mark_read_only()
		.with_schema({"type": "object", "properties": tile_props, "required": tile_req}))
	registry.add("better_terrain.tile_type_set", _tile_type_set, g.call("Make tiles stand for a terrain (\"decoration\" for tiles that fill empty cells, \"none\" to take them out of every terrain). Pass x, y for one tile or rect = {x, y, w, h} for a block of tiles.")
		.with_schema({"type": "object", "properties": {"path": PATH, "source_id": TILE["source_id"], "alt_id": TILE["alt_id"], "x": TILE["x"], "y": TILE["y"],
			"rect": {"type": "object", "properties": {"x": {"type": "integer"}, "y": {"type": "integer"}, "w": {"type": "integer"}, "h": {"type": "integer"}}, "required": ["x", "y", "w", "h"]},
			"index": TILE_TYPE, "save": SAVE}, "required": ["path", "source_id", "index"]}))
	registry.add("better_terrain.tile_peering_add", _tile_peering_add, g.call("Add matching rules to a tile: in each listed direction the neighbouring cell must hold one of the given terrains. Tiles without rules fit anywhere.")
		.with_schema({"type": "object", "properties": {"path": PATH, "source_id": TILE["source_id"], "x": TILE["x"], "y": TILE["y"], "alt_id": TILE["alt_id"],
			"peering": DIRECTIONS, "types": {"type": "array", "items": {"oneOf": [{"type": "string"}, {"type": "integer"}]}, "description": "terrain indexes or names that may sit in that direction; \"empty\" for an empty cell"}, "save": SAVE},
			"required": tile_req + ["peering", "types"]}))
	registry.add("better_terrain.tile_peering_remove", _tile_peering_remove, g.call("Remove matching rules of a tile: the listed directions, either all of their terrains or only the given ones.")
		.with_schema({"type": "object", "properties": {"path": PATH, "source_id": TILE["source_id"], "x": TILE["x"], "y": TILE["y"], "alt_id": TILE["alt_id"],
			"peering": DIRECTIONS, "types": {"type": "array"}, "save": SAVE}, "required": tile_req + ["peering"]}))
	registry.add("better_terrain.tile_peering_set", _tile_peering_set, g.call("Replace every matching rule of a tile: peering = {\"right_side\": [\"Grass\"], \"bottom_side\": [\"Grass\"]} (directions left out have no rule).")
		.with_schema({"type": "object", "properties": {"path": PATH, "source_id": TILE["source_id"], "x": TILE["x"], "y": TILE["y"], "alt_id": TILE["alt_id"],
			"peering": {"type": "object", "description": "direction -> array of terrain indexes or names"}, "save": SAVE}, "required": tile_req + ["peering"]}))
	registry.add("better_terrain.tile_symmetry_set", _tile_symmetry_set, g.call("Set how a tile may be mirrored or rotated when it is placed: none, mirror, flip, reflect, rotate_clockwise, rotate_counter_clockwise, rotate_180, rotate_all or all.")
		.with_schema({"type": "object", "properties": {"path": PATH, "source_id": TILE["source_id"], "x": TILE["x"], "y": TILE["y"], "alt_id": TILE["alt_id"],
			"symmetry": {"type": "string"}, "save": SAVE}, "required": tile_req + ["symmetry"]}))
	registry.add("better_terrain.assign_blob", _assign_blob, g.call("Make a block of tiles (rect = {x, y, w, h}, 2x2 or 3x3) the autotile of one terrain: every tile gets the matching rules of its place in the block (centre, edge, corner), so the solver picks the right tile. Works for match_tiles and match_vertices terrains.")
		.with_schema({"type": "object", "properties": {"path": PATH, "source_id": TILE["source_id"], "alt_id": TILE["alt_id"],
			"rect": {"type": "object", "properties": {"x": {"type": "integer"}, "y": {"type": "integer"}, "w": {"type": "integer"}, "h": {"type": "integer"}}, "required": ["x", "y", "w", "h"]},
			"index": INDEX, "save": SAVE}, "required": ["path", "source_id", "rect", "index"]}))

	# -- painting --
	registry.add("better_terrain.cell_get", _cell_get, live.call("Read the terrain of one cell of a layer: the terrain index or empty / non_terrain, and the tile it holds.").mark_read_only()
		.with_schema({"type": "object", "properties": {"node": NODE, "x": {"type": "integer"}, "y": {"type": "integer"}, "coords": {"type": "array", "items": {"type": "integer"}}}, "required": ["node"]}))
	registry.add("better_terrain.cells_read", _cells_read, live.call("List the used cells of a layer with the terrain each one holds (optionally inside a rect).").mark_read_only()
		.with_schema({"type": "object", "properties": {"node": NODE, "rect": {"type": "object"}, "limit": {"type": "integer", "default": CELL_LIMIT}}, "required": ["node"]}))
	registry.add("better_terrain.cell_set", _cell_set, live.call("Paint one cell with a terrain (\"decoration\" or an empty cell with -1 / \"empty\"); the autotile solver runs over the cell and its neighbours unless update is false.")
		.with_schema({"type": "object", "properties": {"node": NODE, "x": {"type": "integer"}, "y": {"type": "integer"}, "coords": {"type": "array", "items": {"type": "integer"}},
			"index": {"type": "string", "description": "terrain index or name; -1 / \"empty\" erases the cell"}, "update": {"type": "boolean", "default": true}}, "required": ["node", "index"]}))
	registry.add("better_terrain.cells_set", _cells_set, live.call("Paint cells with a terrain (cells = [[x, y], ...] or rect = {x, y, w, h}); the autotile solver runs over them and their neighbours unless update is false.")
		.with_schema({"type": "object", "properties": {"node": NODE, "cells": {"type": "array"}, "rect": {"type": "object"},
			"index": {"type": "string", "description": "terrain index or name; -1 / \"empty\" erases the cells"}, "update": {"type": "boolean", "default": true}}, "required": ["node", "index"]}))
	registry.add("better_terrain.cells_replace", _cells_replace, live.call("Change cells that already show a tile of another terrain into the same shape of the given terrain (a grass edge becomes a stone edge), without running the solver.")
		.with_schema({"type": "object", "properties": {"node": NODE, "cells": {"type": "array"}, "rect": {"type": "object"}, "index": INDEX}, "required": ["node", "index"]}))
	registry.add("better_terrain.fill", _fill, live.call("Flood-fill from a cell: every cell connected to it that holds the same terrain gets the new terrain, then the solver runs over the filled area.")
		.with_schema({"type": "object", "properties": {"node": NODE, "x": {"type": "integer"}, "y": {"type": "integer"}, "index": {"type": "string"},
			"max_cells": {"type": "integer", "default": FILL_LIMIT}, "update": {"type": "boolean", "default": true}}, "required": ["node", "x", "y", "index"]}))
	registry.add("better_terrain.update", _update, live.call("Run the Better Terrain solver on cells (cells = [[x, y], ...] or rect), or on the whole layer when neither is given.")
		.with_schema({"type": "object", "properties": {"node": NODE, "cells": {"type": "array"}, "rect": {"type": "object"}}, "required": ["node"]}))

	# -- files --
	registry.add("better_terrain.save", _save, g.call("Write a TileSet resource to disk after edits made with save = false.")
		.with_schema({"type": "object", "properties": {"path": PATH}, "required": ["path"]}))

	# Names of the tools before this suite was reorganised: they still answer
	# calls but are no longer listed.
	for pair in [["terrain.list", "better_terrain.terrain_list"], ["terrain.add", "better_terrain.terrain_add"],
			["terrain.get", "better_terrain.terrain_get"], ["terrain.set", "better_terrain.terrain_update"],
			["terrain.remove", "better_terrain.terrain_remove"], ["terrain.set_tile_type", "better_terrain.tile_type_set"],
			["terrain.get_cell", "better_terrain.cell_get"], ["terrain.paint_cells", "better_terrain.cells_set"],
			["terrain.update", "better_terrain.update"], ["terrain.fill", "better_terrain.fill"],
			["terrain.save_tileset", "better_terrain.save"]]:
		registry.add_alias(String(pair[0]), String(pair[1]))


# ---- helpers -------------------------------------------------------------

func _fail(code: String, msg: String) -> Dictionary:
	return MCPSceneUtil.fail(code, msg)


func _bad(r: Dictionary) -> Dictionary:
	return _fail("INVALID_PARAMS", String(r["error"]))


## The BetterTerrain autoload and its enum tables: {"ok", "bt", "types",
## "kinds" (name -> value), "symmetries" (name -> value)}.
func _engine() -> Dictionary:
	var tree := Engine.get_main_loop() as SceneTree
	var bt: Node = (tree.root.get_node_or_null(NodePath("BetterTerrain")) if tree != null and tree.root != null else null)
	if bt == null:
		return _fail("UNSUPPORTED", "the Better Terrain addon is not installed or not enabled in this project (https://github.com/Portponky/better-terrain)")
	var consts: Dictionary = bt.get_script().get_script_constant_map()
	var types: Dictionary = consts.get("TerrainType", {})
	if types.is_empty() or not consts.has("TileCategory") or not consts.has("SymmetryType"):
		return _fail("UNSUPPORTED", "unsupported Better Terrain version: its terrain enums were not found")
	return {"ok": true, "bt": bt, "types": types, "kinds": _names(types), "symmetries": _names(consts.get("SymmetryType", {}))}


## Lower-case name -> value for an enum dictionary ("MAX" left out).
func _names(table: Dictionary) -> Dictionary:
	var out := {}
	for key in table:
		if String(key) != "MAX":
			out[String(key).to_lower()] = int(table[key])
	return out


func _kind_name(e: Dictionary, value: int) -> String:
	for key in e["kinds"]:
		if int(e["kinds"][key]) == value:
			return String(key)
	return str(value)


## First non-empty string among the given parameters.
func _text(params: Dictionary, keys: Array) -> String:
	for key in keys:
		if params.get(key) != null and not (typeof(params[key]) == TYPE_STRING and String(params[key]).strip_edges().is_empty()):
			return String(params[key]).strip_edges()
	return ""


## The TileSet to work on: "path" names a TileSet file, "node" a TileMapLayer
## of the open scene whose TileSet is edited. {"ok", "ts", "path" ("" when the
## TileSet is embedded in a scene), "layer"}.
func _open(params: Dictionary) -> Dictionary:
	var path := _text(params, ["path", "tileset_path"])
	if not path.is_empty():
		if not (MCPDataUtil.valid_res_path(path) and (path.ends_with(".tres") or path.ends_with(".res"))):
			return _bad(MCPDataUtil.parse_error("path must be a res:// path ending in .tres or .res"))
		if not ResourceLoader.exists(path):
			return _fail("NOT_FOUND", "TileSet not found: %s" % path)
		var res = load(path)
		if not (res is TileSet):
			return _fail("INVALID_PARAMS", "not a TileSet: %s" % path)
		return {"ok": true, "ts": res as TileSet, "path": path, "layer": null}
	var node := _text(params, ["node", "node_path"])
	if not node.is_empty():
		var l := MCPSceneUtil.find_typed(node, "TileMapLayer", "TileMapLayer")
		if not l["ok"]:
			return l
		var layer: TileMapLayer = l["node"]
		if layer.tile_set == null:
			return _fail("INVALID_STATE", "the layer has no TileSet: assign one with tilemap.layer_update (tile_set)")
		return {"ok": true, "ts": layer.tile_set, "path": String(layer.tile_set.resource_path), "layer": layer}
	return _bad(MCPDataUtil.parse_error("pass path (a TileSet resource) or node (a TileMapLayer of the open scene)"))


## Close an edit: mark the scene unsaved and write the TileSet unless
## save = false. A TileSet embedded in a scene cannot be written on its own.
func _finish(open: Dictionary, params: Dictionary, data: Dictionary) -> Dictionary:
	MCPSceneUtil.mark_unsaved()
	var path: String = open["path"]
	var save := bool(params.get("save", true))
	data["saved"] = false
	if not save:
		data["note"] = "kept in memory (save = false); write it with better_terrain.save before closing the editor"
	elif path.is_empty():
		data["note"] = "the TileSet is embedded in a scene file and was changed in memory; save the scene to keep the change"
	else:
		var err := ResourceSaver.save(open["ts"] as TileSet, path)
		if err != OK:
			data["success"] = false
			data["code"] = "SAVE_FAILED"
			data["error"] = "save failed (code %d); the change is only in memory" % err
			return data
		data["saved"] = true
	return MCPDataUtil.ok(data)


func _hex(c: Color) -> String:
	return "#%02x%02x%02x" % [c.r8, c.g8, c.b8]


## Color parameter; `fallback` when it is not given.
func _color(params: Dictionary, fallback: Color) -> Dictionary:
	if params.get("color") == null or (typeof(params["color"]) == TYPE_STRING and String(params["color"]).strip_edges().is_empty()):
		return {"ok": true, "value": fallback}
	return MCPDataUtil.parse_color(params["color"])


## A terrain kind ("match_tiles", "match_vertices", "category").
func _kind(e: Dictionary, raw, what: String) -> Dictionary:
	var kinds: Dictionary = e["kinds"]
	if raw == null or (typeof(raw) == TYPE_STRING and String(raw).strip_edges().is_empty()):
		return {"ok": true, "value": int(kinds["match_tiles"])}
	if MCPDataUtil._is_num(raw):
		if kinds.values().has(int(raw)):
			return {"ok": true, "value": int(raw)}
		return _bad(MCPDataUtil.parse_error("%s must be match_tiles, match_vertices or category" % what))
	if typeof(raw) != TYPE_STRING:
		return _bad(MCPDataUtil.parse_error("%s must be match_tiles, match_vertices or category" % what))
	var wanted := String(raw).strip_edges().to_lower()
	if wanted == "decoration":
		return _fail("INVALID_PARAMS", "decoration is a single built-in terrain: mark tiles as decoration with better_terrain.tile_type_set (index \"decoration\") and name it with better_terrain.decoration_update")
	if not kinds.has(wanted):
		return _bad(MCPDataUtil.parse_error("%s must be match_tiles, match_vertices or category" % what))
	return {"ok": true, "value": int(kinds[wanted])}


## A terrain reference (index or unique name) -> {"ok", "value"}.
func _terrain_index(bt: Node, ts: TileSet, raw, what: String) -> Dictionary:
	var count := int(bt.terrain_count(ts))
	if MCPDataUtil._is_num(raw):
		var i := int(raw)
		if i < -1 or i >= count:
			return _fail("NOT_FOUND", "the TileSet has no terrain with index %d (better_terrain.terrain_list)" % i)
		return {"ok": true, "value": i}
	if typeof(raw) != TYPE_STRING or String(raw).strip_edges().is_empty():
		return _bad(MCPDataUtil.parse_error("%s must be a terrain index or name" % what))
	var wanted := String(raw).strip_edges().to_lower()
	var found := -1
	for i in count:
		if String(bt.get_terrain(ts, i)["name"]).to_lower() == wanted:
			if found >= 0:
				return _fail("INVALID_PARAMS", "several terrains are called \"%s\"; use the index" % wanted)
			found = i
	if found < 0:
		return _fail("NOT_FOUND", "the TileSet has no terrain named \"%s\" (better_terrain.terrain_list)" % wanted)
	return {"ok": true, "value": found}


## The terrain a tile stands for: a terrain index or name, "decoration"
## (-1) or "none" (-2).
func _tile_type(bt: Node, ts: TileSet, raw, what: String) -> Dictionary:
	if MCPDataUtil._is_num(raw) and int(raw) == -2:
		return {"ok": true, "value": -2}
	if typeof(raw) == TYPE_STRING:
		var word := String(raw).strip_edges().to_lower()
		if word in ["none", "non_terrain", "off"]:
			return {"ok": true, "value": -2}
		if word in ["decoration", "empty"]:
			return {"ok": true, "value": -1}
	return _terrain_index(bt, ts, raw, what)


## Categories given as names or indexes -> list of indexes. They must all be
## terrains of type "category".
func _categories(bt: Node, ts: TileSet, e: Dictionary, raw) -> Dictionary:
	var out: Array = []
	if raw == null:
		return {"ok": true, "value": out}
	if typeof(raw) != TYPE_ARRAY:
		return _bad(MCPDataUtil.parse_error("categories must be an array of category names or indexes"))
	for item in raw:
		var r := _terrain_index(bt, ts, item, "categories")
		if not r["ok"]:
			return r
		var i := int(r["value"])
		if i < 0 or int(bt.get_terrain(ts, i)["type"]) != int(e["types"]["CATEGORY"]):
			return _fail("INVALID_PARAMS", "\"%s\" is not a category; only terrains of type \"category\" can be listed in categories" % str(item))
		if not out.has(i):
			out.append(i)
	return {"ok": true, "value": out}


## Icon argument: null or "" = no icon, a resource path, or a dictionary
## with path or source_id + coord.
func _icon(raw) -> Dictionary:
	if raw == null or (typeof(raw) == TYPE_STRING and String(raw).strip_edges().is_empty()):
		return {"ok": true, "value": {}}
	if typeof(raw) == TYPE_STRING:
		return {"ok": true, "value": {"path": String(raw).strip_edges()}}
	if typeof(raw) != TYPE_DICTIONARY:
		return _bad(MCPDataUtil.parse_error("icon must be a resource path or {\"source_id\": 0, \"coord\": [x, y]}"))
	if raw.has("path") and raw["path"] != null:
		return {"ok": true, "value": {"path": String(raw["path"]).strip_edges()}}
	if raw.has("source_id") and raw.has("coord"):
		if not MCPDataUtil._is_num(raw["source_id"]):
			return _bad(MCPDataUtil.parse_error("icon.source_id must be the id of an atlas source"))
		var c := MCPDataUtil.parse_vec2i(raw["coord"], "icon.coord")
		if not c["ok"]:
			return _bad(c)
		return {"ok": true, "value": {"source_id": int(raw["source_id"]), "coord": c["value"]}}
	return _bad(MCPDataUtil.parse_error("icon must be a resource path or {\"source_id\": 0, \"coord\": [x, y]}"))


func _icon_out(icon) -> Dictionary:
	var out := {}
	if typeof(icon) != TYPE_DICTIONARY:
		return out
	if icon.has("path"):
		out["path"] = String(icon["path"])
	elif icon.has("source_id") and icon.has("coord"):
		out["source_id"] = int(icon["source_id"])
		out["coord"] = [int(icon["coord"].x), int(icon["coord"].y)]
	return out


## Move `from` to index `to`: swap_terrains() only exchanges two terrains,
## so the terrain bubbles to its place one swap at a time.
func _move(bt: Node, ts: TileSet, from: int, to: int) -> void:
	var step := 1 if to > from else -1
	var cur := from
	while cur != to:
		bt.swap_terrains(ts, cur, cur + step)
		cur += step


func _move_target(params: Dictionary, count: int) -> Dictionary:
	if not MCPDataUtil._is_num(params.get("move_to")):
		return _bad(MCPDataUtil.parse_error("move_to must be the index to move the terrain to"))
	var to := int(params["move_to"])
	if to < 0 or to >= count:
		return _fail("NOT_FOUND", "move_to %d is outside 0..%d" % [to, count - 1])
	return {"ok": true, "value": to}


## Name of the TileSet's tile shape.
func _shape(ts: TileSet) -> String:
	for key in MCPDataUtil.TILE_SHAPES:
		if int(MCPDataUtil.TILE_SHAPES[key]) == ts.tile_shape:
			return String(key)
	return str(ts.tile_shape)


func _bit_names(bits: Array) -> Array:
	var out: Array = []
	for bit in bits:
		out.append(MCPDataUtil.peering_name(int(bit)))
	return out


## Atlas source of a TileSet: {"ok", "source", "id"}.
func _atlas(ts: TileSet, params: Dictionary) -> Dictionary:
	if not MCPDataUtil._is_num(params.get("source_id")):
		return _bad(MCPDataUtil.parse_error("source_id must be the id of an atlas source of the TileSet"))
	var sid := int(params["source_id"])
	if not ts.has_source(sid):
		return _fail("NOT_FOUND", "the TileSet has no source with id %d (tileset.read lists them)" % sid)
	var source = ts.get_source(sid)
	if not (source is TileSetAtlasSource):
		return _bad(MCPDataUtil.parse_error("source %d is a %s; this tool needs an atlas source" % [sid, source.get_class()]))
	return {"ok": true, "source": source, "id": sid}


## One tile of an atlas source: {"ok", "entry": {sid, coords, alt, td}}.
func _tile(source: TileSetAtlasSource, sid: int, params: Dictionary) -> Dictionary:
	if not (MCPDataUtil._is_num(params.get("x")) and MCPDataUtil._is_num(params.get("y"))):
		return _bad(MCPDataUtil.parse_error("pass the tile position with x and y (atlas cells)"))
	var coords := Vector2i(int(params["x"]), int(params["y"]))
	if not source.has_tile(coords):
		var base := source.get_tile_at_coords(coords)
		if base != coords and source.has_tile(base):
			return _fail("NOT_FOUND", "(%d, %d) belongs to the %dx%d tile at (%d, %d); address a tile by its top-left cell" % [
				coords.x, coords.y, source.get_tile_size_in_atlas(base).x, source.get_tile_size_in_atlas(base).y, base.x, base.y])
		return _fail("NOT_FOUND", "no tile at (%d, %d) in source %d (tileset.tiles_list, tileset.tile_create)" % [coords.x, coords.y, sid])
	var alt := int(params.get("alt_id", 0))
	if not source.has_alternative_tile(coords, alt):
		return _fail("NOT_FOUND", "tile (%d, %d) has no alternative with id %d" % [coords.x, coords.y, alt])
	return {"ok": true, "entry": {"sid": sid, "coords": coords, "alt": alt, "td": source.get_tile_data(coords, alt)}}


## Every tile of a TileSet (base tiles and alternatives): Array of {sid, coords, alt, td}.
func _tiles(ts: TileSet) -> Array:
	var out: Array = []
	for i in ts.get_source_count():
		var sid := ts.get_source_id(i)
		var src = ts.get_source(sid)
		if not (src is TileSetAtlasSource):
			continue
		var atlas := src as TileSetAtlasSource
		for t in atlas.get_tiles_count():
			var coords := atlas.get_tile_id(t)
			for a in atlas.get_alternative_tiles_count(coords):
				var alt := atlas.get_alternative_tile_id(coords, a)
				var td := atlas.get_tile_data(coords, alt)
				if td != null:
					out.append({"sid": sid, "coords": coords, "alt": alt, "td": td})
	return out


## Peering directions (CellNeighbor values) a terrain of the given kind uses
## with the shape of this TileSet.
func _valid_bits(bt: Node, ts: TileSet, kind: int) -> Array:
	var out: Array = []
	for bit in bt.data.get_terrain_peering_cells(ts, kind):
		out.append(int(bit))
	return out


## Peering directions a tile may have rules for: those of the terrain it
## stands for (decoration tiles use the match_tiles directions).
func _tile_bits(bt: Node, ts: TileSet, e: Dictionary, td: TileData) -> Dictionary:
	var index := int(bt.get_tile_terrain_type(td))
	if index == -2:
		return _fail("INVALID_STATE", "the tile belongs to no terrain; give it one with better_terrain.tile_type_set first")
	if index >= int(bt.terrain_count(ts)):
		return _fail("INVALID_STATE", "the terrain this tile stood for was removed; give it one again with better_terrain.tile_type_set")
	var kind := int(e["types"]["DECORATION"])
	if index >= 0:
		kind = int(bt.get_terrain(ts, index)["type"])
	return {"ok": true, "bits": _valid_bits(bt, ts, kind)}


## Peering directions given as one name or a list of names -> {"ok", "bits"}.
func _bits(raw, valid: Array, what: String) -> Dictionary:
	var names: Array = []
	if typeof(raw) == TYPE_STRING:
		names = [raw]
	elif typeof(raw) == TYPE_ARRAY:
		names = raw
	else:
		return _bad(MCPDataUtil.parse_error("%s must be a peering direction name or a list of them; valid: %s" % [what, ", ".join(_bit_names(valid))]))
	var bits: Array = []
	for item in names:
		var bit := MCPDataUtil.peering_bit(item)
		if bit < 0 or not valid.has(bit):
			return _fail("INVALID_PARAMS", "\"%s\" is not a peering direction this terrain uses; valid: %s" % [String(item), ", ".join(_bit_names(valid))])
		if not bits.has(bit):
			bits.append(bit)
	if bits.is_empty():
		return _bad(MCPDataUtil.parse_error("%s must name at least one peering direction" % what))
	return {"ok": true, "bits": bits}


## Terrains given as indexes or names -> list of indexes ("empty" is allowed
## for a rule that matches an empty cell).
func _types_list(bt: Node, ts: TileSet, raw) -> Dictionary:
	if typeof(raw) != TYPE_ARRAY or (raw as Array).is_empty():
		return _bad(MCPDataUtil.parse_error("types must be a non-empty array of terrain indexes or names"))
	var out: Array = []
	for item in raw:
		if typeof(item) == TYPE_STRING and String(item).strip_edges().to_lower() in ["empty", "decoration"]:
			if not out.has(-1):
				out.append(-1)
			continue
		var r := _terrain_index(bt, ts, item, "types")
		if not r["ok"]:
			return r
		if not out.has(int(r["value"])):
			out.append(int(r["value"]))
	return {"ok": true, "value": out}


## Drop every matching rule of a tile.
func _clear_rules(bt: Node, ts: TileSet, td: TileData) -> void:
	for bit in bt.tile_peering_keys(td):
		for t in bt.tile_peering_types(td, bit):
			bt.remove_tile_peering_type(ts, td, int(bit), int(t))


func _type_label(bt: Node, ts: TileSet, index: int) -> String:
	if index == -1:
		return "decoration"
	if index == -2:
		return "none"
	return String(bt.get_terrain(ts, index).get("name", str(index)))


func _terrain_out(bt: Node, ts: TileSet, e: Dictionary, index: int) -> Dictionary:
	var t: Dictionary = bt.get_terrain(ts, index)
	if not t.get("valid", false):
		return {}
	var cats: Array = []
	var names: Array = []
	for c in t["categories"]:
		cats.append(int(c))
		names.append(_type_label(bt, ts, int(c)))
	var tiles := 0
	for entry in _tiles(ts):
		if int(bt.get_tile_terrain_type(entry["td"])) == index:
			tiles += 1
	return {"index": index, "name": String(t["name"]), "color": _hex(t["color"]), "type": _kind_name(e, int(t["type"])),
		"categories": cats, "category_names": names, "icon": _icon_out(t.get("icon", {})), "tiles": tiles}


func _tile_out(bt: Node, ts: TileSet, e: Dictionary, entry: Dictionary) -> Dictionary:
	var td: TileData = entry["td"]
	var index := int(bt.get_tile_terrain_type(td))
	var peering := {}
	for bit in bt.tile_peering_keys(td):
		var types: Array = []
		for t in bt.tile_peering_types(td, bit):
			types.append(int(t))
		peering[MCPDataUtil.peering_name(int(bit))] = types
	var sym := int(bt.get_tile_symmetry_type(td))
	var sym_name := str(sym)
	for key in e["symmetries"]:
		if int(e["symmetries"][key]) == sym:
			sym_name = String(key)
	return {"source_id": int(entry["sid"]), "atlas_x": (entry["coords"] as Vector2i).x, "atlas_y": (entry["coords"] as Vector2i).y,
		"alternative": int(entry["alt"]), "index": index, "terrain": _type_label(bt, ts, index), "symmetry": sym_name, "peering": peering}


## The Better Terrain meta of a TileSet is stored under this key.
func _meta_key(bt: Node) -> StringName:
	return bt.get_script().get_script_constant_map().get("TERRAIN_META", &"_better_terrain")


## remove_terrain() renumbers the tiles but leaves the category lists of the
## other terrains pointing at the old indexes; point them at the new ones.
## Returns how many references were corrected.
func _repair_categories(bt: Node, ts: TileSet, removed: int) -> int:
	var key := _meta_key(bt)
	if not ts.has_meta(key):
		return 0
	var meta: Dictionary = ts.get_meta(key)
	if not meta.has("terrains"):
		return 0
	var fixed := 0
	for t in meta["terrains"]:
		var out: Array = []
		for c in t[3]:
			var value := int(c)
			if value == removed:
				continue
			if value > removed:
				value -= 1
				fixed += 1
			if not out.has(value):
				out.append(value)
		t[3] = out
	if fixed > 0:
		ts.set_meta(key, meta)
		ts.emit_changed()
	return fixed


## The layer to paint on: {"ok", "layer"}.
func _layer(params: Dictionary) -> Dictionary:
	var node := _text(params, ["node", "node_path"])
	if node.is_empty():
		return _bad(MCPDataUtil.parse_error("node must be the path of a TileMapLayer in the open scene"))
	var l := MCPSceneUtil.find_typed(node, "TileMapLayer", "TileMapLayer")
	if not l["ok"]:
		return l
	var layer: TileMapLayer = l["node"]
	if layer.tile_set == null:
		return _fail("INVALID_STATE", "the layer has no TileSet: assign one with tilemap.layer_update (tile_set)")
	return {"ok": true, "layer": layer}


## One cell given as x and y (or coords = [x, y]).
func _coords(params: Dictionary) -> Dictionary:
	if params.get("coords") != null:
		return MCPDataUtil.parse_vec2i(params["coords"], "coords")
	if MCPDataUtil._is_num(params.get("x")) and MCPDataUtil._is_num(params.get("y")):
		return {"ok": true, "value": Vector2i(int(params["x"]), int(params["y"]))}
	return MCPDataUtil.parse_error("pass the cell as x and y (or coords: [x, y])")


## Cells given as cells = [[x, y], ...] or as a rect {x, y, w, h}.
func _cells(params: Dictionary, what: String) -> Dictionary:
	var cells: Array = []
	if params.get("rect") != null:
		var r := MCPDataUtil.parse_recti(params["rect"])
		if not r["ok"]:
			return _bad(r)
		var rect: Rect2i = r["value"]
		if rect.size.x <= 0 or rect.size.y <= 0 or rect.size.x * rect.size.y > CELL_LIMIT:
			return _bad(MCPDataUtil.parse_error("the rect width and height must be positive and cover at most %d cells" % CELL_LIMIT))
		for y in range(rect.position.y, rect.end.y):
			for x in range(rect.position.x, rect.end.x):
				cells.append(Vector2i(x, y))
		return {"ok": true, "cells": cells}
	if params.get(what) == null:
		return _bad(MCPDataUtil.parse_error("pass %s = [[x, y], ...] or rect = {x, y, w, h}" % what))
	var c := MCPDataUtil.parse_cells(params[what])
	if not c["ok"]:
		return _bad(c)
	cells = c["value"]
	if (cells as Array).is_empty():
		return _bad(MCPDataUtil.parse_error("%s must hold at least one cell" % what))
	if cells.size() > CELL_LIMIT:
		return _bad(MCPDataUtil.parse_error("%s holds %d cells; the limit is %d" % [what, cells.size(), CELL_LIMIT]))
	return {"ok": true, "cells": cells}


## What to paint: a terrain index or name, or -1 / "empty" to erase.
func _paint_index(bt: Node, ts: TileSet, raw, what: String) -> Dictionary:
	if typeof(raw) == TYPE_STRING and String(raw).strip_edges().to_lower() in ["empty", "erase"]:
		return {"ok": true, "value": -1}
	return _terrain_index(bt, ts, raw, what)


## Fail when no tile stands for the terrain that is about to be painted.
func _paintable(bt: Node, ts: TileSet, index: int) -> Dictionary:
	if index < 0:
		return {"ok": true}
	for entry in _tiles(ts):
		if int(bt.get_tile_terrain_type(entry["td"])) == index:
			return {"ok": true}
	return _fail("INVALID_STATE", "no tile stands for terrain %d, so nothing could be painted; assign tiles with better_terrain.tile_type_set (or better_terrain.assign_blob) first" % index)


func _cell_out(bt: Node, ts: TileSet, layer: TileMapLayer, coords: Vector2i) -> Dictionary:
	var index := int(bt.get_cell(layer, coords))
	var label := "empty"
	if index == -2:
		label = "non_terrain"
	elif index == -3:
		label = "error"
	elif index >= 0:
		label = _type_label(bt, ts, index)
	return {"x": coords.x, "y": coords.y, "empty": layer.get_cell_source_id(coords) == -1, "index": index, "terrain": label,
		"source_id": layer.get_cell_source_id(coords), "atlas_x": layer.get_cell_atlas_coords(coords).x,
		"atlas_y": layer.get_cell_atlas_coords(coords).y, "alternative": layer.get_cell_alternative_tile(coords)}


func _tile_key(layer: TileMapLayer, coords: Vector2i) -> String:
	return "%d/%d/%d/%d" % [layer.get_cell_source_id(coords), layer.get_cell_atlas_coords(coords).x, layer.get_cell_atlas_coords(coords).y, layer.get_cell_alternative_tile(coords)]


# ---- reading -------------------------------------------------------------


func _read(params: Dictionary) -> Dictionary:
	var e := _engine()
	if not e["ok"]:
		return e
	var open := _open(params)
	if not open["ok"]:
		return open
	var bt: Node = e["bt"]
	var ts: TileSet = open["ts"]
	var terrains: Array = []
	var categories: Array = []
	var count := int(bt.terrain_count(ts))
	for i in count:
		terrains.append(_terrain_out(bt, ts, e, i))
		if int(bt.get_terrain(ts, i)["type"]) == int(e["types"]["CATEGORY"]):
			categories.append(i)
	var peering := {}
	for kind in ["match_tiles", "match_vertices"]:
		peering[kind] = _bit_names(_valid_bits(bt, ts, int(e["kinds"][kind])))
	return MCPDataUtil.ok({"path": open["path"], "terrain_count": count, "terrains": terrains, "categories": categories,
		"decoration": _terrain_out(bt, ts, e, -1), "peering": peering, "tile_shape": _shape(ts)})


func _terrain_list(params: Dictionary) -> Dictionary:
	var e := _engine()
	if not e["ok"]:
		return e
	var open := _open(params)
	if not open["ok"]:
		return open
	var bt: Node = e["bt"]
	var ts: TileSet = open["ts"]
	var only := -1
	if params.get("type") != null:
		var kind := _kind(e, params["type"], "type")
		if not kind["ok"]:
			return kind
		only = int(kind["value"])
	var out: Array = []
	for i in int(bt.terrain_count(ts)):
		if only < 0 or int(bt.get_terrain(ts, i)["type"]) == only:
			out.append(_terrain_out(bt, ts, e, i))
	return MCPDataUtil.ok({"terrains": out, "count": out.size(), "terrain_count": int(bt.terrain_count(ts))})


func _terrain_get(params: Dictionary) -> Dictionary:
	var e := _engine()
	if not e["ok"]:
		return e
	var open := _open(params)
	if not open["ok"]:
		return open
	var bt: Node = e["bt"]
	var ref := _terrain_index(bt, open["ts"], params.get("index"), "index")
	if not ref["ok"]:
		return ref
	return MCPDataUtil.ok({"terrain": _terrain_out(bt, open["ts"], e, int(ref["value"]))})


func _categories_list(params: Dictionary) -> Dictionary:
	var e := _engine()
	if not e["ok"]:
		return e
	var open := _open(params)
	if not open["ok"]:
		return open
	var bt: Node = e["bt"]
	var ts: TileSet = open["ts"]
	var out: Array = []
	for c in bt.get_terrain_categories(ts):
		var entry := {"index": int(c["id"]), "name": String(c["name"]), "color": _hex(c["color"])}
		var used: Array = []
		for i in int(bt.terrain_count(ts)):
			if (bt.get_terrain(ts, i)["categories"] as Array).has(int(c["id"])):
				used.append(_type_label(bt, ts, i))
		entry["used_by"] = used
		out.append(entry)
	return MCPDataUtil.ok({"categories": out, "count": out.size()})


# ---- terrains ------------------------------------------------------------


func _terrain_add(params: Dictionary) -> Dictionary:
	var e := _engine()
	if not e["ok"]:
		return e
	var bt: Node = e["bt"]
	var open := _open(params)
	if not open["ok"]:
		return open
	var ts: TileSet = open["ts"]
	var wanted := String(params.get("name", "")).strip_edges()
	if wanted.is_empty():
		return _bad(MCPDataUtil.parse_error("name must be the name of the new terrain"))
	var kind := _kind(e, params.get("type"), "type")
	if not kind["ok"]:
		return kind
	var count := int(bt.terrain_count(ts))
	var color := _color(params, Color.from_hsv(fposmod(count * 0.37, 1.0), 0.75, 0.9))
	if not color["ok"]:
		return _bad(color)
	var cats := _categories(bt, ts, e, params.get("categories"))
	if not cats["ok"]:
		return cats
	if int(kind["value"]) == int(e["types"]["CATEGORY"]) and not (cats["value"] as Array).is_empty():
		return _fail("INVALID_PARAMS", "a category cannot belong to categories itself; leave them out or use type match_tiles or match_vertices")
	var icon := _icon(params.get("icon"))
	if not icon["ok"]:
		return _bad(icon)
	if not bt.add_terrain(ts, wanted, color["value"], int(kind["value"]), cats["value"], icon["value"]):
		return _fail("INVALID_PARAMS", "Better Terrain refused the terrain (check the name, type, categories and icon)")
	var final := count
	if params.get("move_to") != null:
		var to := _move_target(params, count + 1)
		if not to["ok"]:
			bt.remove_terrain(ts, count)
			return to
		_move(bt, ts, count, int(to["value"]))
		final = int(to["value"])
	return _finish(open, params, {"index": final, "terrain": _terrain_out(bt, ts, e, final)})


func _terrain_update(params: Dictionary) -> Dictionary:
	var e := _engine()
	if not e["ok"]:
		return e
	var bt: Node = e["bt"]
	var open := _open(params)
	if not open["ok"]:
		return open
	var ts: TileSet = open["ts"]
	var ref := _terrain_index(bt, ts, params.get("index"), "index")
	if not ref["ok"]:
		return ref
	var i := int(ref["value"])
	if i < 0:
		return _fail("INVALID_PARAMS", "the decoration is not a terrain that can be moved or retyped; use better_terrain.decoration_update")
	var cur: Dictionary = bt.get_terrain(ts, i)
	var wanted := String(cur["name"])
	if params.get("name") != null:
		wanted = String(params["name"]).strip_edges()
	if wanted.is_empty():
		return _bad(MCPDataUtil.parse_error("name cannot be empty"))
	var kind := int(cur["type"])
	if params.get("type") != null:
		var k := _kind(e, params["type"], "type")
		if not k["ok"]:
			return k
		kind = int(k["value"])
	var color: Color = cur["color"]
	if params.get("color") != null:
		var c := MCPDataUtil.parse_color(params["color"])
		if not c["ok"]:
			return _bad(c)
		color = c["value"]
	var categories: Array = []
	if params.get("categories") != null:
		var cats := _categories(bt, ts, e, params["categories"])
		if not cats["ok"]:
			return cats
		categories = cats["value"]
	elif kind != int(e["types"]["CATEGORY"]):
		for c in cur["categories"]:
			categories.append(int(c))
	# Whatever was not passed stays as it is. An icon that was never set is
	# stored as {valid = false} by older versions of this suite; drop it.
	var icon: Dictionary = {}
	if params.has("icon"):
		var ic := _icon(params["icon"])
		if not ic["ok"]:
			return _bad(ic)
		icon = ic["value"]
	elif cur["icon"].has("path") or cur["icon"].has("source_id"):
		icon = cur["icon"]
	if not bt.set_terrain(ts, i, wanted, color, kind, categories, icon):
		return _fail("INVALID_PARAMS", "Better Terrain refused the change: a terrain of type \"category\" takes no categories, other terrains take only existing categories, and the name cannot be empty")
	var final := i
	if params.get("move_to") != null:
		var to := _move_target(params, int(bt.terrain_count(ts)))
		if not to["ok"]:
			return to
		_move(bt, ts, i, int(to["value"]))
		final = int(to["value"])
	return _finish(open, params, {"index": final, "terrain": _terrain_out(bt, ts, e, final)})


func _terrain_swap(params: Dictionary) -> Dictionary:
	var e := _engine()
	if not e["ok"]:
		return e
	var bt: Node = e["bt"]
	var open := _open(params)
	if not open["ok"]:
		return open
	var ts: TileSet = open["ts"]
	var a := _terrain_index(bt, ts, params.get("index"), "index")
	if not a["ok"]:
		return a
	var b := _terrain_index(bt, ts, params.get("other"), "other")
	if not b["ok"]:
		return b
	if int(a["value"]) < 0 or int(b["value"]) < 0:
		return _fail("INVALID_PARAMS", "the decoration cannot be swapped")
	if int(a["value"]) == int(b["value"]):
		return MCPDataUtil.ok({"swapped": false, "note": "both indexes name the same terrain"})
	if not bt.swap_terrains(ts, int(a["value"]), int(b["value"])):
		return _fail("INVALID_STATE", "Better Terrain could not swap the terrains")
	var out: Array = [_terrain_out(bt, ts, e, int(a["value"])), _terrain_out(bt, ts, e, int(b["value"]))]
	return _finish(open, params, {"swapped": true, "terrains": out})


func _terrain_remove(params: Dictionary) -> Dictionary:
	var e := _engine()
	if not e["ok"]:
		return e
	var bt: Node = e["bt"]
	var open := _open(params)
	if not open["ok"]:
		return open
	var ts: TileSet = open["ts"]
	var ref := _terrain_index(bt, ts, params.get("index"), "index")
	if not ref["ok"]:
		return ref
	var i := int(ref["value"])
	if i < 0:
		return _fail("INVALID_PARAMS", "the decoration cannot be removed; it is part of Better Terrain")
	var before := _terrain_out(bt, ts, e, i)
	if not bt.remove_terrain(ts, i):
		return _fail("INVALID_STATE", "Better Terrain could not remove terrain %d" % i)
	var fixed := _repair_categories(bt, ts, i)
	return _finish(open, params, {"removed": before, "categories_fixed": fixed, "terrain_count": int(bt.terrain_count(ts))})


func _decoration_update(params: Dictionary) -> Dictionary:
	var e := _engine()
	if not e["ok"]:
		return e
	var bt: Node = e["bt"]
	var open := _open(params)
	if not open["ok"]:
		return open
	var ts: TileSet = open["ts"]
	var cur: Dictionary = bt.get_terrain(ts, -1)
	var key := _meta_key(bt)
	if not cur.get("valid", false) or not ts.has_meta(key):
		return _fail("INVALID_STATE", "this TileSet has no Better Terrain data yet; add a terrain first with better_terrain.terrain_add")
	var wanted := String(cur["name"])
	if params.get("name") != null:
		wanted = String(params["name"]).strip_edges()
	if wanted.is_empty():
		return _bad(MCPDataUtil.parse_error("name cannot be empty"))
	var color: Color = cur["color"]
	if params.get("color") != null:
		var c := MCPDataUtil.parse_color(params["color"])
		if not c["ok"]:
			return _bad(c)
		color = c["value"]
	var icon: Dictionary = cur["icon"]
	if params.has("icon"):
		var ic := _icon(params["icon"])
		if not ic["ok"]:
			return _bad(ic)
		icon = ic["value"]
	var meta: Dictionary = (ts.get_meta(key) as Dictionary).duplicate(true)
	meta["decoration"] = [wanted, color, int(e["types"]["DECORATION"]), [], icon]
	ts.set_meta(key, meta)
	ts.emit_changed()
	return _finish(open, params, {"decoration": _terrain_out(bt, ts, e, -1)})


# ---- tiles ---------------------------------------------------------------


func _tiles_list(params: Dictionary) -> Dictionary:
	var e := _engine()
	if not e["ok"]:
		return e
	var open := _open(params)
	if not open["ok"]:
		return open
	var bt: Node = e["bt"]
	var ts: TileSet = open["ts"]
	var every := params.get("index") == null
	var wanted := -2
	if not every:
		var t := _tile_type(bt, ts, params["index"], "index")
		if not t["ok"]:
			return t
		wanted = int(t["value"])
	var out: Array = []
	for entry in _tiles(ts):
		var kind := int(bt.get_tile_terrain_type(entry["td"]))
		# Without "index": every tile that stands for a terrain, decoration
		# tiles included; tiles that belong to no terrain are left out.
		if (every and kind != -2) or (not every and kind == wanted):
			out.append(_tile_out(bt, ts, e, entry))
	return MCPDataUtil.ok({"tiles": out, "count": out.size()})


func _tile_get(params: Dictionary) -> Dictionary:
	var e := _engine()
	if not e["ok"]:
		return e
	var open := _open(params)
	if not open["ok"]:
		return open
	var ts: TileSet = open["ts"]
	var a := _atlas(ts, params)
	if not a["ok"]:
		return a
	var t := _tile(a["source"], a["id"], params)
	if not t["ok"]:
		return t
	return MCPDataUtil.ok({"tile": _tile_out(e["bt"], ts, e, t["entry"])})


func _tile_type_set(params: Dictionary) -> Dictionary:
	var e := _engine()
	if not e["ok"]:
		return e
	var bt: Node = e["bt"]
	var open := _open(params)
	if not open["ok"]:
		return open
	var ts: TileSet = open["ts"]
	var a := _atlas(ts, params)
	if not a["ok"]:
		return a
	var t := _tile_type(bt, ts, params.get("index", params.get("terrain_index")), "index")
	if not t["ok"]:
		return t
	var index := int(t["value"])
	if index >= 0 and int(bt.get_terrain(ts, index)["type"]) == int(e["types"]["CATEGORY"]):
		return _fail("INVALID_STATE", "terrain %d is a category: it only groups terrains for matching rules and holds no tiles" % index)
	var entries: Array = []
	if params.get("rect") != null:
		var r := MCPDataUtil.parse_recti(params["rect"])
		if not r["ok"]:
			return _bad(r)
		var rect: Rect2i = r["value"]
		if rect.size.x <= 0 or rect.size.y <= 0 or rect.size.x * rect.size.y > 4096:
			return _bad(MCPDataUtil.parse_error("the rect width and height must be positive and cover at most 4096 tiles"))
		for y in range(rect.position.y, rect.end.y):
			for x in range(rect.position.x, rect.end.x):
				var one := _tile(a["source"], a["id"], {"x": x, "y": y, "alt_id": params.get("alt_id", 0)})
				if not one["ok"]:
					return one
				entries.append(one["entry"])
	else:
		var one := _tile(a["source"], a["id"], params)
		if not one["ok"]:
			return one
		entries.append(one["entry"])
	var out: Array = []
	for entry in entries:
		if not bt.set_tile_terrain_type(ts, entry["td"], index):
			return _fail("INVALID_STATE", "Better Terrain refused the terrain type for tile (%d, %d)" % [(entry["coords"] as Vector2i).x, (entry["coords"] as Vector2i).y])
		out.append(_tile_out(bt, ts, e, entry))
	return _finish(open, params, {"index": index, "count": out.size(), "tiles": out})


func _tile_peering_add(params: Dictionary) -> Dictionary:
	var e := _engine()
	if not e["ok"]:
		return e
	var bt: Node = e["bt"]
	var open := _open(params)
	if not open["ok"]:
		return open
	var ts: TileSet = open["ts"]
	var a := _atlas(ts, params)
	if not a["ok"]:
		return a
	var t := _tile(a["source"], a["id"], params)
	if not t["ok"]:
		return t
	var entry: Dictionary = t["entry"]
	var td: TileData = entry["td"]
	var valid := _tile_bits(bt, ts, e, td)
	if not valid["ok"]:
		return valid
	var bits := _bits(params.get("peering"), valid["bits"], "peering")
	if not bits["ok"]:
		return bits
	var types := _types_list(bt, ts, params.get("types"))
	if not types["ok"]:
		return types
	var added := 0
	var already := 0
	for bit in bits["bits"]:
		for type in types["value"]:
			if bt.add_tile_peering_type(ts, td, int(bit), int(type)):
				added += 1
			else:
				already += 1
	return _finish(open, params, {"added": added, "already": already, "tile": _tile_out(bt, ts, e, entry)})


func _tile_peering_remove(params: Dictionary) -> Dictionary:
	var e := _engine()
	if not e["ok"]:
		return e
	var bt: Node = e["bt"]
	var open := _open(params)
	if not open["ok"]:
		return open
	var ts: TileSet = open["ts"]
	var a := _atlas(ts, params)
	if not a["ok"]:
		return a
	var t := _tile(a["source"], a["id"], params)
	if not t["ok"]:
		return t
	var entry: Dictionary = t["entry"]
	var td: TileData = entry["td"]
	var valid := _tile_bits(bt, ts, e, td)
	if not valid["ok"]:
		return valid
	var bits := _bits(params.get("peering"), valid["bits"], "peering")
	if not bits["ok"]:
		return bits
	var targets: Array = []
	if params.get("types") != null:
		var types := _types_list(bt, ts, params["types"])
		if not types["ok"]:
			return types
		targets = types["value"]
	var removed := 0
	for bit in bits["bits"]:
		var here: Array = targets if not targets.is_empty() else bt.tile_peering_types(td, int(bit))
		for type in here:
			if bt.remove_tile_peering_type(ts, td, int(bit), int(type)):
				removed += 1
	return _finish(open, params, {"removed": removed, "tile": _tile_out(bt, ts, e, entry)})


func _tile_peering_set(params: Dictionary) -> Dictionary:
	var e := _engine()
	if not e["ok"]:
		return e
	var bt: Node = e["bt"]
	var open := _open(params)
	if not open["ok"]:
		return open
	var ts: TileSet = open["ts"]
	var a := _atlas(ts, params)
	if not a["ok"]:
		return a
	var t := _tile(a["source"], a["id"], params)
	if not t["ok"]:
		return t
	var entry: Dictionary = t["entry"]
	var td: TileData = entry["td"]
	var valid := _tile_bits(bt, ts, e, td)
	if not valid["ok"]:
		return valid
	var raw = params.get("peering")
	if typeof(raw) != TYPE_DICTIONARY:
		return _bad(MCPDataUtil.parse_error("peering must be an object like {\"right_side\": [\"Grass\"]}"))
	# Check every direction and terrain before the tile is touched.
	var rules: Array = []
	for key in raw:
		var bits := _bits(key, valid["bits"], "peering.%s" % String(key))
		if not bits["ok"]:
			return bits
		var types := _types_list(bt, ts, raw[key])
		if not types["ok"]:
			return types
		rules.append([int(bits["bits"][0]), types["value"]])
	_clear_rules(bt, ts, td)
	for rule in rules:
		for type in rule[1]:
			bt.add_tile_peering_type(ts, td, int(rule[0]), int(type))
	return _finish(open, params, {"tile": _tile_out(bt, ts, e, entry)})


func _tile_symmetry_set(params: Dictionary) -> Dictionary:
	var e := _engine()
	if not e["ok"]:
		return e
	var bt: Node = e["bt"]
	var open := _open(params)
	if not open["ok"]:
		return open
	var ts: TileSet = open["ts"]
	var a := _atlas(ts, params)
	if not a["ok"]:
		return a
	var t := _tile(a["source"], a["id"], params)
	if not t["ok"]:
		return t
	var entry: Dictionary = t["entry"]
	var td: TileData = entry["td"]
	var wanted := _text(params, ["symmetry"]).to_lower()
	if not e["symmetries"].has(wanted):
		return _bad(MCPDataUtil.parse_error("symmetry must be one of: %s" % ", ".join(e["symmetries"].keys())))
	if int(bt.get_tile_terrain_type(td)) == -2:
		return _fail("INVALID_STATE", "the tile belongs to no terrain; give it one with better_terrain.tile_type_set first")
	if not bt.set_tile_symmetry_type(ts, td, int(e["symmetries"][wanted])):
		return _fail("INVALID_STATE", "Better Terrain refused the symmetry for this tile")
	return _finish(open, params, {"tile": _tile_out(bt, ts, e, entry)})


func _assign_blob(params: Dictionary) -> Dictionary:
	var e := _engine()
	if not e["ok"]:
		return e
	var bt: Node = e["bt"]
	var open := _open(params)
	if not open["ok"]:
		return open
	var ts: TileSet = open["ts"]
	var a := _atlas(ts, params)
	if not a["ok"]:
		return a
	var ref := _terrain_index(bt, ts, params.get("index"), "index")
	if not ref["ok"]:
		return ref
	var index := int(ref["value"])
	if index < 0:
		return _fail("INVALID_PARAMS", "decoration tiles have no place in a blob; set them one by one with better_terrain.tile_type_set")
	var kind := int(bt.get_terrain(ts, index)["type"])
	if kind == int(e["types"]["CATEGORY"]):
		return _fail("INVALID_STATE", "terrain %d is a category: it only groups terrains for matching rules and holds no tiles" % index)
	var valid := _valid_bits(bt, ts, kind)
	var r := MCPDataUtil.parse_recti(params.get("rect"))
	if not r["ok"]:
		return _bad(r)
	var rect: Rect2i = r["value"]
	if rect.size.x < 2 or rect.size.y < 2 or rect.size.x > 8 or rect.size.y > 8:
		return _bad(MCPDataUtil.parse_error("rect must cover a block of tiles of 2 to 8 cells per side (3x3 is the usual autotile)"))
	# Every tile of the block must exist before the first one is changed.
	var inside := {}
	var entries: Array = []
	for y in range(rect.position.y, rect.end.y):
		for x in range(rect.position.x, rect.end.x):
			var one := _tile(a["source"], a["id"], {"x": x, "y": y, "alt_id": params.get("alt_id", 0)})
			if not one["ok"]:
				return one
			entries.append(one["entry"])
			inside[one["entry"]["coords"]] = true
	# A rule towards every direction that points at another tile of the block:
	# the centre tile then needs all its neighbours, an edge tile the five on
	# its inner side and a corner tile the three towards the block.
	var probe := TileMapLayer.new()
	probe.tile_set = ts
	for entry in entries:
		var td: TileData = entry["td"]
		bt.set_tile_terrain_type(ts, td, index)
		_clear_rules(bt, ts, td)
		for bit in valid:
			if inside.has(probe.get_neighbor_cell(entry["coords"], bit)):
				bt.add_tile_peering_type(ts, td, int(bit), index)
	probe.free()
	var out: Array = []
	for entry in entries:
		out.append(_tile_out(bt, ts, e, entry))
	return _finish(open, params, {"index": index, "rect": {"x": rect.position.x, "y": rect.position.y, "w": rect.size.x, "h": rect.size.y}, "tiles": out})


# ---- painting ------------------------------------------------------------


func _cell_get(params: Dictionary) -> Dictionary:
	var e := _engine()
	if not e["ok"]:
		return e
	var l := _layer(params)
	if not l["ok"]:
		return l
	var layer: TileMapLayer = l["layer"]
	var c := _coords(params)
	if not c["ok"]:
		return _bad(c)
	return MCPDataUtil.ok({"cell": _cell_out(e["bt"], layer.tile_set, layer, c["value"])})


func _cells_read(params: Dictionary) -> Dictionary:
	var e := _engine()
	if not e["ok"]:
		return e
	var l := _layer(params)
	if not l["ok"]:
		return l
	var layer: TileMapLayer = l["layer"]
	var clip := false
	var rect: Rect2i
	if params.get("rect") != null:
		var r := MCPDataUtil.parse_recti(params["rect"])
		if not r["ok"]:
			return _bad(r)
		rect = r["value"]
		clip = true
	var limit := int(params.get("limit", CELL_LIMIT))
	if limit <= 0:
		return _bad(MCPDataUtil.parse_error("limit must be positive"))
	var out: Array = []
	var used := layer.get_used_cells()
	for coords in used:
		if clip and not rect.has_point(coords):
			continue
		out.append(_cell_out(e["bt"], layer.tile_set, layer, coords))
		if out.size() >= limit:
			break
	out.sort_custom(func(u, v) -> bool:
		return u["y"] < v["y"] or (u["y"] == v["y"] and u["x"] < v["x"]))
	return MCPDataUtil.ok({"cells": out, "count": out.size(), "used_cells": used.size(), "truncated": out.size() < used.size()})


func _paint(bt: Node, layer: TileMapLayer, index: int, cells: Array, update: bool) -> Dictionary:
	var ok: bool = bt.set_cells(layer, cells, index)
	if not ok:
		return _fail("INVALID_STATE", "Better Terrain could not place terrain %d on the cells" % index)
	if update and index != -1:
		bt.update_terrain_cells(layer, cells, true)
	MCPSceneUtil.mark_unsaved()
	var out: Array = []
	var empty := 0
	for c in cells:
		var entry := _cell_out(bt, layer.tile_set, layer, c)
		if entry["empty"]:
			empty += 1
		out.append(entry)
	return MCPDataUtil.ok({"index": index, "count": cells.size(), "empty": empty, "updated": update and index != -1,
		"cells": out, "used_cells": layer.get_used_cells().size()})


func _cell_set(params: Dictionary) -> Dictionary:
	var e := _engine()
	if not e["ok"]:
		return e
	var l := _layer(params)
	if not l["ok"]:
		return l
	var layer: TileMapLayer = l["layer"]
	var c := _coords(params)
	if not c["ok"]:
		return _bad(c)
	var index := _paint_index(e["bt"], layer.tile_set, params.get("index", params.get("type")), "index")
	if not index["ok"]:
		return index
	var ready := _paintable(e["bt"], layer.tile_set, int(index["value"]))
	if not ready["ok"]:
		return ready
	return _paint(e["bt"], layer, int(index["value"]), [c["value"]], bool(params.get("update", true)))


func _cells_set(params: Dictionary) -> Dictionary:
	var e := _engine()
	if not e["ok"]:
		return e
	var l := _layer(params)
	if not l["ok"]:
		return l
	var layer: TileMapLayer = l["layer"]
	var index := _paint_index(e["bt"], layer.tile_set, params.get("index", params.get("type")), "index")
	if not index["ok"]:
		return index
	var cells := _cells(params, "cells")
	if not cells["ok"]:
		return cells
	var ready := _paintable(e["bt"], layer.tile_set, int(index["value"]))
	if not ready["ok"]:
		return ready
	return _paint(e["bt"], layer, int(index["value"]), cells["cells"], bool(params.get("update", true)))


func _cells_replace(params: Dictionary) -> Dictionary:
	var e := _engine()
	if not e["ok"]:
		return e
	var bt: Node = e["bt"]
	var l := _layer(params)
	if not l["ok"]:
		return l
	var layer: TileMapLayer = l["layer"]
	var index := _terrain_index(bt, layer.tile_set, params.get("index", params.get("type")), "index")
	if not index["ok"]:
		return index
	if int(index["value"]) < 0:
		return _fail("INVALID_PARAMS", "cells_replace needs a terrain; erase cells with better_terrain.cells_set (index \"empty\")")
	var ready := _paintable(bt, layer.tile_set, int(index["value"]))
	if not ready["ok"]:
		return ready
	var cells := _cells(params, "cells")
	if not cells["ok"]:
		return cells
	var before := {}
	for c in cells["cells"]:
		before[c] = _tile_key(layer, c)
	bt.replace_cells(layer, cells["cells"], int(index["value"]))
	var changed := 0
	var out: Array = []
	for c in cells["cells"]:
		var now := _tile_key(layer, c)
		if now != String(before[c]):
			changed += 1
		out.append(_cell_out(bt, layer.tile_set, layer, c))
	MCPSceneUtil.mark_unsaved()
	return MCPDataUtil.ok({"index": int(index["value"]), "count": (cells["cells"] as Array).size(), "changed": changed, "cells": out})


func _fill(params: Dictionary) -> Dictionary:
	var e := _engine()
	if not e["ok"]:
		return e
	var bt: Node = e["bt"]
	var l := _layer(params)
	if not l["ok"]:
		return l
	var layer: TileMapLayer = l["layer"]
	var ts: TileSet = layer.tile_set
	var start := _coords(params)
	if not start["ok"]:
		return _bad(start)
	var index := _paint_index(bt, ts, params.get("index", params.get("type")), "index")
	if not index["ok"]:
		return index
	var ready := _paintable(bt, ts, int(index["value"]))
	if not ready["ok"]:
		return ready
	var max_cells := int(params.get("max_cells", FILL_LIMIT))
	if max_cells <= 0 or max_cells > 200000:
		return _bad(MCPDataUtil.parse_error("max_cells must be between 1 and 200000"))
	var target := int(bt.get_cell(layer, start["value"]))
	if target == int(index["value"]):
		return MCPDataUtil.ok({"filled": 0, "index": target, "note": "the cell already holds that terrain"})
	# Flood fill over the cells that are neighbours for this tile shape and
	# hold the same terrain as the start cell.
	var adjacent: Array = bt.data.cells_adjacent_for_fill(ts)
	var stack: Array = [start["value"]]
	var seen := {start["value"]: true}
	var filled: Array = []
	while not stack.is_empty() and filled.size() < max_cells:
		var cell: Vector2i = stack.pop_back()
		if int(bt.get_cell(layer, cell)) != target:
			continue
		filled.append(cell)
		for bit in adjacent:
			var next: Vector2i = layer.get_neighbor_cell(cell, bit)
			if not seen.has(next) and int(bt.get_cell(layer, next)) == target:
				seen[next] = true
				stack.append(next)
	var result := _paint(bt, layer, int(index["value"]), filled, bool(params.get("update", true)))
	result["from"] = target
	result["truncated"] = not stack.is_empty() or filled.size() >= max_cells
	return result


func _update(params: Dictionary) -> Dictionary:
	var e := _engine()
	if not e["ok"]:
		return e
	var bt: Node = e["bt"]
	var l := _layer(params)
	if not l["ok"]:
		return l
	var layer: TileMapLayer = l["layer"]
	if params.get("cells") != null or params.get("rect") != null:
		var cells := _cells(params, "cells")
		if not cells["ok"]:
			return cells
		bt.update_terrain_cells(layer, cells["cells"], true)
		MCPSceneUtil.mark_unsaved()
		return MCPDataUtil.ok({"cells": (cells["cells"] as Array).size(), "area": "cells"})
	var used := layer.get_used_rect()
	if used.size.x <= 0 or used.size.y <= 0:
		return MCPDataUtil.ok({"cells": 0, "area": "layer", "note": "the layer has no used cells"})
	bt.update_terrain_area(layer, used, true)
	MCPSceneUtil.mark_unsaved()
	return MCPDataUtil.ok({"cells": used.size.x * used.size.y, "area": "layer", "rect": {"x": used.position.x, "y": used.position.y, "w": used.size.x, "h": used.size.y}})


# ---- files ---------------------------------------------------------------


func _save(params: Dictionary) -> Dictionary:
	var path := _text(params, ["path", "tileset_path"])
	if not (MCPDataUtil.valid_res_path(path) and (path.ends_with(".tres") or path.ends_with(".res"))):
		return _bad(MCPDataUtil.parse_error("path must be a res:// path ending in .tres or .res"))
	if not ResourceLoader.exists(path):
		return _fail("NOT_FOUND", "TileSet not found: %s" % path)
	var res = load(path)
	if not (res is TileSet):
		return _fail("INVALID_PARAMS", "not a TileSet: %s" % path)
	var err := ResourceSaver.save(res, path)
	if err != OK:
		return _fail("SAVE_FAILED", "save failed (code %d)" % err)
	return MCPDataUtil.ok({"path": path, "saved": true})
