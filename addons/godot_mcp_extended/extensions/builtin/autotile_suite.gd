@tool
class_name MCPAutotileSuite
extends MCPExtension
## Autotiling with Godot's own terrain sets: the terrains a TileSet defines,
## the tiles that stand for them and how each tile connects to its neighbours
## (peering bits), plus terrain painting on the TileMapLayer nodes of the open
## scene. Plain tile drawing lives in the "tilemap" group, TileSet editing in
## "tileset" and the Better Terrain plugin in "better_terrain".
## All tools live in the "autotile" on-demand group.
##
## Tools that edit pass "path" (a .tres/.res TileSet); tools that paint pass
## "node" (a TileMapLayer of the open scene) and mark the scene unsaved.

const GROUP := "autotile"
const GROUP_DESC := "Autotiling with terrain sets: terrain sets and terrains, the tiles assigned to them, their peering bits and terrain painting on layers"
const GROUP_KW := ["autotile", "terrain", "terrain set", "peering", "connect", "path"]
const CELL_LIMIT := 5000
## Peering directions of a tile (TileSet.CellNeighbor values 0-15).
const BITS := 16

const SET := {"type": "integer", "description": "index of the terrain set (autotile.read lists them)"}
const TERRAIN := {"type": "integer", "description": "index of a terrain inside the terrain set"}
const PATH := {"type": "string", "description": "TileSet resource path (res://...tres or .res)"}
const NODE := {"type": "string", "description": "TileMapLayer path relative to the root of the open scene"}
const TILE := {"source_id": {"type": "integer", "description": "atlas source id in the TileSet"},
	"x": {"type": "integer", "description": "tile column in the atlas source"}, "y": {"type": "integer", "description": "tile row in the atlas source"},
	"alt_id": {"type": "integer", "default": 0, "description": "alternative tile id (0 = the base tile)"}}
const PEERING := {"type": "object", "description": "peering bits to set: {\"right_side\": 0, \"bottom_side\": 0, \"top_left_corner\": null}; a terrain index connects in that direction, null clears the bit"}


func register(registry: MCPToolRegistry, _server: Node) -> void:
	var g := func(desc: String) -> MCPToolOptions:
		return MCPToolOptions.new().with_description(desc).with_group(GROUP, GROUP_DESC, GROUP_KW)
	var live := func(desc: String) -> MCPToolOptions:
		return g.call(desc + " Works on the scene open in the editor and marks it unsaved.")
	var tile_props := {"path": PATH, "source_id": TILE["source_id"], "x": TILE["x"], "y": TILE["y"], "alt_id": TILE["alt_id"]}
	var tile_req := ["path", "source_id", "x", "y"]

	# -- reading --
	registry.add("autotile.read", _read, g.call("Read the terrain sets of a TileSet (path) or of a layer's TileSet (node): mode, valid peering directions, terrains with name and color, and every tile assigned to a terrain with its peering bits.").mark_read_only()
		.with_schema({"type": "object", "properties": {"path": PATH, "node": NODE}}))
	registry.add("autotile.tiles_list", _tiles_list, g.call("List the tiles assigned to a terrain (optionally of one terrain set or one terrain) with their peering bits.").mark_read_only()
		.with_schema({"type": "object", "properties": {"path": PATH, "terrain_set": SET, "terrain": TERRAIN}, "required": ["path"]}))
	registry.add("autotile.tile_get", _tile_get, g.call("Read the terrain assignment of one tile: its terrain set, terrain and peering bits.").mark_read_only()
		.with_schema({"type": "object", "properties": tile_props, "required": tile_req}))

	# -- terrain sets and terrains --
	registry.add("autotile.set_add", _set_add, g.call("Add a terrain set to a TileSet; returns its index. terrains: [\"Grass\", \"Dirt\"] creates the terrains in the same call.")
		.with_schema({"type": "object", "properties": {"path": PATH, "mode": {"type": "string", "description": "match_corners_and_sides (default), match_sides or match_corners"},
			"terrains": {"type": "array", "items": {"type": "string"}}, "save": {"type": "boolean", "default": true}}, "required": ["path"]}))
	registry.add("autotile.set_update", _set_update, g.call("Change a terrain set: its matching mode and/or its position.")
		.with_schema({"type": "object", "properties": {"path": PATH, "terrain_set": SET, "mode": {"type": "string"},
			"move_to": {"type": "integer", "description": "new index of the set"}}, "required": ["path", "terrain_set"]}))
	registry.add("autotile.set_remove", _set_remove, g.call("Remove a terrain set; the tiles assigned to it lose their assignment.")
		.mark_destructive().with_schema({"type": "object", "properties": {"path": PATH, "terrain_set": SET}, "required": ["path", "terrain_set"]}))
	registry.add("autotile.terrain_add", _terrain_add, g.call("Add a terrain (name, color) to a terrain set; returns its index.")
		.with_schema({"type": "object", "properties": {"path": PATH, "terrain_set": SET, "name": {"type": "string"},
			"color": {"type": "string", "description": "#rrggbb or a color name"}, "move_to": {"type": "integer"}}, "required": ["path", "terrain_set", "name"]}))
	registry.add("autotile.terrain_update", _terrain_update, g.call("Rename a terrain, change its color or move it to another index.")
		.with_schema({"type": "object", "properties": {"path": PATH, "terrain_set": SET, "terrain": TERRAIN, "name": {"type": "string"},
			"color": {"type": "string"}, "move_to": {"type": "integer"}}, "required": ["path", "terrain_set", "terrain"]}))
	registry.add("autotile.terrain_remove", _terrain_remove, g.call("Remove a terrain from a terrain set; the peering bits that pointed to it are cleared.")
		.mark_destructive().with_schema({"type": "object", "properties": {"path": PATH, "terrain_set": SET, "terrain": TERRAIN}, "required": ["path", "terrain_set", "terrain"]}))

	# -- tiles --
	registry.add("autotile.tile_assign", _tile_assign, g.call("Assign a tile to a terrain (and optionally set its peering bits). Changing the terrain set of a tile resets its peering bits.")
		.with_schema({"type": "object", "properties": {"path": PATH, "source_id": TILE["source_id"], "x": TILE["x"], "y": TILE["y"], "alt_id": TILE["alt_id"],
			"terrain_set": SET, "terrain": TERRAIN, "peering": PEERING, "save": {"type": "boolean", "default": true}}, "required": tile_req + ["terrain_set", "terrain"]}))
	registry.add("autotile.tile_peering_set", _tile_peering_set, g.call("Set or clear some peering bits of a tile that is already assigned to a terrain.")
		.with_schema({"type": "object", "properties": {"path": PATH, "source_id": TILE["source_id"], "x": TILE["x"], "y": TILE["y"], "alt_id": TILE["alt_id"],
			"peering": PEERING}, "required": tile_req + ["peering"]}))
	registry.add("autotile.tile_unassign", _tile_unassign, g.call("Remove a tile from its terrain (clears terrain set, terrain and peering bits).")
		.with_schema({"type": "object", "properties": tile_props, "required": tile_req}))
	registry.add("autotile.assign_blob", _assign_blob, g.call("Assign a 2x2 or 3x3 block of tiles to one terrain with the standard peering of a blob autotile (corners, edges, centre), so set_cells_terrain_connect can pick the right tile. rect = {x, y, w, h} is the block in atlas cells.")
		.with_schema({"type": "object", "properties": {"path": PATH, "source_id": TILE["source_id"], "alt_id": TILE["alt_id"],
			"rect": {"type": "object", "properties": {"x": {"type": "integer"}, "y": {"type": "integer"}, "w": {"type": "integer"}, "h": {"type": "integer"}}, "required": ["x", "y", "w", "h"]},
			"terrain_set": SET, "terrain": TERRAIN, "save": {"type": "boolean", "default": true}}, "required": ["path", "source_id", "rect", "terrain_set", "terrain"]}))

	# -- painting --
	registry.add("autotile.paint_connect", _paint_connect, live.call("Paint cells with a terrain: Godot picks the assigned tile whose peering bits fit the painted cells and their surroundings. cells = [[x, y], ...].")
		.with_schema({"type": "object", "properties": {"node": NODE, "terrain_set": SET, "terrain": TERRAIN,
			"cells": {"type": "array"}, "ignore_empty_terrains": {"type": "boolean", "default": true}}, "required": ["node", "terrain_set", "terrain", "cells"]}))
	registry.add("autotile.paint_path", _paint_path, live.call("Paint a path of neighbouring cells with a terrain (each cell connects to the previous and the next one). path = [[x, y], ...].")
		.with_schema({"type": "object", "properties": {"node": NODE, "terrain_set": SET, "terrain": TERRAIN,
			"path": {"type": "array"}, "ignore_empty_terrains": {"type": "boolean", "default": true}}, "required": ["node", "terrain_set", "terrain", "path"]}))
	registry.add("autotile.paint_rect", _paint_rect, live.call("Paint every cell of a rectangle with a terrain, as one connected area. rect = {x, y, w, h}.")
		.with_schema({"type": "object", "properties": {"node": NODE, "terrain_set": SET, "terrain": TERRAIN,
			"rect": {"type": "object", "properties": {"x": {"type": "integer"}, "y": {"type": "integer"}, "w": {"type": "integer"}, "h": {"type": "integer"}}, "required": ["x", "y", "w", "h"]}}, "required": ["node", "terrain_set", "terrain", "rect"]}))
	registry.add("autotile.cell_get", _cell_get, live.call("Read one cell of a layer: the tile it holds and the terrain that tile stands for.").mark_read_only()
		.with_schema({"type": "object", "properties": {"node": NODE, "x": {"type": "integer"}, "y": {"type": "integer"}, "coords": {"type": "array", "items": {"type": "integer"}}}, "required": ["node"]}))
	registry.add("autotile.cells_read", _cells_read, live.call("List the used cells of a layer with the terrain each one shows (optionally inside a rect).").mark_read_only()
		.with_schema({"type": "object", "properties": {"node": NODE, "rect": {"type": "object"}, "limit": {"type": "integer", "default": CELL_LIMIT}}, "required": ["node"]}))


# ---- helpers -------------------------------------------------------------

func _fail(code: String, msg: String) -> Dictionary:
	return MCPSceneUtil.fail(code, msg)


func _bad(r: Dictionary) -> Dictionary:
	return _fail("INVALID_PARAMS", String(r["error"]))


## The TileSet file named by params["path"].
func _open(params: Dictionary) -> Dictionary:
	var path := String(params.get("path", "")).strip_edges()
	if not (MCPDataUtil.valid_res_path(path) and (path.ends_with(".tres") or path.ends_with(".res"))):
		return _bad(MCPDataUtil.parse_error("path must be a res:// path ending in .tres or .res"))
	if not ResourceLoader.exists(path):
		return _fail("NOT_FOUND", "TileSet not found: %s" % path)
	var res = load(path)
	if not (res is TileSet):
		return _fail("INVALID_PARAMS", "not a TileSet: %s" % path)
	return {"ok": true, "path": path, "ts": res as TileSet}


func _finish(ts: TileSet, path: String, params: Dictionary, data: Dictionary) -> Dictionary:
	_normalize(ts)
	var save := bool(params.get("save", true))
	data["saved"] = save
	if save:
		var err := ResourceSaver.save(ts, path)
		if err != OK:
			data["success"] = false
			data["code"] = "SAVE_FAILED"
			data["error"] = "save failed (code %d); the change is only in memory" % err
			return data
	return MCPDataUtil.ok(data)


## After the engine removes a terrain set some tiles keep a terrain index
## without a terrain set; the file would then log an error on every load.
func _normalize(ts: TileSet) -> void:
	for i in ts.get_source_count():
		var src = ts.get_source(ts.get_source_id(i))
		if not (src is TileSetAtlasSource):
			continue
		var atlas := src as TileSetAtlasSource
		for t in atlas.get_tiles_count():
			var coords := atlas.get_tile_id(t)
			for a in atlas.get_alternative_tiles_count(coords):
				var td := atlas.get_tile_data(coords, atlas.get_alternative_tile_id(coords, a))
				if td.terrain_set < 0 or td.terrain_set >= ts.get_terrain_sets_count():
					if td.terrain != -1:
						td.terrain = -1
					td.terrain_set = -1
				elif td.terrain >= ts.get_terrains_count(td.terrain_set):
					td.terrain = -1


## Atlas source of a TileSet: {"ok": true, "source": TileSetAtlasSource, "id": int}.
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


## TileData of one tile: {"ok", "tile", "coords", "alt"}.
func _tile(source: TileSetAtlasSource, params: Dictionary) -> Dictionary:
	var x_ok := MCPDataUtil._is_num(params.get("x")) and MCPDataUtil._is_num(params.get("y"))
	if not x_ok:
		return _bad(MCPDataUtil.parse_error("pass the tile position with x and y (atlas cells)"))
	var coords := Vector2i(int(params["x"]), int(params["y"]))
	if not source.has_tile(coords):
		var base := source.get_tile_at_coords(coords)
		if base != coords and source.has_tile(base):
			return _fail("NOT_FOUND", "(%d, %d) belongs to the %dx%d tile at (%d, %d); address a tile by its top-left cell" % [
				coords.x, coords.y, source.get_tile_size_in_atlas(base).x, source.get_tile_size_in_atlas(base).y, base.x, base.y])
		return _fail("NOT_FOUND", "no tile at (%d, %d) in source %d (tileset.tiles_list, tileset.tile_create)" % [coords.x, coords.y, source.get_source_id()])
	var alt := int(params.get("alt_id", 0))
	if not source.has_alternative_tile(coords, alt):
		return _fail("NOT_FOUND", "tile (%d, %d) has no alternative with id %d" % [coords.x, coords.y, alt])
	return {"ok": true, "tile": source.get_tile_data(coords, alt), "coords": coords, "alt": alt}


## A terrain of a terrain set of a TileSet: {"ok", "set", "terrain"}.
func _terrain_ref(ts: TileSet, params: Dictionary) -> Dictionary:
	if not MCPDataUtil._is_num(params.get("terrain_set")):
		return _bad(MCPDataUtil.parse_error("terrain_set must be the index of a terrain set"))
	var tset := int(params["terrain_set"])
	if tset < 0 or tset >= ts.get_terrain_sets_count():
		return _fail("NOT_FOUND", "the TileSet has no terrain set with index %d (autotile.read lists them)" % tset)
	if not MCPDataUtil._is_num(params.get("terrain")):
		return _bad(MCPDataUtil.parse_error("terrain must be the index of a terrain inside the terrain set"))
	var terrain := int(params["terrain"])
	if terrain < 0 or terrain >= ts.get_terrains_count(tset):
		return _fail("NOT_FOUND", "terrain set %d has no terrain with index %d (autotile.read lists them)" % [tset, terrain])
	return {"ok": true, "set": tset, "terrain": terrain}


func _set_ref(ts: TileSet, params: Dictionary) -> Dictionary:
	if not MCPDataUtil._is_num(params.get("terrain_set")):
		return _bad(MCPDataUtil.parse_error("terrain_set must be the index of a terrain set"))
	var tset := int(params["terrain_set"])
	if tset < 0 or tset >= ts.get_terrain_sets_count():
		return _fail("NOT_FOUND", "the TileSet has no terrain set with index %d (autotile.read lists them)" % tset)
	return {"ok": true, "set": tset}


## Names of the peering directions a terrain set uses (they depend on the
## matching mode and on the tile shape).
func _valid_peering(ts: TileSet, tset: int) -> Array:
	if tset < 0 or tset >= ts.get_terrain_sets_count():
		return []
	return MCPDataUtil.valid_peering_names(ts.tile_shape, ts.tile_offset_axis, ts.get_terrain_set_mode(tset))


func _mode_name(mode: int) -> String:
	for key in MCPDataUtil.TERRAIN_MODES:
		if int(MCPDataUtil.TERRAIN_MODES[key]) == mode:
			return String(key)
	return str(mode)


## Shape of a tile for the answer: position, terrain and the bits that are set.
func _tile_out(ts: TileSet, sid: int, coords: Vector2i, alt: int, td: TileData) -> Dictionary:
	var peering := {}
	if td.terrain_set >= 0:
		var valid := _valid_peering(ts, td.terrain_set)
		for bit in BITS:
			if valid.has(MCPDataUtil.peering_name(bit)):
				var terrain := td.get_terrain_peering_bit(bit)
				if terrain >= 0:
					peering[MCPDataUtil.peering_name(bit)] = terrain
	return {"source_id": sid, "atlas_x": coords.x, "atlas_y": coords.y, "alternative": alt,
		"terrain_set": td.terrain_set, "terrain": td.terrain, "peering": peering}


## Every tile assigned to a terrain: Array of {sid, coords, alt, td}.
func _assigned_tiles(ts: TileSet) -> Array:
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
				if td != null and td.terrain_set >= 0 and td.terrain >= 0:
					out.append({"sid": sid, "coords": coords, "alt": alt, "td": td})
	return out


func _describe(ts: TileSet) -> Dictionary:
	var sets: Array = []
	for i in ts.get_terrain_sets_count():
		var terrains: Array = []
		for j in ts.get_terrains_count(i):
			terrains.append({"index": j, "name": ts.get_terrain_name(i, j),
				"color": "#" + ts.get_terrain_color(i, j).to_html(false)})
		sets.append({"index": i, "mode": _mode_name(ts.get_terrain_set_mode(i)),
			"valid_peering": _valid_peering(ts, i), "terrains": terrains, "tiles": []})
	for entry in _assigned_tiles(ts):
		if int(entry["td"].terrain_set) < sets.size():
			(sets[int(entry["td"].terrain_set)]["tiles"] as Array).append(
				_tile_out(ts, entry["sid"], entry["coords"], entry["alt"], entry["td"]))
	for s in sets:
		s["tile_count"] = (s["tiles"] as Array).size()
	return {"terrain_sets": sets, "terrain_set_count": sets.size()}


## Check the peering bits given as {"right_side": terrain index or null}
## against a terrain set: {"ok": true, "bits": [[bit, terrain], ...]} (-1
## clears a bit).
func _parse_peering(ts: TileSet, tset: int, raw) -> Dictionary:
	var bits: Array = []
	if raw == null:
		return {"ok": true, "bits": bits}
	if typeof(raw) != TYPE_DICTIONARY:
		return _bad(MCPDataUtil.parse_error("peering must be an object like {\"right_side\": 0, \"bottom_side\": null}"))
	var valid := _valid_peering(ts, tset)
	var count := ts.get_terrains_count(tset)
	for key in raw:
		var bit := MCPDataUtil.peering_bit(key)
		if bit < 0:
			return _bad(MCPDataUtil.parse_error("unknown peering direction \"%s\" (use: %s)" % [String(key), ", ".join(MCPDataUtil.PEERING_NAMES)]))
		if not valid.has(MCPDataUtil.peering_name(bit)):
			return _bad(MCPDataUtil.parse_error("peering direction \"%s\" is not valid for this terrain set; valid ones: %s" % [String(key), ", ".join(valid)]))
		var value = raw[key]
		var terrain := -1
		if value != null:
			if not MCPDataUtil._is_num(value) or int(value) < -1:
				return _bad(MCPDataUtil.parse_error("peering.%s must be a terrain index or null to clear it" % key))
			terrain = int(value)
		if terrain >= count:
			return _fail("NOT_FOUND", "terrain set %d has no terrain with index %d" % [tset, terrain])
		bits.append([bit, terrain])
	return {"ok": true, "bits": bits}


## Store bits that _parse_peering accepted.
func _apply_peering(td: TileData, bits: Array) -> void:
	for entry in bits:
		td.set_terrain_peering_bit(int(entry[0]), int(entry[1]))


## Clear every peering bit of a tile (for the directions its set uses).
func _clear_peering(ts: TileSet, td: TileData) -> void:
	var valid := _valid_peering(ts, td.terrain_set)
	for bit in BITS:
		if valid.has(MCPDataUtil.peering_name(bit)):
			td.set_terrain_peering_bit(bit, -1)


func _shape_name(shape: int) -> String:
	for key in MCPDataUtil.TILE_SHAPES:
		if int(MCPDataUtil.TILE_SHAPES[key]) == shape:
			return String(key)
	return str(shape)


## mode / move_to arguments shared by the set and terrain update tools.
func _move_to(params: Dictionary, count: int, what: String, key := "move_to") -> Dictionary:
	if not params.has(key):
		return {"ok": true, "value": -1}
	if not MCPDataUtil._is_num(params[key]):
		return _bad(MCPDataUtil.parse_error("%s must be an integer index" % key))
	var to := int(params[key])
	if to < 0 or to >= count:
		return _fail("NOT_FOUND", "%s has no index %d (it holds %d)" % [what, to, count])
	return {"ok": true, "value": to}


func _color_out(c: Color) -> String:
	return "#" + c.to_html(false)


func _color_in(params: Dictionary, key: String) -> Dictionary:
	if not params.has(key) or params[key] == null:
		return {"ok": true, "has": false}
	var c := MCPDataUtil.parse_color(params[key])
	if not c["ok"]:
		return _bad(c)
	return {"ok": true, "has": true, "value": c["value"]}


func _name_in(params: Dictionary, key: String) -> Dictionary:
	if not params.has(key) or params[key] == null:
		return {"ok": true, "has": false}
	if typeof(params[key]) != TYPE_STRING:
		return _bad(MCPDataUtil.parse_error("%s must be a string" % key))
	var text := String(params[key]).strip_edges()
	if text.is_empty():
		return _bad(MCPDataUtil.parse_error("%s cannot be empty" % key))
	return {"ok": true, "has": true, "value": text}


# ---- reading -------------------------------------------------------------

func _read(params: Dictionary) -> Dictionary:
	var ts: TileSet
	var out := {}
	if params.has("node"):
		var l := MCPSceneUtil.find_typed(String(params.get("node", "")), "TileMapLayer", "TileMapLayer")
		if not l["ok"]:
			return l
		var layer: TileMapLayer = l["node"]
		ts = layer.tile_set
		out["node"] = MCPSceneUtil.relative(layer)
		if ts == null:
			return _fail("INVALID_STATE", "the layer has no TileSet: assign one with tilemap.layer_update (tile_set)")
		out["path"] = ts.resource_path
	elif params.has("path"):
		var open := _open(params)
		if not open["ok"]:
			return open
		ts = open["ts"]
		out["path"] = open["path"]
	else:
		return _bad(MCPDataUtil.parse_error("pass path (a TileSet file) or node (a TileMapLayer of the open scene)"))
	out.merge(_describe(ts))
	return MCPDataUtil.ok(out)


func _tiles_list(params: Dictionary) -> Dictionary:
	var open := _open(params)
	if not open["ok"]:
		return open
	var ts: TileSet = open["ts"]
	var want_set := int(params.get("terrain_set", -1))
	var want_terrain := int(params.get("terrain", -1))
	if params.has("terrain_set") and not MCPDataUtil._is_num(params["terrain_set"]):
		return _bad(MCPDataUtil.parse_error("terrain_set must be an integer index"))
	if params.has("terrain") and not MCPDataUtil._is_num(params["terrain"]):
		return _bad(MCPDataUtil.parse_error("terrain must be an integer index"))
	var tiles: Array = []
	for entry in _assigned_tiles(ts):
		var td: TileData = entry["td"]
		if params.has("terrain_set") and td.terrain_set != want_set:
			continue
		if params.has("terrain") and td.terrain != want_terrain:
			continue
		tiles.append(_tile_out(ts, entry["sid"], entry["coords"], entry["alt"], td))
	return MCPDataUtil.ok({"tiles": tiles, "count": tiles.size()})


func _tile_get(params: Dictionary) -> Dictionary:
	var open := _open(params)
	if not open["ok"]:
		return open
	var ts: TileSet = open["ts"]
	var a := _atlas(ts, params)
	if not a["ok"]:
		return a
	var t := _tile(a["source"], params)
	if not t["ok"]:
		return t
	return MCPDataUtil.ok({"tile": _tile_out(ts, a["id"], t["coords"], t["alt"], t["tile"]),
		"valid_peering": _valid_peering(ts, (t["tile"] as TileData).terrain_set)})


# ---- terrain sets and terrains -------------------------------------------

func _set_add(params: Dictionary) -> Dictionary:
	var open := _open(params)
	if not open["ok"]:
		return open
	var ts: TileSet = open["ts"]
	var mode := int(TileSet.TERRAIN_MODE_MATCH_CORNERS_AND_SIDES)
	if params.has("mode"):
		var m := MCPDataUtil.parse_enum(MCPDataUtil.TERRAIN_MODES, params["mode"], "mode")
		if not m["ok"]:
			return _bad(m)
		mode = int(m["value"])
	var position := -1
	var pos := _move_to(params, ts.get_terrain_sets_count(), "the terrain sets of this TileSet", "position")
	if not pos["ok"]:
		return pos
	position = int(pos["value"])
	var names: Array = []
	if params.has("terrains"):
		if typeof(params["terrains"]) != TYPE_ARRAY:
			return _bad(MCPDataUtil.parse_error("terrains must be an array of names"))
		for n in params["terrains"]:
			var nm := _name_in({"n": n}, "n")
			if not nm["ok"]:
				return nm
			names.append(nm["value"])
	ts.add_terrain_set(position)
	var index := position if position >= 0 else ts.get_terrain_sets_count() - 1
	ts.set_terrain_set_mode(index, mode)
	for n in names:
		ts.add_terrain(index, -1)
		ts.set_terrain_name(index, ts.get_terrains_count(index) - 1, n)
	var data := {"terrain_set": index, "mode": _mode_name(mode), "terrains": ts.get_terrains_count(index), "valid_peering": _valid_peering(ts, index)}
	return _finish(ts, open["path"], params, data)


func _set_update(params: Dictionary) -> Dictionary:
	var open := _open(params)
	if not open["ok"]:
		return open
	var ts: TileSet = open["ts"]
	var s := _set_ref(ts, params)
	if not s["ok"]:
		return s
	var tset := int(s["set"])
	var data := {}
	if params.has("mode"):
		var m := MCPDataUtil.parse_enum(MCPDataUtil.TERRAIN_MODES, params["mode"], "mode")
		if not m["ok"]:
			return _bad(m)
		ts.set_terrain_set_mode(tset, int(m["value"]))
		data["mode"] = _mode_name(ts.get_terrain_set_mode(tset))
		data["valid_peering"] = _valid_peering(ts, tset)
	if params.has("move_to"):
		var to := _move_to(params, ts.get_terrain_sets_count(), "the terrain sets of this TileSet")
		if not to["ok"]:
			return to
		# The engine inserts at the target and removes the old slot afterwards,
		# so a move towards the end would stop one slot short.
		ts.move_terrain_set(tset, int(to["value"]) + (1 if int(to["value"]) > tset else 0))
		data["moved_to"] = int(to["value"])
	if data.is_empty():
		return _bad(MCPDataUtil.parse_error("pass mode and/or move_to"))
	return _finish(ts, open["path"], params, data)


func _set_remove(params: Dictionary) -> Dictionary:
	var open := _open(params)
	if not open["ok"]:
		return open
	var ts: TileSet = open["ts"]
	var s := _set_ref(ts, params)
	if not s["ok"]:
		return s
	var tset := int(s["set"])
	var lost := 0
	for entry in _assigned_tiles(ts):
		if int(entry["td"].terrain_set) == tset:
			lost += 1
	ts.remove_terrain_set(tset)
	return _finish(ts, open["path"], params, {"removed": tset, "tiles_unassigned": lost, "terrain_set_count": ts.get_terrain_sets_count()})


func _terrain_add(params: Dictionary) -> Dictionary:
	var open := _open(params)
	if not open["ok"]:
		return open
	var ts: TileSet = open["ts"]
	var s := _set_ref(ts, params)
	if not s["ok"]:
		return s
	var tset := int(s["set"])
	var nm := _name_in(params, "name")
	if not nm["ok"]:
		return nm
	if not nm["has"]:
		return _bad(MCPDataUtil.parse_error("name is required"))
	var pos := _move_to(params, ts.get_terrains_count(tset), "the terrains of this set", "position")
	if not pos["ok"]:
		return pos
	var col := _color_in(params, "color")
	if not col["ok"]:
		return col
	var position := int(pos["value"])
	ts.add_terrain(tset, position)
	var index := position if position >= 0 else ts.get_terrains_count(tset) - 1
	ts.set_terrain_name(tset, index, nm["value"])
	if col["has"]:
		ts.set_terrain_color(tset, index, col["value"])
	return _finish(ts, open["path"], params, {"terrain_set": tset, "terrain": index, "name": nm["value"],
		"color": _color_out(ts.get_terrain_color(tset, index)), "terrains": ts.get_terrains_count(tset)})


func _terrain_update(params: Dictionary) -> Dictionary:
	var open := _open(params)
	if not open["ok"]:
		return open
	var ts: TileSet = open["ts"]
	var r := _terrain_ref(ts, params)
	if not r["ok"]:
		return r
	var tset := int(r["set"])
	var terrain := int(r["terrain"])
	var data := {}
	var nm := _name_in(params, "name")
	if not nm["ok"]:
		return nm
	if nm["has"]:
		ts.set_terrain_name(tset, terrain, nm["value"])
		data["name"] = nm["value"]
	var col := _color_in(params, "color")
	if not col["ok"]:
		return col
	if col["has"]:
		ts.set_terrain_color(tset, terrain, col["value"])
		data["color"] = _color_out(col["value"])
	if params.has("move_to"):
		var to := _move_to(params, ts.get_terrains_count(tset), "the terrains of this set")
		if not to["ok"]:
			return to
		ts.move_terrain(tset, terrain, int(to["value"]) + (1 if int(to["value"]) > terrain else 0))
		data["moved_to"] = int(to["value"])
	if data.is_empty():
		return _bad(MCPDataUtil.parse_error("pass name, color and/or move_to"))
	return _finish(ts, open["path"], params, data)


func _terrain_remove(params: Dictionary) -> Dictionary:
	var open := _open(params)
	if not open["ok"]:
		return open
	var ts: TileSet = open["ts"]
	var r := _terrain_ref(ts, params)
	if not r["ok"]:
		return r
	var tset := int(r["set"])
	var terrain := int(r["terrain"])
	var name := ts.get_terrain_name(tset, terrain)
	ts.remove_terrain(tset, terrain)
	return _finish(ts, open["path"], params, {"removed": name, "terrain_set": tset, "terrains": ts.get_terrains_count(tset)})


# ---- tiles ---------------------------------------------------------------

func _tile_assign(params: Dictionary) -> Dictionary:
	var open := _open(params)
	if not open["ok"]:
		return open
	var ts: TileSet = open["ts"]
	var a := _atlas(ts, params)
	if not a["ok"]:
		return a
	var t := _tile(a["source"], params)
	if not t["ok"]:
		return t
	var r := _terrain_ref(ts, params)
	if not r["ok"]:
		return r
	var td: TileData = t["tile"]
	var tset := int(r["set"])
	var terrain := int(r["terrain"])
	# Check the bits against the target set before the tile is touched.
	var parsed := _parse_peering(ts, tset, params.get("peering"))
	if not parsed["ok"]:
		return parsed
	td.terrain_set = tset
	td.terrain = terrain
	_apply_peering(td, parsed["bits"])
	return _finish(ts, open["path"], params, {"tile": _tile_out(ts, a["id"], t["coords"], t["alt"], td)})


func _tile_peering_set(params: Dictionary) -> Dictionary:
	var open := _open(params)
	if not open["ok"]:
		return open
	var ts: TileSet = open["ts"]
	var a := _atlas(ts, params)
	if not a["ok"]:
		return a
	var t := _tile(a["source"], params)
	if not t["ok"]:
		return t
	var td: TileData = t["tile"]
	if td.terrain_set < 0:
		return _fail("INVALID_STATE", "the tile is not assigned to a terrain set; use autotile.tile_assign first")
	var parsed := _parse_peering(ts, td.terrain_set, params.get("peering"))
	if not parsed["ok"]:
		return parsed
	_apply_peering(td, parsed["bits"])
	return _finish(ts, open["path"], params, {"tile": _tile_out(ts, a["id"], t["coords"], t["alt"], td)})


func _tile_unassign(params: Dictionary) -> Dictionary:
	var open := _open(params)
	if not open["ok"]:
		return open
	var ts: TileSet = open["ts"]
	var a := _atlas(ts, params)
	if not a["ok"]:
		return a
	var t := _tile(a["source"], params)
	if not t["ok"]:
		return t
	var td: TileData = t["tile"]
	if td.terrain_set < 0:
		return _fail("INVALID_STATE", "the tile is not assigned to any terrain")
	var was := "%s / %s" % [_mode_name(ts.get_terrain_set_mode(td.terrain_set)), ts.get_terrain_name(td.terrain_set, maxi(td.terrain, 0))]
	td.terrain = -1
	td.terrain_set = -1
	return _finish(ts, open["path"], params, {"unassigned": was, "tile": _tile_out(ts, a["id"], t["coords"], t["alt"], td)})


func _assign_blob(params: Dictionary) -> Dictionary:
	var open := _open(params)
	if not open["ok"]:
		return open
	var ts: TileSet = open["ts"]
	if ts.tile_shape != TileSet.TILE_SHAPE_SQUARE:
		return _fail("INVALID_STATE", "assign_blob only knows the peering of square tiles; this TileSet uses %s (assign tiles one by one with autotile.tile_assign)" % _shape_name(ts.tile_shape))
	var a := _atlas(ts, params)
	if not a["ok"]:
		return a
	var r := _terrain_ref(ts, params)
	if not r["ok"]:
		return r
	var tset := int(r["set"])
	var terrain := int(r["terrain"])
	var valid := _valid_peering(ts, tset)
	if not valid.has("right_side"):
		return _fail("INVALID_STATE", "assign_blob needs side peering bits; terrain set %d only matches %s" % [tset, _mode_name(ts.get_terrain_set_mode(tset))])
	var size := _blob_size(params)
	if not size["ok"]:
		return size
	var w := int(size["w"])
	var h := int(size["h"])
	var origin := Vector2i(int(size["x"]), int(size["y"]))
	var atlas := a["source"] as TileSetAtlasSource
	var alt := int(params.get("alt_id", 0))
	var corners := valid.has("bottom_right_corner")
	# Every tile of the block must exist before the first one is changed.
	for y in h:
		for x in w:
			var coords := origin + Vector2i(x, y)
			if not atlas.has_tile(coords):
				return _fail("NOT_FOUND", "no tile at (%d, %d) in source %d; the block must hold existing tiles (tileset.tile_create)" % [coords.x, coords.y, a["id"]])
			if not atlas.has_alternative_tile(coords, alt):
				return _fail("NOT_FOUND", "tile (%d, %d) has no alternative with id %d" % [coords.x, coords.y, alt])
	var tiles: Array = []
	for y in h:
		for x in w:
			var coords := origin + Vector2i(x, y)
			var td := atlas.get_tile_data(coords, alt)
			var had_set: int = td.terrain_set
			td.terrain_set = tset
			if had_set == tset:
				_clear_peering(ts, td)
			td.terrain = terrain
			var peering := {}
			for side in [["right_side", Vector2i(1, 0)], ["bottom_side", Vector2i(0, 1)], ["left_side", Vector2i(-1, 0)], ["top_side", Vector2i(0, -1)]]:
				if _in_block(origin, w, h, coords + (side[1] as Vector2i)):
					td.set_terrain_peering_bit(MCPDataUtil.peering_bit(side[0]), terrain)
					peering[side[0]] = terrain
			if corners:
				for corner in [["bottom_right_corner", Vector2i(1, 1)], ["bottom_left_corner", Vector2i(-1, 1)], ["top_left_corner", Vector2i(-1, -1)], ["top_right_corner", Vector2i(1, -1)]]:
					var d: Vector2i = corner[1]
					if _in_block(origin, w, h, coords + d) and _in_block(origin, w, h, coords + Vector2i(d.x, 0)) and _in_block(origin, w, h, coords + Vector2i(0, d.y)):
						td.set_terrain_peering_bit(MCPDataUtil.peering_bit(corner[0]), terrain)
						peering[corner[0]] = terrain
			tiles.append({"x": coords.x, "y": coords.y, "peering": peering})
	return _finish(ts, open["path"], params, {"source_id": a["id"], "rect": {"x": origin.x, "y": origin.y, "w": w, "h": h},
		"terrain_set": tset, "terrain": terrain, "tiles": tiles, "corners": corners})


func _blob_size(params: Dictionary) -> Dictionary:
	var rect := MCPDataUtil.parse_recti(params.get("rect"))
	if not rect["ok"]:
		return _bad(rect)
	var r: Rect2i = rect["value"]
	if not ((r.size.x == 2 and r.size.y == 2) or (r.size.x == 3 and r.size.y == 3)):
		return _bad(MCPDataUtil.parse_error("rect must cover a 2x2 or 3x3 block of tiles; assign other sheets tile by tile with autotile.tile_assign"))
	return {"ok": true, "x": r.position.x, "y": r.position.y, "w": r.size.x, "h": r.size.y}


func _in_block(origin: Vector2i, w: int, h: int, coords: Vector2i) -> bool:
	var d := coords - origin
	return d.x >= 0 and d.y >= 0 and d.x < w and d.y < h


# ---- painting ------------------------------------------------------------

## The layer to paint on, with the terrain to paint: {"ok", "layer", "ts", "set", "terrain"}.
func _paint_target(params: Dictionary) -> Dictionary:
	var l := MCPSceneUtil.find_typed(String(params.get("node", "")), "TileMapLayer", "TileMapLayer")
	if not l["ok"]:
		return l
	var layer: TileMapLayer = l["node"]
	if layer.tile_set == null:
		return _fail("INVALID_STATE", "the layer has no TileSet: assign one with tilemap.layer_update (tile_set)")
	var ts: TileSet = layer.tile_set
	var r := _terrain_ref(ts, params)
	if not r["ok"]:
		return r
	var tset := int(r["set"])
	var terrain := int(r["terrain"])
	var candidates := 0
	for entry in _assigned_tiles(ts):
		if int(entry["td"].terrain_set) == tset and int(entry["td"].terrain) == terrain:
			candidates += 1
	if candidates == 0:
		return _fail("INVALID_STATE", "no tile is assigned to terrain %d of terrain set %d, so nothing could be painted; use autotile.tile_assign or autotile.assign_blob on the TileSet first" % [terrain, tset])
	return {"ok": true, "layer": layer, "ts": ts, "set": tset, "terrain": terrain, "candidates": candidates}


func _cells_in(raw, what: String) -> Dictionary:
	var cells := MCPDataUtil.parse_cells(raw)
	if not cells["ok"]:
		return _bad(cells)
	var list: Array = cells["value"]
	if list.is_empty():
		return _bad(MCPDataUtil.parse_error("%s must hold at least one cell" % what))
	if list.size() > CELL_LIMIT:
		return _bad(MCPDataUtil.parse_error("%s holds %d cells; the limit is %d" % [what, list.size(), CELL_LIMIT]))
	return {"ok": true, "cells": list}


func _cell_out(layer: TileMapLayer, ts: TileSet, coords: Vector2i) -> Dictionary:
	var out := {"x": coords.x, "y": coords.y, "source_id": layer.get_cell_source_id(coords),
		"atlas_x": layer.get_cell_atlas_coords(coords).x, "atlas_y": layer.get_cell_atlas_coords(coords).y,
		"alternative": layer.get_cell_alternative_tile(coords)}
	var td := layer.get_cell_tile_data(coords)
	out["terrain_set"] = td.terrain_set if td != null else -1
	out["terrain"] = td.terrain if td != null else -1
	return out


func _paint(layer: TileMapLayer, ts: TileSet, cells: Array, tset: int, terrain: int, params: Dictionary, as_path: bool) -> Dictionary:
	var ignore := bool(params.get("ignore_empty_terrains", true))
	var packed: Array[Vector2i] = []
	for c in cells:
		packed.append(c)
	if as_path:
		layer.set_cells_terrain_path(packed, tset, terrain, ignore)
	else:
		layer.set_cells_terrain_connect(packed, tset, terrain, ignore)
	MCPSceneUtil.mark_unsaved()
	var out: Array = []
	var empty := 0
	for c in cells:
		var entry := _cell_out(layer, ts, c)
		if int(entry["source_id"]) == -1:
			empty += 1
		out.append(entry)
	return MCPDataUtil.ok({"painted": cells.size() - empty, "empty": empty, "cells": out, "used_cells": layer.get_used_cells().size()})


func _paint_connect(params: Dictionary) -> Dictionary:
	var p := _paint_target(params)
	if not p["ok"]:
		return p
	var c := _cells_in(params.get("cells"), "cells")
	if not c["ok"]:
		return c
	return _paint(p["layer"], p["ts"], c["cells"], p["set"], p["terrain"], params, false)


func _paint_rect(params: Dictionary) -> Dictionary:
	var p := _paint_target(params)
	if not p["ok"]:
		return p
	var rect := MCPDataUtil.parse_recti(params.get("rect"))
	if not rect["ok"]:
		return _bad(rect)
	var r: Rect2i = rect["value"]
	if r.size.x <= 0 or r.size.y <= 0 or r.size.x * r.size.y > 1000000:
		return _bad(MCPDataUtil.parse_error("the rect width and height must be positive and cover at most 1000000 cells"))
	var cells: Array = []
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			cells.append(Vector2i(x, y))
	return _paint(p["layer"], p["ts"], cells, p["set"], p["terrain"], params, false)


func _paint_path(params: Dictionary) -> Dictionary:
	var p := _paint_target(params)
	if not p["ok"]:
		return p
	var c := _cells_in(params.get("path"), "path")
	if not c["ok"]:
		return c
	var ts: TileSet = p["ts"]
	var cells: Array = c["cells"]
	# The engine drops a path silently when two consecutive cells are not neighbours.
	for i in cells.size() - 1:
		var a: Vector2i = cells[i]
		var b: Vector2i = cells[i + 1]
		if not [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1)].has(b - a):
			return _fail("INVALID_PARAMS", "path cell %d (%d, %d) is not a neighbour of cell %d (%d, %d)" % [i + 1, b.x, b.y, i, a.x, a.y])
	return _paint(p["layer"], ts, cells, p["set"], p["terrain"], params, true)


func _cell_get(params: Dictionary) -> Dictionary:
	var l := MCPSceneUtil.find_typed(String(params.get("node", "")), "TileMapLayer", "TileMapLayer")
	if not l["ok"]:
		return l
	var layer: TileMapLayer = l["node"]
	var coords: Vector2i
	if params.has("coords"):
		var c := MCPDataUtil.parse_vec2i(params["coords"], "coords")
		if not c["ok"]:
			return _bad(c)
		coords = c["value"]
	elif MCPDataUtil._is_num(params.get("x")) and MCPDataUtil._is_num(params.get("y")):
		coords = Vector2i(int(params["x"]), int(params["y"]))
	else:
		return _bad(MCPDataUtil.parse_error("pass the cell as x and y (or coords: [x, y])"))
	var out := {"x": coords.x, "y": coords.y, "empty": layer.get_cell_source_id(coords) == -1}
	if layer.tile_set != null and not out["empty"]:
		var entry := _cell_out(layer, layer.tile_set, coords)
		for key in ["source_id", "atlas_x", "atlas_y", "alternative", "terrain_set", "terrain"]:
			out[key] = entry[key]
		var td := layer.get_cell_tile_data(coords)
		var peering := {}
		if td != null and td.terrain_set >= 0:
			var valid := _valid_peering(layer.tile_set, td.terrain_set)
			for bit in BITS:
				if valid.has(MCPDataUtil.peering_name(bit)) and td.get_terrain_peering_bit(bit) >= 0:
					peering[MCPDataUtil.peering_name(bit)] = td.get_terrain_peering_bit(bit)
		out["peering"] = peering
	return MCPDataUtil.ok(out)


func _cells_read(params: Dictionary) -> Dictionary:
	var l := MCPSceneUtil.find_typed(String(params.get("node", "")), "TileMapLayer", "TileMapLayer")
	if not l["ok"]:
		return l
	var layer: TileMapLayer = l["node"]
	var rect: Rect2i
	var clip := false
	if params.has("rect"):
		var r := MCPDataUtil.parse_recti(params["rect"])
		if not r["ok"]:
			return _bad(r)
		rect = r["value"]
		clip = true
	var limit := int(params.get("limit", CELL_LIMIT))
	if limit <= 0:
		return _bad(MCPDataUtil.parse_error("limit must be positive"))
	var ts: TileSet = layer.tile_set
	var cells: Array = []
	var used := layer.get_used_cells()
	for coords in used:
		if clip and not rect.has_point(coords):
			continue
		if ts != null:
			cells.append(_cell_out(layer, ts, coords))
		else:
			cells.append({"x": coords.x, "y": coords.y})
		if cells.size() >= limit:
			break
	cells.sort_custom(func(u, v) -> bool:
		return u["y"] < v["y"] or (u["y"] == v["y"] and u["x"] < v["x"]))
	return MCPDataUtil.ok({"cells": cells, "count": cells.size(), "truncated": cells.size() < used.size()})
