@tool
class_name MCPTilesetSuite
extends MCPExtension
## TileSet resource tools: the TileSet file itself, its atlas sources, tiles
## and alternative tiles, the physics/occlusion/navigation/custom-data layers
## and the per-tile data (collision, navigation, occluders, custom data,
## patterns). Every write tool saves the resource unless save=false. Terrain
## sets (Godot's native autotiling) live in the "autotile" group.
## All tools live in the "tileset" on-demand group.


const GROUP := "tileset"
const GROUP_DESC := "TileSet resources: atlas sources, tiles, alternative tiles, layers, collision, navigation, custom data, patterns"
const GROUP_KW := ["tileset", "atlas", "source", "tile", "alternative", "physics", "collision", "navigation", "custom data", "pattern"]

const LAYER_KINDS := ["physics", "occlusion", "navigation", "custom_data"]
const ANIMATION_MODES := {"default": 0, "random_start_times": 1}
const NO_TILE := Vector2i(-1, -1)

const TILE_IN := {"source_id": {"type": "integer", "description": "atlas source id"},
	"x": {"type": "integer", "description": "atlas column of the tile (its top-left cell)"},
	"y": {"type": "integer", "description": "atlas row of the tile (its top-left cell)"},
	"alt_id": {"type": "integer", "default": 0, "description": "alternative tile id (0 = the base tile)"}}
const SAVE := {"save": {"type": "boolean", "default": true, "description": "save the resource after the change"}}


func register(registry: MCPToolRegistry, _server: Node) -> void:
	var g := func(desc: String) -> MCPToolOptions:
		return MCPToolOptions.new().with_description(desc).with_group(GROUP, GROUP_DESC, GROUP_KW)

	# -- the TileSet file --
	registry.add("tileset.list", _list, g.call("List TileSet resources (.tres/.res) under a directory: tile size and source, tile, physics layer and terrain set counts.").mark_read_only()
		.with_schema(_schema({"dir": {"type": "string", "default": "res://"}}, [], false)))
	registry.add("tileset.read", _read, g.call("Read a TileSet: shape and layout, every atlas source with its tiles, physics/occlusion/navigation/custom-data layers, terrain sets and pattern count.").mark_read_only()
		.with_schema(_schema({}, [], false)))
	registry.add("tileset.create", _create, g.call("Create a new TileSet resource file, optionally with a first atlas source (and one tile per atlas region when create_tiles=true). Fails when the file exists.")
		.with_schema(_schema({
			"tile_size": {"description": "[width, height], default [16, 16]"},
			"tile_shape": {"description": "square (default), isometric, half_offset_square or hexagon"},
			"tile_layout": {"description": "stacked (default), stacked_offset, stairs_right, stairs_down, diamond_right or diamond_down"},
			"tile_offset_axis": {"description": "horizontal (default) or vertical"},
			"texture": {"type": "string", "description": "texture of a first atlas source"},
			"region_size": {"description": "atlas region [w, h], default: tile_size"},
			"margins": {"description": "[w, h], default [0, 0]"},
			"separation": {"description": "[w, h], default [0, 0]"},
			"source_id": {"type": "integer", "description": "id of the new source (default: next free)"},
			"create_tiles": {"type": "boolean", "default": false}}, ["path"], false)))
	registry.add("tileset.update", _update, g.call("Set top-level properties of a TileSet (tile_size, tile_shape, tile_layout, tile_offset_axis, uv_clipping, resource_name). Unknown properties and refused values are listed in `failed`.")
		.with_schema(_schema({"properties": {"type": "object", "description": "{property: value}; tile_shape, tile_layout and tile_offset_axis accept their names"}}, ["properties"])))
	registry.add("tileset.duplicate", _duplicate, g.call("Copy a TileSet file as saved on disk to a new path.")
		.with_schema(_schema({"new_path": {"type": "string", "description": "res:// path of the copy"}}, ["new_path"], false)))
	registry.add("tileset.delete", _delete, g.call("Delete a TileSet resource file from the project.").mark_destructive()
		.with_schema(_schema({}, [], false)))

	# -- atlas sources --
	registry.add("tileset.source_add", _source_add, g.call("Add an atlas source (a texture cut into tile regions) to a TileSet.")
		.with_schema(_schema({
			"texture": {"type": "string", "description": "texture resource path"},
			"region_size": {"description": "region [w, h], default: the TileSet tile_size"},
			"margins": {"description": "[w, h], default [0, 0]"},
			"separation": {"description": "[w, h], default [0, 0]"},
			"use_texture_padding": {"type": "boolean", "default": true},
			"source_id": {"type": "integer", "description": "id of the new source (default: next free)"},
			"create_tiles": {"type": "boolean", "default": false, "description": "create one tile per atlas region"}}, ["texture"])))
	registry.add("tileset.source_read", _source_read, g.call("Read one atlas source: texture, margins, separation, region size, grid size and its tiles.").mark_read_only()
		.with_schema(_tile_schema({}, [], false)))
	registry.add("tileset.source_update", _source_update, g.call("Change an atlas source's texture, region size, margins, separation, texture padding or id. Refused when tiles would no longer fit the texture unless clear_outside=true removes them (Godot drops such tiles when the file is reloaded).")
		.with_schema(_tile_schema({
			"texture": {"type": "string"}, "region_size": {"description": "[w, h]"}, "margins": {"description": "[w, h]"},
			"separation": {"description": "[w, h]"}, "use_texture_padding": {"type": "boolean"},
			"new_id": {"type": "integer", "description": "give the source a new id"},
			"clear_outside": {"type": "boolean", "default": false, "description": "remove tiles that no longer fit the texture"}}, [])))
	registry.add("tileset.source_remove", _source_remove, g.call("Remove a source and all its tiles from a TileSet.").mark_destructive()
		.with_schema(_tile_schema({}, [])))

	# -- tiles --
	registry.add("tileset.tiles_list", _tiles_list, g.call("List the tiles of an atlas source: atlas coords, size in cells and alternative ids. Use it to pick tiles before painting.").mark_read_only()
		.with_schema(_tile_schema({}, [], false)))
	registry.add("tileset.tile_create", _tile_create, g.call("Create a tile in an atlas source at atlas coords (its top-left cell), optionally spanning w x h cells.")
		.with_schema(_tile_schema({
			"w": {"type": "integer", "default": 1, "description": "size in cells"},
			"h": {"type": "integer", "default": 1, "description": "size in cells"}}, [])))
	registry.add("tileset.tile_create_region", _tile_create_region, g.call("Create one tile in every free cell of an atlas rect (w x h cells starting at x, y).")
		.with_schema(_tile_schema({
			"w": {"type": "integer", "description": "width in cells"}, "h": {"type": "integer", "description": "height in cells"}}, [])))
	registry.add("tileset.tile_remove", _tile_remove, g.call("Remove a tile and its alternative tiles from an atlas source.").mark_destructive()
		.with_schema(_tile_schema({}, [])))
	registry.add("tileset.tile_move", _tile_move, g.call("Move a tile to other atlas coords, optionally changing its size in cells.")
		.with_schema(_tile_schema({
			"new_x": {"type": "integer"}, "new_y": {"type": "integer"},
			"w": {"type": "integer", "description": "new size in cells"}, "h": {"type": "integer"}}, ["new_x", "new_y"])))
	registry.add("tileset.tile_read", _tile_read, g.call("Read everything about a tile: rendering flags, animation, collision polygons, navigation, occluders, custom data and its terrain assignment with peering bits.").mark_read_only()
		.with_schema(_tile_schema({}, [], false)))
	registry.add("tileset.tile_update", _tile_update, g.call("Set rendering properties of a tile or alternative: flip_h, flip_v, transpose, modulate, z_index, y_sort_origin, probability, texture_origin, material (resource path).")
		.with_schema(_tile_schema({"properties": {"type": "object", "description": "{property: value}"}}, ["properties"])))
	registry.add("tileset.tile_set_animation", _tile_set_animation, g.call("Make a tile animated: frames laid out in the atlas (columns, frames_count, separation), frame durations, speed and mode. frames_count=0 removes the animation.")
		.with_schema(_tile_schema({
			"columns": {"type": "integer", "default": 0, "description": "frames per row in the atlas; 0 = all frames in one row"},
			"frames_count": {"type": "integer"},
			"frame_durations": {"type": "array", "description": "one duration in seconds per frame"},
			"speed": {"type": "number", "description": "playback speed multiplier"},
			"mode": {"description": "default or random_start_times"},
			"separation": {"description": "[w, h] between frames"}}, ["frames_count"])))
	registry.add("tileset.tile_add_alternative", _tile_add_alternative, g.call("Create an alternative tile (a variant of a tile: flipped, tinted, with other collision...). Returns its id.")
		.with_schema(_tile_schema({
			"alt_id": {"type": "integer", "description": "id of the new alternative (default: next free)"},
			"flip_h": {"type": "boolean", "default": false}, "flip_v": {"type": "boolean", "default": false},
			"transpose": {"type": "boolean", "default": false},
			"properties": {"type": "object", "description": "tile_update properties for the new alternative"}}, [], true, false)))
	registry.add("tileset.tile_remove_alternative", _tile_remove_alternative, g.call("Remove an alternative tile by id (the base tile, id 0, cannot be removed).").mark_destructive()
		.with_schema(_tile_schema({}, ["alt_id"])))
	registry.add("tileset.tile_set_alternative_id", _tile_set_alternative_id, g.call("Change the id of an alternative tile.")
		.with_schema(_tile_schema({"new_id": {"type": "integer"}}, ["alt_id", "new_id"])))

	# -- layers --
	registry.add("tileset.layer_add", _layer_add, g.call("Add a layer to a TileSet. kind: physics (collision_layer, collision_mask, priority, physics_material), occlusion (light_mask, sdf_collision), navigation (layers bitmask) or custom_data (name, type).")
		.with_schema(_schema({
			"kind": {"type": "string", "description": "physics, occlusion, navigation or custom_data"},
			"position": {"type": "integer", "description": "insert at this index (default: end)"},
			"collision_layer": {"type": "integer"}, "collision_mask": {"type": "integer"},
			"priority": {"type": "number"}, "physics_material": {"type": "string", "description": "PhysicsMaterial resource path"},
			"light_mask": {"type": "integer"}, "sdf_collision": {"type": "boolean"},
			"layers": {"type": "integer", "description": "navigation layers bitmask"},
			"name": {"type": "string", "description": "custom data layer name"},
			"type": {"description": "custom data value type: int, float, string, bool, Vector2, Vector2i, Color..."}}, ["kind"])))
	registry.add("tileset.layer_update", _layer_update, g.call("Update a TileSet layer with the same parameters as layer_add for its kind. Returns the properties applied.")
		.with_schema(_schema({
			"kind": {"type": "string"}, "layer": {"type": "integer"},
			"collision_layer": {"type": "integer"}, "collision_mask": {"type": "integer"},
			"priority": {"type": "number"}, "physics_material": {"type": "string"},
			"light_mask": {"type": "integer"}, "sdf_collision": {"type": "boolean"},
			"layers": {"type": "integer"}, "name": {"type": "string"}, "type": {}}, ["kind", "layer"])))
	registry.add("tileset.layer_remove", _layer_remove, g.call("Remove a TileSet layer by kind and index (the tile data of that layer is lost).").mark_destructive()
		.with_schema(_schema({"kind": {"type": "string"}, "layer": {"type": "integer"}}, ["kind", "layer"])))
	registry.add("tileset.layer_move", _layer_move, g.call("Reorder a TileSet layer (of one kind) to another index.")
		.with_schema(_schema({"kind": {"type": "string"}, "layer": {"type": "integer"}, "to": {"type": "integer"}}, ["kind", "layer", "to"])))

	# -- per-tile data --
	registry.add("tileset.tile_set_collision", _tile_set_collision, g.call("Replace every collision polygon of a tile on a physics layer. polygons: one entry per polygon, each a list of [x, y] points in pixels relative to the tile, or {points, one_way, one_way_margin}. An empty list removes the collision.")
		.with_schema(_tile_schema({
			"layer": {"type": "integer", "description": "physics layer index"},
			"polygons": {"type": "array", "description": "[[[x, y], ...], ...]"}}, ["layer", "polygons"])))
	registry.add("tileset.tile_add_collision", _tile_add_collision, g.call("Append one collision polygon to a tile on a physics layer.")
		.with_schema(_tile_schema({
			"layer": {"type": "integer", "description": "physics layer index"},
			"points": {"type": "array", "description": "[[x, y], ...] in pixels relative to the tile"},
			"one_way": {"type": "boolean", "default": false}, "one_way_margin": {"type": "number", "default": 1.0}}, ["layer", "points"])))
	registry.add("tileset.tile_remove_collision", _tile_remove_collision, g.call("Remove one collision polygon (polygon_index) or all of them from a tile on a physics layer.")
		.with_schema(_tile_schema({
			"layer": {"type": "integer", "description": "physics layer index"},
			"polygon_index": {"type": "integer", "description": "omit to remove every polygon"}}, ["layer"])))
	registry.add("tileset.tile_set_navigation", _tile_set_navigation, g.call("Set the navigation polygon of a tile on a navigation layer from outlines (each a list of [x, y] points in pixels relative to the tile). An empty list removes it.")
		.with_schema(_tile_schema({
			"layer": {"type": "integer", "description": "navigation layer index"},
			"outlines": {"type": "array", "description": "[[[x, y], ...], ...]; a single [[x, y], ...] is one outline"}}, ["layer", "outlines"])))
	registry.add("tileset.tile_set_occluder", _tile_set_occluder, g.call("Set the light occluder polygon of a tile on an occlusion layer from [x, y] points in pixels relative to the tile. An empty list removes it.")
		.with_schema(_tile_schema({
			"layer": {"type": "integer", "description": "occlusion layer index"},
			"points": {"type": "array", "description": "[[x, y], ...]"},
			"cull_mode": {"type": "integer", "default": 0, "description": "OccluderPolygon2D cull mode: 0 disabled, 1 clockwise, 2 counter-clockwise"}}, ["layer", "points"])))
	registry.add("tileset.tile_set_custom_data", _tile_set_custom_data, g.call("Set a custom data value of a tile. `layer` is the custom data layer name or index; the value must match the layer's type.")
		.with_schema(_tile_schema({
			"layer": {"description": "custom data layer name or index"}, "value": {}}, ["layer", "value"])))
	registry.add("tileset.tile_clear_custom_data", _tile_clear_custom_data, g.call("Reset a custom data value of a tile to the default of its layer type (`layer` is the layer name or index). Godot keeps the slot itself, so this is the closest to a removal the engine offers.")
		.with_schema(_tile_schema({"layer": {"description": "custom data layer name or index"}}, ["layer"])))

	# -- patterns --
	registry.add("tileset.patterns_list", _patterns_list, g.call("List the patterns saved in a TileSet (groups of tiles the tile palette places at once).").mark_read_only()
		.with_schema(_schema({}, [], false)))
	registry.add("tileset.pattern_add", _pattern_add, g.call("Save a pattern in a TileSet: cells as [{x, y, source_id, atlas_x, atlas_y, alternative}].")
		.with_schema(_schema({
			"cells": {"type": "array", "description": "[{x, y, source_id, atlas_x, atlas_y, alternative}, ...]"},
			"index": {"type": "integer", "description": "insert at this index (default: end)"}}, ["cells"])))
	registry.add("tileset.pattern_remove", _pattern_remove, g.call("Remove a pattern from a TileSet by index.").mark_destructive()
		.with_schema(_schema({"index": {"type": "integer"}}, ["index"])))


# ---- helpers -------------------------------------------------------------

## Schema of a TileSet tool: path, save (write tools) and the tool's own
## properties.
func _schema(extra: Dictionary, required: Array, saves := true) -> Dictionary:
	var props := {"path": {"type": "string", "description": "TileSet resource path (res://...tres)"}}
	if saves:
		props.merge(SAVE)
	props.merge(extra)
	var req := ["path"]
	req.append_array(required)
	return {"type": "object", "properties": props, "required": req}


## Schema of a tool addressed to one tile of an atlas source.
func _tile_schema(extra: Dictionary, required: Array, saves := true, base_alt := true) -> Dictionary:
	var props := TILE_IN.duplicate()
	if not base_alt:
		props["alt_id"] = {"type": "integer", "description": "alternative tile id (default: next free)"}
	props.merge(extra)
	var req := ["source_id"]
	req.append_array(required)
	return _schema(props, req, saves)


## Failure that works both as a helper result (ok = false) and as the final
## tool answer (success = false, code, error).
func _fail(code: String, msg: String) -> Dictionary:
	return {"ok": false, "success": false, "code": code, "error": msg}


func _bad(r: Dictionary) -> Dictionary:
	return _fail("INVALID_PARAMS", String(r["error"]))


## A parser result as an error envelope: kept when it already is one
## (NOT_FOUND...), wrapped as INVALID_PARAMS otherwise.
func _or_bad(r: Dictionary) -> Dictionary:
	return r if r.has("code") else _bad(r)


## Path + loaded TileSet: {"ok": true, "path": p, "ts": TileSet} or an error envelope.
func _open(params: Dictionary) -> Dictionary:
	var path := String(params.get("path", ""))
	if not _is_tileset_path(path):
		return _bad(MCPDataUtil.parse_error("path must be a res:// path ending in .tres or .res"))
	var res = MCPDataUtil.load_resource(path)
	if not (res is TileSet):
		return _fail("NOT_FOUND", "TileSet not found: %s" % path)
	return {"ok": true, "path": path, "ts": res as TileSet}


func _is_tileset_path(path: String) -> bool:
	return MCPDataUtil.valid_res_path(path) and (path.ends_with(".tres") or path.ends_with(".res"))


## Atlas source of a TileSet: {"ok": true, "source": TileSetAtlasSource, "id": int}.
func _atlas(ts: TileSet, params: Dictionary) -> Dictionary:
	if not params.has("source_id") or not MCPDataUtil._is_num(params["source_id"]):
		return _bad(MCPDataUtil.parse_error("source_id is required"))
	var sid := int(params["source_id"])
	if not ts.has_source(sid):
		return _fail("NOT_FOUND", "the TileSet has no source with id %d" % sid)
	var source = ts.get_source(sid)
	if not (source is TileSetAtlasSource):
		return _bad(MCPDataUtil.parse_error("source %d is a %s; this tool needs an atlas source" % [sid, source.get_class()]))
	return {"ok": true, "source": source, "id": sid}


func _coords(params: Dictionary, x_key := "x", y_key := "y") -> Dictionary:
	if params.has("coords"):
		return MCPDataUtil.parse_vec2i(params["coords"], "coords")
	if params.has(x_key) and params.has(y_key):
		return MCPDataUtil.parse_vec2i([params[x_key], params[y_key]], "%s/%s" % [x_key, y_key])
	return MCPDataUtil.parse_error("pass the cell as x and y (or coords: [x, y])")


## TileData of a tile: {"ok": true, "tile": TileData, "coords": Vector2i, "alt": int}.
func _tile(source: TileSetAtlasSource, params: Dictionary, use_alt := true) -> Dictionary:
	var c := _coords(params)
	if not c["ok"]:
		return _bad(c)
	var coords: Vector2i = c["value"]
	if not source.has_tile(coords):
		var base := source.get_tile_at_coords(coords)
		if base != coords and source.has_tile(base):
			return _fail("NOT_FOUND", "(%d, %d) belongs to the %dx%d tile at (%d, %d); address a tile by its top-left cell" % [
				coords.x, coords.y, source.get_tile_size_in_atlas(base).x, source.get_tile_size_in_atlas(base).y, base.x, base.y])
		return _fail("NOT_FOUND", "no tile at (%d, %d) in this source" % [coords.x, coords.y])
	var alt := 0
	if use_alt:
		alt = int(params.get("alt_id", 0))
		if not source.has_alternative_tile(coords, alt):
			return _fail("NOT_FOUND", "tile (%d, %d) has no alternative with id %d" % [coords.x, coords.y, alt])
	return {"ok": true, "tile": source.get_tile_data(coords, alt), "coords": coords, "alt": alt}


## Save unless save=false and wrap the result in the standard envelope. A
## failed save keeps the (in-memory) result but reports SAVE_FAILED.
func _finish(ts: TileSet, path: String, params: Dictionary, data: Dictionary) -> Dictionary:
	var outside := _tiles_outside(ts)
	if not outside.is_empty():
		return _fail("INVALID_STATE", "%s: Godot drops such tiles when the file is reloaded, so nothing was saved. Fix the region size or pass clear_outside=true to tileset.source_update" % "; ".join(outside))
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


## One message per atlas source holding tiles outside its texture.
func _tiles_outside(ts: TileSet) -> Array:
	var out: Array = []
	for i in ts.get_source_count():
		var sid := ts.get_source_id(i)
		var src = ts.get_source(sid)
		if src is TileSetAtlasSource and (src as TileSetAtlasSource).has_tiles_outside_texture():
			out.append("source %d has tiles outside its texture" % sid)
	return out


func _enum_name(table: Dictionary, value: int) -> String:
	for key in table:
		if int(table[key]) == value:
			return String(key)
	return str(value)


func _texture(params: Dictionary) -> Dictionary:
	var path := String(params.get("texture", ""))
	if not ResourceLoader.exists(path):
		return MCPDataUtil.parse_error("texture not found: %s" % path)
	var tex = load(path)
	if not (tex is Texture2D):
		return MCPDataUtil.parse_error("not a Texture2D: %s" % path)
	return MCPDataUtil.parsed(tex)


## Optional integer vector property (missing = keep the default).
func _opt_vec2i(params: Dictionary, key: String, fallback: Vector2i) -> Dictionary:
	if not params.has(key):
		return MCPDataUtil.parsed(fallback)
	var r := MCPDataUtil.parse_vec2i(params[key], key)
	if r["ok"] and (r["value"].x < 0 or r["value"].y < 0):
		return MCPDataUtil.parse_error("%s cannot be negative" % key)
	return r


## Apply the optional top-level layout properties (tile_size, tile_shape,
## tile_layout, tile_offset_axis) to a TileSet.
func _apply_shape(ts: TileSet, params: Dictionary) -> Dictionary:
	var size := _opt_vec2i(params, "tile_size", ts.tile_size)
	if not size["ok"]:
		return size
	if size["value"].x <= 0 or size["value"].y <= 0:
		return MCPDataUtil.parse_error("tile_size must be positive")
	ts.tile_size = size["value"]
	for key in [{"tile_shape": MCPDataUtil.TILE_SHAPES}, {"tile_layout": MCPDataUtil.TILE_LAYOUTS},
			{"tile_offset_axis": MCPDataUtil.TILE_OFFSET_AXES}]:
		for name in key:
			if params.has(name):
				var r := MCPDataUtil.parse_enum(key[name], params[name], name)
				if not r["ok"]:
					return r
				ts.set(name, r["value"])
	return MCPDataUtil.parsed(true)


## Create a tile in every free cell of an atlas rect.
func _create_region_tiles(atlas: TileSetAtlasSource, origin: Vector2i, size: Vector2i) -> int:
	var created := 0
	for y in range(origin.y, origin.y + size.y):
		for x in range(origin.x, origin.x + size.x):
			var c := Vector2i(x, y)
			if not atlas.has_tile(c) and _tile_fits(atlas, c, Vector2i.ONE, NO_TILE):
				atlas.create_tile(c)
				created += 1
	return created


## True when a (non-animated) tile of `size` fits at `coords`.
func _tile_fits(atlas: TileSetAtlasSource, coords: Vector2i, size: Vector2i, ignored: Vector2i) -> bool:
	return atlas.has_room_for_tile(coords, size, 1, Vector2i.ZERO, 1, ignored)


## Add an atlas source described by params (texture, region_size, margins,
## separation, use_texture_padding, source_id, create_tiles) to a TileSet.
## Returns {"ok": true, "id": int, "tiles": int}.
func _add_atlas(ts: TileSet, params: Dictionary) -> Dictionary:
	var tex := _texture(params)
	if not tex["ok"]:
		return tex
	var region := _opt_vec2i(params, "region_size", ts.tile_size)
	if not region["ok"]:
		return region
	if region["value"].x <= 0 or region["value"].y <= 0:
		return MCPDataUtil.parse_error("region_size must be positive")
	var margins := _opt_vec2i(params, "margins", Vector2i.ZERO)
	var separation := _opt_vec2i(params, "separation", Vector2i.ZERO)
	if not margins["ok"]:
		return margins
	if not separation["ok"]:
		return separation
	var sid := -1
	if params.has("source_id") and MCPDataUtil._is_num(params["source_id"]):
		sid = int(params["source_id"])
		if sid < 0:
			return MCPDataUtil.parse_error("source_id cannot be negative")
		if ts.has_source(sid):
			return MCPDataUtil.parse_error("source id %d is already in use (next free id: %d)" % [sid, ts.get_next_source_id()])
	var atlas := TileSetAtlasSource.new()
	atlas.texture = tex["value"]
	atlas.texture_region_size = region["value"]
	atlas.margins = margins["value"]
	atlas.separation = separation["value"]
	if params.has("use_texture_padding"):
		atlas.use_texture_padding = bool(params["use_texture_padding"])
	var id := ts.add_source(atlas, sid)
	var created := 0
	if bool(params.get("create_tiles", false)):
		created = _create_region_tiles(atlas, Vector2i.ZERO, atlas.get_atlas_grid_size())
	return {"ok": true, "id": id, "tiles": created}


func _tile_summary(atlas: TileSetAtlasSource, coords: Vector2i) -> Dictionary:
	var alts: Array = []
	for a in atlas.get_alternative_tiles_count(coords):
		alts.append(atlas.get_alternative_tile_id(coords, a))
	var entry := {"coords": [coords.x, coords.y],
		"size": MCPDataUtil.encode(atlas.get_tile_size_in_atlas(coords)), "alternatives": alts}
	if atlas.get_tile_animation_frames_count(coords) > 1:
		entry["animation"] = _animation_dict(atlas, coords)
	return entry


func _animation_dict(atlas: TileSetAtlasSource, coords: Vector2i) -> Dictionary:
	var durations: Array = []
	var frames := atlas.get_tile_animation_frames_count(coords)
	for f in frames:
		durations.append(atlas.get_tile_animation_frame_duration(coords, f))
	return {"columns": atlas.get_tile_animation_columns(coords), "frames": frames,
		"separation": MCPDataUtil.encode(atlas.get_tile_animation_separation(coords)),
		"speed": atlas.get_tile_animation_speed(coords), "frame_durations": durations,
		"mode": _enum_name(ANIMATION_MODES, atlas.get_tile_animation_mode(coords))}


func _source_dict(atlas: TileSetAtlasSource, sid: int) -> Dictionary:
	var tiles: Array = []
	for t in atlas.get_tiles_count():
		tiles.append(_tile_summary(atlas, atlas.get_tile_id(t)))
	return {"id": sid, "class": atlas.get_class(),
		"texture": atlas.texture.resource_path if atlas.texture != null else "",
		"region_size": MCPDataUtil.encode(atlas.texture_region_size),
		"grid_size": MCPDataUtil.encode(atlas.get_atlas_grid_size()),
		"margins": MCPDataUtil.encode(atlas.margins), "separation": MCPDataUtil.encode(atlas.separation),
		"use_texture_padding": atlas.use_texture_padding, "tiles": tiles, "tile_count": tiles.size()}


func _points_out(points: PackedVector2Array) -> Array:
	var out: Array = []
	for p in points:
		out.append([p.x, p.y])
	return out


func _tile_count(ts: TileSet) -> int:
	var n := 0
	for i in ts.get_source_count():
		var src = ts.get_source(ts.get_source_id(i))
		if src is TileSetAtlasSource:
			n += (src as TileSetAtlasSource).get_tiles_count()
	return n


## Everything stored for one tile (base or alternative).
func _tile_data_dict(ts: TileSet, td: TileData) -> Dictionary:
	var out := {
		"flip_h": td.flip_h, "flip_v": td.flip_v, "transpose": td.transpose,
		"modulate": MCPDataUtil.encode(td.modulate), "z_index": td.z_index,
		"y_sort_origin": td.y_sort_origin, "probability": td.probability,
		"texture_origin": MCPDataUtil.encode(td.texture_origin),
		"material": td.material.resource_path if td.material != null else "",
	}
	var collision: Array = []
	for layer in ts.get_physics_layers_count():
		var polygons: Array = []
		for i in td.get_collision_polygons_count(layer):
			polygons.append({"points": _points_out(td.get_collision_polygon_points(layer, i)),
				"one_way": td.is_collision_polygon_one_way(layer, i),
				"one_way_margin": td.get_collision_polygon_one_way_margin(layer, i)})
		collision.append(polygons)
	out["collision"] = collision
	var navigation: Array = []
	for layer in ts.get_navigation_layers_count():
		navigation.append(_navigation_dict(td.get_navigation_polygon(layer)))
	out["navigation"] = navigation
	var occluders: Array = []
	for layer in ts.get_occlusion_layers_count():
		var polys: Array = []
		for i in td.get_occluder_polygons_count(layer):
			var poly = td.get_occluder_polygon(layer, i)
			polys.append({"points": _points_out(poly.polygon), "cull_mode": poly.cull_mode})
		occluders.append(polys)
	out["occluders"] = occluders
	var custom := {}
	for layer in ts.get_custom_data_layers_count():
		var lname := ts.get_custom_data_layer_name(layer)
		# The slot stays once a value was written (Godot has no "erase"), so
		# report every slot the tile holds, cleared ones with their default.
		if td.has_custom_data(lname) and td.get_custom_data(lname) != null:
			custom[lname] = MCPDataUtil.encode(td.get_custom_data(lname))
	out["custom_data"] = custom
	var peering := {}
	for bit in 16:
		if td.is_valid_terrain_peering_bit(bit):
			peering[MCPDataUtil.peering_name(bit)] = td.get_terrain_peering_bit(bit)
	out["terrain_set"] = td.terrain_set
	out["terrain"] = td.terrain
	out["terrain_peering_bits"] = peering
	return out


func _navigation_dict(poly) -> Variant:
	if poly == null:
		return null
	var outlines: Array = []
	for i in poly.get_outline_count():
		outlines.append(_points_out(poly.get_outline(i)))
	return {"outlines": outlines, "vertices": _points_out(poly.get_vertices()),
		"polygons": poly.get_polygon_count()}


func _describe(ts: TileSet) -> Dictionary:
	var out := {
		"name": ts.resource_name, "tile_size": MCPDataUtil.encode(ts.tile_size),
		"tile_shape": _enum_name(MCPDataUtil.TILE_SHAPES, ts.tile_shape),
		"tile_layout": _enum_name(MCPDataUtil.TILE_LAYOUTS, ts.tile_layout),
		"tile_offset_axis": _enum_name(MCPDataUtil.TILE_OFFSET_AXES, ts.tile_offset_axis),
		"uv_clipping": ts.is_uv_clipping(), "patterns": ts.get_patterns_count(),
	}
	var physics: Array = []
	for i in ts.get_physics_layers_count():
		var material = ts.get_physics_layer_physics_material(i)
		physics.append({"index": i, "collision_layer": ts.get_physics_layer_collision_layer(i),
			"collision_mask": ts.get_physics_layer_collision_mask(i),
			"priority": ts.get_physics_layer_collision_priority(i),
			"physics_material": material.resource_path if material != null else ""})
	out["physics_layers"] = physics
	var occlusion: Array = []
	for i in ts.get_occlusion_layers_count():
		occlusion.append({"index": i, "light_mask": ts.get_occlusion_layer_light_mask(i),
			"sdf_collision": ts.get_occlusion_layer_sdf_collision(i)})
	out["occlusion_layers"] = occlusion
	var navigation: Array = []
	for i in ts.get_navigation_layers_count():
		navigation.append({"index": i, "layers": ts.get_navigation_layer_layers(i)})
	out["navigation_layers"] = navigation
	var custom: Array = []
	for i in ts.get_custom_data_layers_count():
		custom.append({"index": i, "name": ts.get_custom_data_layer_name(i),
			"type": type_string(ts.get_custom_data_layer_type(i))})
	out["custom_data_layers"] = custom
	var terrain_sets: Array = []
	for s in ts.get_terrain_sets_count():
		var terrains: Array = []
		for t in ts.get_terrains_count(s):
			terrains.append({"index": t, "name": ts.get_terrain_name(s, t),
				"color": ts.get_terrain_color(s, t).to_html(false)})
		terrain_sets.append({"index": s,
			"mode": _enum_name(MCPDataUtil.TERRAIN_MODES, ts.get_terrain_set_mode(s)), "terrains": terrains})
	out["terrain_sets"] = terrain_sets
	var sources: Array = []
	for i in ts.get_source_count():
		var sid := ts.get_source_id(i)
		var src = ts.get_source(sid)
		if src is TileSetAtlasSource:
			sources.append(_source_dict(src as TileSetAtlasSource, sid))
		else:
			sources.append({"id": sid, "class": src.get_class() if src != null else "null"})
	out["sources"] = sources
	return out


func _kind(params: Dictionary) -> Dictionary:
	var kind := String(params.get("kind", "")).to_lower()
	if not kind in LAYER_KINDS:
		return MCPDataUtil.parse_error("kind must be one of: %s" % ", ".join(LAYER_KINDS))
	return MCPDataUtil.parsed(kind)


func _layer_count(ts: TileSet, kind: String) -> int:
	match kind:
		"physics":
			return ts.get_physics_layers_count()
		"occlusion":
			return ts.get_occlusion_layers_count()
		"navigation":
			return ts.get_navigation_layers_count()
		_:
			return ts.get_custom_data_layers_count()


func _layer_index(ts: TileSet, kind: String, spec, key := "layer") -> Dictionary:
	if not MCPDataUtil._is_num(spec):
		return MCPDataUtil.parse_error("%s must be the layer index" % key)
	var i := int(spec)
	var count := _layer_count(ts, kind)
	if i < 0 or i >= count:
		return MCPDataUtil.parse_error("%s layer index %d is out of range (the TileSet has %d)" % [kind, i, count])
	return MCPDataUtil.parsed(i)


## Apply the optional layer fields of `params` to an existing layer.
## Returns the list of applied property names (parameters were validated first).
func _layer_apply(ts: TileSet, kind: String, index: int, params: Dictionary) -> Array:
	var applied: Array = []
	match kind:
		"physics":
			if params.has("collision_layer"):
				ts.set_physics_layer_collision_layer(index, int(params["collision_layer"]))
				applied.append("collision_layer")
			if params.has("collision_mask"):
				ts.set_physics_layer_collision_mask(index, int(params["collision_mask"]))
				applied.append("collision_mask")
			if params.has("priority"):
				ts.set_physics_layer_collision_priority(index, float(params["priority"]))
				applied.append("priority")
			if params.has("physics_material"):
				ts.set_physics_layer_physics_material(index, params["physics_material"])
				applied.append("physics_material")
		"occlusion":
			if params.has("light_mask"):
				ts.set_occlusion_layer_light_mask(index, int(params["light_mask"]))
				applied.append("light_mask")
			if params.has("sdf_collision"):
				ts.set_occlusion_layer_sdf_collision(index, bool(params["sdf_collision"]))
				applied.append("sdf_collision")
		"navigation":
			if params.has("layers"):
				ts.set_navigation_layer_layers(index, int(params["layers"]))
				applied.append("layers")
		"custom_data":
			if params.has("name"):
				ts.set_custom_data_layer_name(index, String(params["name"]))
				applied.append("name")
			if params.has("type"):
				ts.set_custom_data_layer_type(index, int(params["type"]))
				applied.append("type")
	return applied


## Validate the optional layer fields of `params` for one kind; the physics
## material path and the custom data type are resolved to real values in a
## copy of params so _layer_apply can assign them directly.
func _layer_prepare(ts: TileSet, kind: String, index: int, params: Dictionary) -> Dictionary:
	var prepared := params.duplicate()
	if kind == "physics" and params.has("physics_material"):
		var mat_path := String(params["physics_material"])
		if mat_path.is_empty():
			prepared["physics_material"] = null
		elif not ResourceLoader.exists(mat_path):
			return MCPDataUtil.parse_error("physics material not found: %s" % mat_path)
		else:
			var mat = load(mat_path)
			if not (mat is PhysicsMaterial):
				return MCPDataUtil.parse_error("not a PhysicsMaterial: %s" % mat_path)
			prepared["physics_material"] = mat
	if kind == "custom_data":
		var current_name := ts.get_custom_data_layer_name(index) if index < _layer_count(ts, kind) else ""
		if params.has("name"):
			var lname := String(params["name"]).strip_edges()
			if lname.is_empty():
				return MCPDataUtil.parse_error("custom data layer name cannot be empty")
			if lname != current_name and ts.has_custom_data_layer_by_name(lname):
				return MCPDataUtil.parse_error("a custom data layer named %s already exists" % lname)
			prepared["name"] = lname
		if params.has("type"):
			var vtype := MCPDataUtil.variant_type(params["type"])
			if vtype < 0 or vtype == TYPE_NIL or vtype == TYPE_CALLABLE or vtype == TYPE_SIGNAL:
				return MCPDataUtil.parse_error("unknown custom data type: %s" % str(params["type"]))
			prepared["type"] = vtype
	return MCPDataUtil.parsed(prepared)


## polygons / outlines input -> Array of {points: PackedVector2Array, one_way: bool, one_way_margin: float}.
## Accepts one polygon per entry ([[x, y], ...] or {points, one_way, one_way_margin})
## or a single flat list of points.
func _polygons(raw) -> Dictionary:
	if typeof(raw) != TYPE_ARRAY:
		return MCPDataUtil.parse_error("polygons must be an array")
	var list = raw
	if not raw.is_empty() and typeof(raw[0]) != TYPE_ARRAY and typeof(raw[0]) != TYPE_DICTIONARY:
		list = [raw]
	var out: Array = []
	for poly in list:
		var spec = poly
		var one_way := false
		var margin := 1.0
		if typeof(poly) == TYPE_DICTIONARY:
			one_way = bool(poly.get("one_way", false))
			margin = float(poly.get("one_way_margin", 1.0))
			spec = poly.get("points", [])
		var r := MCPDataUtil.parse_points(spec)
		if not r["ok"]:
			return r
		if r["value"].size() < 3:
			return MCPDataUtil.parse_error("every polygon needs at least 3 points")
		out.append({"points": r["value"], "one_way": one_way, "one_way_margin": margin})
	return MCPDataUtil.parsed(out)


## Physics layer index given in `params["layer"]`.
func _physics_index(ts: TileSet, params: Dictionary) -> Dictionary:
	if not params.has("layer") or not MCPDataUtil._is_num(params["layer"]):
		return _bad(MCPDataUtil.parse_error("layer must be the physics layer index"))
	var i := int(params["layer"])
	if i < 0 or i >= ts.get_physics_layers_count():
		return _fail("NOT_FOUND", "physics layer %d does not exist (the TileSet has %d physics layers)" % [i, ts.get_physics_layers_count()])
	return MCPDataUtil.parsed(i)


func _resource_index(ts: TileSet, params: Dictionary, key: String, count: int, label: String) -> Dictionary:
	if not params.has(key) or not MCPDataUtil._is_num(params[key]):
		return _bad(MCPDataUtil.parse_error("%s must be the %s layer index" % [key, label]))
	var i := int(params[key])
	if i < 0 or i >= count:
		return _fail("NOT_FOUND", "%s layer %d does not exist (the TileSet has %d)" % [label, i, count])
	return MCPDataUtil.parsed(i)


## Custom data layer index given as a name or an index in `params["layer"]`.
func _custom_layer_index(ts: TileSet, params: Dictionary) -> Dictionary:
	var spec = params.get("layer")
	if typeof(spec) == TYPE_STRING:
		var lname := String(spec)
		if not ts.has_custom_data_layer_by_name(lname):
			return _fail("NOT_FOUND", "the TileSet has no custom data layer named %s" % lname)
		return MCPDataUtil.parsed(ts.get_custom_data_layer_by_name(lname))
	return _layer_index(ts, "custom_data", spec)


func _pattern_dict(pattern: TileMapPattern, index: int) -> Dictionary:
	var cells: Array = []
	for coords in pattern.get_used_cells():
		var atlas_coords: Vector2i = pattern.get_cell_atlas_coords(coords)
		cells.append({"x": coords.x, "y": coords.y, "source_id": pattern.get_cell_source_id(coords),
			"atlas_x": atlas_coords.x, "atlas_y": atlas_coords.y,
			"alternative": pattern.get_cell_alternative_tile(coords)})
	cells.sort_custom(func(a, b) -> bool:
		return a["y"] < b["y"] or (a["y"] == b["y"] and a["x"] < b["x"]))
	var size: Vector2i = pattern.get_size()
	return {"index": index, "cells": cells, "size": {"x": size.x, "y": size.y}}


# ---- the TileSet file ----------------------------------------------------

func _list(params: Dictionary) -> Dictionary:
	var files: Array = []
	MCPDataUtil.walk_files(String(params.get("dir", "res://")), [".tres", ".res"], files, 500)
	var out: Array = []
	for p in files:
		var res = MCPDataUtil.load_resource(p)
		if res is TileSet:
			var ts := res as TileSet
			out.append({"path": p, "name": ts.resource_name,
				"tile_size": MCPDataUtil.encode(ts.tile_size), "sources": ts.get_source_count(),
				"tiles": _tile_count(ts), "physics_layers": ts.get_physics_layers_count(),
				"terrain_sets": ts.get_terrain_sets_count()})
	return MCPDataUtil.ok({"tilesets": out, "count": out.size()})


func _read(params: Dictionary) -> Dictionary:
	var open := _open(params)
	if not open["ok"]:
		return open
	var out := _describe(open["ts"] as TileSet)
	out["path"] = open["path"]
	return MCPDataUtil.ok(out)


func _create(params: Dictionary) -> Dictionary:
	var path := String(params.get("path", ""))
	if not _is_tileset_path(path):
		return _bad(MCPDataUtil.parse_error("path must be a res:// path ending in .tres or .res"))
	if FileAccess.file_exists(path):
		return _fail("ALREADY_EXISTS", "file already exists: %s" % path)
	var ts := TileSet.new()
	var shaped := _apply_shape(ts, params)
	if not shaped["ok"]:
		return _bad(shaped)
	var data := {"path": path, "sources": ts.get_source_count()}
	if params.has("texture") or params.has("region_size"):
		var added := _add_atlas(ts, params)
		if not added["ok"]:
			return _bad(added)
		data["sources"] = ts.get_source_count()
		data["source_id"] = added["id"]
		data["tiles"] = added["tiles"]
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var err := ResourceSaver.save(ts, path)
	if err != OK:
		return _fail("SAVE_FAILED", "save failed (code %d)" % err)
	return MCPDataUtil.ok(data)


func _update(params: Dictionary) -> Dictionary:
	var open := _open(params)
	if not open["ok"]:
		return open
	var ts: TileSet = open["ts"]
	var props = params.get("properties")
	if typeof(props) != TYPE_DICTIONARY:
		return _bad(MCPDataUtil.parse_error("properties must be an object"))
	var named := {"tile_shape": MCPDataUtil.TILE_SHAPES, "tile_layout": MCPDataUtil.TILE_LAYOUTS,
		"tile_offset_axis": MCPDataUtil.TILE_OFFSET_AXES}
	var fixed := {}
	for name in props:
		var value = props[name]
		if named.has(name) and typeof(value) == TYPE_STRING:
			var r := MCPDataUtil.parse_enum(named[name], value, String(name))
			if not r["ok"]:
				return _bad(r)
			value = r["value"]
		fixed[name] = value
	var result := MCPDataUtil.apply_properties(ts, fixed)
	var data := {"applied": result["applied"]}
	if not result["failed"].is_empty():
		data["failed"] = result["failed"]
	return _finish(ts, open["path"], params, data)


func _duplicate(params: Dictionary) -> Dictionary:
	var open := _open(params)
	if not open["ok"]:
		return open
	var new_path := String(params.get("new_path", ""))
	if not _is_tileset_path(new_path):
		return _bad(MCPDataUtil.parse_error("new_path must be a res:// path ending in .tres or .res"))
	if FileAccess.file_exists(new_path):
		return _fail("ALREADY_EXISTS", "file already exists: %s" % new_path)
	DirAccess.make_dir_recursive_absolute(new_path.get_base_dir())
	var err := DirAccess.copy_absolute(ProjectSettings.globalize_path(open["path"]), ProjectSettings.globalize_path(new_path))
	if err != OK:
		return _fail("COPY_FAILED", "copy failed (code %d)" % err)
	return MCPDataUtil.ok({"path": new_path, "source": open["path"]})


func _delete(params: Dictionary) -> Dictionary:
	var open := _open(params)
	if not open["ok"]:
		return open
	var err := DirAccess.remove_absolute(ProjectSettings.globalize_path(open["path"]))
	if err != OK:
		return _fail("DELETE_FAILED", "delete failed (code %d)" % err)
	return MCPDataUtil.ok({"path": open["path"]})


# ---- atlas sources -------------------------------------------------------

func _source_add(params: Dictionary) -> Dictionary:
	var open := _open(params)
	if not open["ok"]:
		return open
	var added := _add_atlas(open["ts"] as TileSet, params)
	if not added["ok"]:
		return _bad(added)
	return _finish(open["ts"], open["path"], params,
		{"source_id": added["id"], "tiles_created": added["tiles"], "sources": (open["ts"] as TileSet).get_source_count()})


func _source_read(params: Dictionary) -> Dictionary:
	var open := _open(params)
	if not open["ok"]:
		return open
	var ts: TileSet = open["ts"]
	var a := _atlas(ts, params)
	if not a["ok"]:
		return a
	return MCPDataUtil.ok(_source_dict(a["source"] as TileSetAtlasSource, a["id"]))


func _source_update(params: Dictionary) -> Dictionary:
	var open := _open(params)
	if not open["ok"]:
		return open
	var ts: TileSet = open["ts"]
	var a := _atlas(ts, params)
	if not a["ok"]:
		return a
	var atlas: TileSetAtlasSource = a["source"]
	var sid: int = a["id"]
	# Validate everything before changing anything.
	var new_id := sid
	if params.has("new_id") and MCPDataUtil._is_num(params["new_id"]):
		new_id = int(params["new_id"])
		if new_id < 0:
			return _bad(MCPDataUtil.parse_error("new_id cannot be negative"))
		if new_id != sid and ts.has_source(new_id):
			return _fail("ALREADY_EXISTS", "source id %d is already in use" % new_id)
	var texture = atlas.texture
	if params.has("texture"):
		var t := _texture(params)
		if not t["ok"]:
			return _bad(t)
		texture = t["value"]
	var region := _opt_vec2i(params, "region_size", atlas.texture_region_size)
	var margins := _opt_vec2i(params, "margins", atlas.margins)
	var separation := _opt_vec2i(params, "separation", atlas.separation)
	for r in [region, margins, separation]:
		if not r["ok"]:
			return _bad(r)
	if region["value"].x <= 0 or region["value"].y <= 0:
		return _bad(MCPDataUtil.parse_error("region_size must be positive"))
	# Tiles that no longer fit the texture cannot be saved: Godot drops them
	# when the file is reloaded. Refuse the change unless the caller asks for
	# their removal.
	var lost: PackedVector2Array = atlas.get_tiles_to_be_removed_on_change(texture, margins["value"], separation["value"], region["value"])
	var clear := bool(params.get("clear_outside", false))
	if not lost.is_empty() and not clear:
		return _fail("INVALID_PARAMS", "%d tile(s) would fall outside the texture with these settings; pass clear_outside=true to remove them or keep a region size that fits" % lost.size())
	var before := atlas.get_tiles_count()
	atlas.texture = texture
	atlas.margins = margins["value"]
	atlas.separation = separation["value"]
	atlas.texture_region_size = region["value"]
	if params.has("use_texture_padding"):
		atlas.use_texture_padding = bool(params["use_texture_padding"])
	var removed := 0
	if clear and atlas.has_tiles_outside_texture():
		atlas.clear_tiles_outside_texture()
		removed = before - atlas.get_tiles_count()
	var data := {"source_id": new_id, "tiles": atlas.get_tiles_count()}
	if removed > 0:
		data["tiles_removed"] = removed
	if new_id != sid:
		ts.set_source_id(sid, new_id)
	return _finish(ts, open["path"], params, data)


func _source_remove(params: Dictionary) -> Dictionary:
	var open := _open(params)
	if not open["ok"]:
		return open
	var ts: TileSet = open["ts"]
	var a := _atlas(ts, params)
	if not a["ok"]:
		return a
	var tiles := (a["source"] as TileSetAtlasSource).get_tiles_count()
	ts.remove_source(a["id"])
	return _finish(ts, open["path"], params, {"removed_source_id": a["id"], "tiles_removed": tiles, "sources": ts.get_source_count()})


# ---- tiles ---------------------------------------------------------------

func _tiles_list(params: Dictionary) -> Dictionary:
	var open := _open(params)
	if not open["ok"]:
		return open
	var a := _atlas(open["ts"] as TileSet, params)
	if not a["ok"]:
		return a
	var atlas: TileSetAtlasSource = a["source"]
	var tiles: Array = []
	for t in atlas.get_tiles_count():
		tiles.append(_tile_summary(atlas, atlas.get_tile_id(t)))
	return MCPDataUtil.ok({"source_id": a["id"], "tiles": tiles, "count": tiles.size()})


func _tile_create(params: Dictionary) -> Dictionary:
	var open := _open(params)
	if not open["ok"]:
		return open
	var a := _atlas(open["ts"] as TileSet, params)
	if not a["ok"]:
		return a
	var atlas: TileSetAtlasSource = a["source"]
	var c := _coords(params)
	if not c["ok"]:
		return _bad(c)
	var coords: Vector2i = c["value"]
	var size := _size_params(params)
	if not size["ok"]:
		return _bad(size)
	if atlas.has_tile(coords):
		return _fail("ALREADY_EXISTS", "a tile already exists at (%d, %d)" % [coords.x, coords.y])
	if not _tile_fits(atlas, coords, size["value"], NO_TILE):
		return _fail("INVALID_PARAMS", "the %dx%d tile at (%d, %d) does not fit: cells lie outside the texture or are used by another tile" % [size["value"].x, size["value"].y, coords.x, coords.y])
	atlas.create_tile(coords, size["value"])
	return _finish(open["ts"], open["path"], params,
		{"coords": [coords.x, coords.y], "size": [size["value"].x, size["value"].y], "tiles": atlas.get_tiles_count()})


## Tile size in cells from w and h (both default to 1): positive integers.
func _size_params(params: Dictionary, default := Vector2i.ONE) -> Dictionary:
	var w = params.get("w", default.x)
	var h = params.get("h", default.y)
	for v in [w, h]:
		if not MCPDataUtil._is_num(v) or float(int(v)) != float(v) or int(v) <= 0:
			return MCPDataUtil.parse_error("w and h must be positive integers (size in cells)")
	return MCPDataUtil.parsed(Vector2i(int(w), int(h)))


func _tile_create_region(params: Dictionary) -> Dictionary:
	var open := _open(params)
	if not open["ok"]:
		return open
	var a := _atlas(open["ts"] as TileSet, params)
	if not a["ok"]:
		return a
	var atlas: TileSetAtlasSource = a["source"]
	var c := _coords(params)
	if not c["ok"]:
		return _bad(c)
	var w := int(params.get("w", 0))
	var h := int(params.get("h", 0))
	if w <= 0 or h <= 0:
		return _bad(MCPDataUtil.parse_error("w and h must be positive (cells)"))
	var created := _create_region_tiles(atlas, c["value"], Vector2i(w, h))
	return _finish(open["ts"], open["path"], params,
		{"created": created, "rect": [c["value"].x, c["value"].y, w, h], "tiles": atlas.get_tiles_count()})


func _tile_remove(params: Dictionary) -> Dictionary:
	var open := _open(params)
	if not open["ok"]:
		return open
	var a := _atlas(open["ts"] as TileSet, params)
	if not a["ok"]:
		return a
	var atlas: TileSetAtlasSource = a["source"]
	var c := _coords(params)
	if not c["ok"]:
		return _bad(c)
	if not atlas.has_tile(c["value"]):
		return _fail("NOT_FOUND", "no tile at (%d, %d) in this source" % [c["value"].x, c["value"].y])
	atlas.remove_tile(c["value"])
	return _finish(open["ts"], open["path"], params, {"tiles": atlas.get_tiles_count()})


func _tile_move(params: Dictionary) -> Dictionary:
	var open := _open(params)
	if not open["ok"]:
		return open
	var a := _atlas(open["ts"] as TileSet, params)
	if not a["ok"]:
		return a
	var atlas: TileSetAtlasSource = a["source"]
	var t := _tile(atlas, params, false)
	if not t["ok"]:
		return t
	var coords: Vector2i = t["coords"]
	var target := _coords(params, "new_x", "new_y")
	if not target["ok"]:
		return _bad(MCPDataUtil.parse_error("pass the new cell as new_x and new_y"))
	var new_coords: Vector2i = target["value"]
	var size := atlas.get_tile_size_in_atlas(coords)
	if params.has("w") or params.has("h"):
		var wanted := _size_params(params, size)
		if not wanted["ok"]:
			return _bad(wanted)
		size = wanted["value"]
	if new_coords == coords and size == atlas.get_tile_size_in_atlas(coords):
		return MCPDataUtil.ok({"moved": false, "note": "the tile is already there"})
	# The moving tile itself is the ignored one in the room check.
	if not atlas.has_room_for_tile(new_coords, size, atlas.get_tile_animation_columns(coords),
			atlas.get_tile_animation_separation(coords), atlas.get_tile_animation_frames_count(coords), coords):
		return _fail("INVALID_PARAMS", "the %dx%d tile does not fit at (%d, %d)" % [size.x, size.y, new_coords.x, new_coords.y])
	atlas.move_tile_in_atlas(coords, new_coords, size)
	return _finish(open["ts"], open["path"], params,
		{"coords": [new_coords.x, new_coords.y], "size": [size.x, size.y]})


func _tile_read(params: Dictionary) -> Dictionary:
	var open := _open(params)
	if not open["ok"]:
		return open
	var ts: TileSet = open["ts"]
	var a := _atlas(ts, params)
	if not a["ok"]:
		return a
	var atlas: TileSetAtlasSource = a["source"]
	var t := _tile(atlas, params)
	if not t["ok"]:
		return t
	var coords: Vector2i = t["coords"]
	var out := _tile_data_dict(ts, t["tile"] as TileData)
	out["source_id"] = a["id"]
	out["coords"] = [coords.x, coords.y]
	out["alt_id"] = t["alt"]
	out["size"] = MCPDataUtil.encode(atlas.get_tile_size_in_atlas(coords))
	if atlas.get_tile_animation_frames_count(coords) > 1:
		out["animation"] = _animation_dict(atlas, coords)
	return MCPDataUtil.ok(out)


func _tile_update(params: Dictionary) -> Dictionary:
	var open := _open(params)
	if not open["ok"]:
		return open
	var a := _atlas(open["ts"] as TileSet, params)
	if not a["ok"]:
		return a
	var t := _tile(a["source"] as TileSetAtlasSource, params)
	if not t["ok"]:
		return t
	var props = params.get("properties")
	if typeof(props) != TYPE_DICTIONARY:
		return _bad(MCPDataUtil.parse_error("properties must be an object"))
	# Godot only transforms alternative tiles; answer that here instead of
	# letting the engine refuse the property with a cryptic console error.
	props = (props as Dictionary).duplicate()
	var rejected: Array = []
	if int(t["alt"]) == 0:
		for pname in ["flip_h", "flip_v", "transpose"]:
			if (props as Dictionary).has(pname):
				(props as Dictionary).erase(pname)
				rejected.append({"property": pname, "error": "only alternative tiles can be transformed (use tileset.tile_add_alternative, or alt_id for an existing one)"})
	var result := MCPDataUtil.apply_properties(t["tile"] as TileData, props)
	var data := {"applied": result["applied"]}
	var failed: Array = rejected + (result["failed"] as Array)
	if not failed.is_empty():
		data["failed"] = failed
	return _finish(open["ts"], open["path"], params, data)


func _tile_set_animation(params: Dictionary) -> Dictionary:
	var open := _open(params)
	if not open["ok"]:
		return open
	var a := _atlas(open["ts"] as TileSet, params)
	if not a["ok"]:
		return a
	var atlas: TileSetAtlasSource = a["source"]
	var t := _tile(atlas, params, false)
	if not t["ok"]:
		return t
	var coords: Vector2i = t["coords"]
	var frames := int(params.get("frames_count", 1))
	if frames < 0:
		return _bad(MCPDataUtil.parse_error("frames_count cannot be negative"))
	if frames == 0:
		# Back to a plain single-frame tile.
		frames = 1
	elif not MCPDataUtil._is_num(params.get("frames_count")):
		return _bad(MCPDataUtil.parse_error("frames_count must be a number (0 removes the animation)"))
	var columns := int(params.get("columns", 0))
	if columns < 0:
		return _bad(MCPDataUtil.parse_error("columns cannot be negative"))
	var separation := _opt_vec2i(params, "separation", Vector2i.ZERO)
	if not separation["ok"]:
		return _bad(separation)
	var speed := atlas.get_tile_animation_speed(coords)
	if params.has("speed"):
		speed = float(params["speed"])
		if speed <= 0.0:
			return _bad(MCPDataUtil.parse_error("speed must be positive"))
	var mode := atlas.get_tile_animation_mode(coords)
	if params.has("mode"):
		var m := MCPDataUtil.parse_enum(ANIMATION_MODES, params["mode"], "mode")
		if not m["ok"]:
			return _bad(m)
		mode = m["value"]
	var durations: Array = []
	if params.has("frame_durations"):
		if typeof(params["frame_durations"]) != TYPE_ARRAY or (params["frame_durations"] as Array).size() != frames:
			return _bad(MCPDataUtil.parse_error("frame_durations must list one duration per frame (%d)" % frames))
		for d in params["frame_durations"]:
			if not MCPDataUtil._is_num(d) or float(d) < 0.0:
				return _bad(MCPDataUtil.parse_error("frame durations must be non-negative numbers"))
			durations.append(float(d))
	if frames > 1 and not atlas.has_room_for_tile(coords, atlas.get_tile_size_in_atlas(coords), columns, separation["value"], frames, coords):
		return _fail("INVALID_PARAMS", "%d frames of %d columns do not fit in the texture at (%d, %d)" % [frames, columns, coords.x, coords.y])
	atlas.set_tile_animation_columns(coords, 0 if frames == 1 else columns)
	atlas.set_tile_animation_separation(coords, Vector2i.ZERO if frames == 1 else separation["value"])
	atlas.set_tile_animation_frames_count(coords, frames)
	atlas.set_tile_animation_speed(coords, speed)
	atlas.set_tile_animation_mode(coords, mode)
	for i in durations.size():
		atlas.set_tile_animation_frame_duration(coords, i, durations[i])
	var data := {"animation": _animation_dict(atlas, coords)}
	return _finish(open["ts"], open["path"], params, data)


func _tile_add_alternative(params: Dictionary) -> Dictionary:
	var open := _open(params)
	if not open["ok"]:
		return open
	var a := _atlas(open["ts"] as TileSet, params)
	if not a["ok"]:
		return a
	var atlas: TileSetAtlasSource = a["source"]
	var t := _tile(atlas, params, false)
	if not t["ok"]:
		return t
	var coords: Vector2i = t["coords"]
	var alt := -1
	if params.has("alt_id") and MCPDataUtil._is_num(params["alt_id"]):
		alt = int(params["alt_id"])
		if alt <= 0:
			return _bad(MCPDataUtil.parse_error("alternative ids start at 1 (0 is the base tile)"))
		if atlas.has_alternative_tile(coords, alt):
			return _fail("ALREADY_EXISTS", "alternative %d already exists on this tile" % alt)
	var new_alt := atlas.create_alternative_tile(coords, alt)
	var td := atlas.get_tile_data(coords, new_alt)
	var applied := ["flip_h", "flip_v", "transpose"]
	td.flip_h = bool(params.get("flip_h", false))
	td.flip_v = bool(params.get("flip_v", false))
	td.transpose = bool(params.get("transpose", false))
	var data := {"alt_id": new_alt, "alternatives": atlas.get_alternative_tiles_count(coords)}
	if params.has("properties"):
		if typeof(params["properties"]) != TYPE_DICTIONARY:
			return _bad(MCPDataUtil.parse_error("properties must be an object"))
		var result := MCPDataUtil.apply_properties(td, params["properties"])
		applied.append_array(result["applied"])
		if not result["failed"].is_empty():
			data["failed"] = result["failed"]
	data["applied"] = applied
	return _finish(open["ts"], open["path"], params, data)


func _tile_remove_alternative(params: Dictionary) -> Dictionary:
	var open := _open(params)
	if not open["ok"]:
		return open
	var a := _atlas(open["ts"] as TileSet, params)
	if not a["ok"]:
		return a
	var atlas: TileSetAtlasSource = a["source"]
	var t := _tile(atlas, params, false)
	if not t["ok"]:
		return t
	var alt := int(params.get("alt_id", 0))
	if alt == 0:
		return _bad(MCPDataUtil.parse_error("the base tile (alt_id 0) cannot be removed; use tileset.tile_remove"))
	if not atlas.has_alternative_tile(t["coords"], alt):
		return _fail("NOT_FOUND", "tile has no alternative with id %d" % alt)
	atlas.remove_alternative_tile(t["coords"], alt)
	return _finish(open["ts"], open["path"], params, {"alternatives": atlas.get_alternative_tiles_count(t["coords"])})


func _tile_set_alternative_id(params: Dictionary) -> Dictionary:
	var open := _open(params)
	if not open["ok"]:
		return open
	var a := _atlas(open["ts"] as TileSet, params)
	if not a["ok"]:
		return a
	var atlas: TileSetAtlasSource = a["source"]
	var t := _tile(atlas, params)
	if not t["ok"]:
		return t
	var coords: Vector2i = t["coords"]
	if not params.has("new_id") or not MCPDataUtil._is_num(params["new_id"]):
		return _bad(MCPDataUtil.parse_error("new_id must be a number"))
	var new_id := int(params["new_id"])
	if new_id <= 0:
		return _bad(MCPDataUtil.parse_error("alternative ids start at 1"))
	if new_id != t["alt"] and atlas.has_alternative_tile(coords, new_id):
		return _fail("ALREADY_EXISTS", "alternative %d already exists on this tile" % new_id)
	atlas.set_alternative_tile_id(coords, t["alt"], new_id)
	return _finish(open["ts"], open["path"], params, {"alt_id": new_id})


# ---- layers ---------------------------------------------------------------

func _layer_add(params: Dictionary) -> Dictionary:
	var open := _open(params)
	if not open["ok"]:
		return open
	var ts: TileSet = open["ts"]
	var k := _kind(params)
	if not k["ok"]:
		return _bad(k)
	var kind: String = k["value"]
	var count := _layer_count(ts, kind)
	var position := count
	if params.has("position"):
		if not MCPDataUtil._is_num(params["position"]):
			return _bad(MCPDataUtil.parse_error("position must be the insertion index"))
		position = int(params["position"])
		if position < 0 or position > count:
			return _bad(MCPDataUtil.parse_error("position %d is out of range (the TileSet has %d %s layers)" % [position, count, kind]))
	if kind == "custom_data" and not params.has("name"):
		return _bad(MCPDataUtil.parse_error("a custom_data layer needs a name"))
	var prepared := _layer_prepare(ts, kind, count, params)
	if not prepared["ok"]:
		return _bad(prepared)
	match kind:
		"physics":
			ts.add_physics_layer(position)
		"occlusion":
			ts.add_occlusion_layer(position)
		"navigation":
			ts.add_navigation_layer(position)
		_:
			ts.add_custom_data_layer(position)
	var applied := _layer_apply(ts, kind, position, prepared["value"])
	return _finish(ts, open["path"], params, {"kind": kind, "index": position, "layers": _layer_count(ts, kind), "applied": applied})


func _layer_update(params: Dictionary) -> Dictionary:
	var open := _open(params)
	if not open["ok"]:
		return open
	var ts: TileSet = open["ts"]
	var k := _kind(params)
	if not k["ok"]:
		return _bad(k)
	var kind: String = k["value"]
	var i := _layer_index(ts, kind, params.get("layer"))
	if not i["ok"]:
		return _fail("NOT_FOUND", String(i["error"]))
	var prepared := _layer_prepare(ts, kind, i["value"], params)
	if not prepared["ok"]:
		return _bad(prepared)
	var applied := _layer_apply(ts, kind, i["value"], prepared["value"])
	return _finish(ts, open["path"], params, {"kind": kind, "index": i["value"], "applied": applied})


func _layer_remove(params: Dictionary) -> Dictionary:
	var open := _open(params)
	if not open["ok"]:
		return open
	var ts: TileSet = open["ts"]
	var k := _kind(params)
	if not k["ok"]:
		return _bad(k)
	var kind: String = k["value"]
	var i := _layer_index(ts, kind, params.get("layer"))
	if not i["ok"]:
		return _fail("NOT_FOUND", String(i["error"]))
	match kind:
		"physics":
			ts.remove_physics_layer(i["value"])
		"occlusion":
			ts.remove_occlusion_layer(i["value"])
		"navigation":
			ts.remove_navigation_layer(i["value"])
		_:
			ts.remove_custom_data_layer(i["value"])
	return _finish(ts, open["path"], params, {"kind": kind, "removed": i["value"], "layers": _layer_count(ts, kind)})


func _layer_move(params: Dictionary) -> Dictionary:
	var open := _open(params)
	if not open["ok"]:
		return open
	var ts: TileSet = open["ts"]
	var k := _kind(params)
	if not k["ok"]:
		return _bad(k)
	var kind: String = k["value"]
	var i := _layer_index(ts, kind, params.get("layer"))
	if not i["ok"]:
		return _fail("NOT_FOUND", String(i["error"]))
	var to := _layer_index(ts, kind, params.get("to"), "to")
	if not to["ok"]:
		return _bad(to)
	# The engine inserts at "to" and removes the old slot afterwards, so a
	# move towards the end would stop one slot short: ask for one past it.
	var arg := int(to["value"])
	if arg > int(i["value"]):
		arg += 1
	match kind:
		"physics":
			ts.move_physics_layer(i["value"], arg)
		"occlusion":
			ts.move_occlusion_layer(i["value"], arg)
		"navigation":
			ts.move_navigation_layer(i["value"], arg)
		_:
			ts.move_custom_data_layer(i["value"], arg)
	return _finish(ts, open["path"], params, {"kind": kind, "index": to["value"]})


# ---- per-tile data --------------------------------------------------------

func _tile_set_collision(params: Dictionary) -> Dictionary:
	var open := _open(params)
	if not open["ok"]:
		return open
	var ts: TileSet = open["ts"]
	var a := _atlas(ts, params)
	if not a["ok"]:
		return a
	var t := _tile(a["source"] as TileSetAtlasSource, params)
	if not t["ok"]:
		return t
	var layer := _physics_index(ts, params)
	if not layer["ok"]:
		return _or_bad(layer)
	var polys := _polygons(params.get("polygons", []))
	if not polys["ok"]:
		return _bad(polys)
	var td: TileData = t["tile"]
	td.set_collision_polygons_count(layer["value"], polys["value"].size())
	for i in polys["value"].size():
		var poly: Dictionary = polys["value"][i]
		td.set_collision_polygon_points(layer["value"], i, poly["points"])
		td.set_collision_polygon_one_way(layer["value"], i, poly["one_way"])
		td.set_collision_polygon_one_way_margin(layer["value"], i, poly["one_way_margin"])
	return _finish(ts, open["path"], params, {"polygons": td.get_collision_polygons_count(layer["value"])})


func _tile_add_collision(params: Dictionary) -> Dictionary:
	var open := _open(params)
	if not open["ok"]:
		return open
	var ts: TileSet = open["ts"]
	var a := _atlas(ts, params)
	if not a["ok"]:
		return a
	var t := _tile(a["source"] as TileSetAtlasSource, params)
	if not t["ok"]:
		return t
	var layer := _physics_index(ts, params)
	if not layer["ok"]:
		return layer
	var points := MCPDataUtil.parse_points(params.get("points", []))
	if not points["ok"]:
		return _bad(points)
	if points["value"].size() < 3:
		return _bad(MCPDataUtil.parse_error("a collision polygon needs at least 3 points"))
	var td: TileData = t["tile"]
	var index := td.get_collision_polygons_count(layer["value"])
	td.add_collision_polygon(layer["value"])
	td.set_collision_polygon_points(layer["value"], index, points["value"])
	td.set_collision_polygon_one_way(layer["value"], index, bool(params.get("one_way", false)))
	td.set_collision_polygon_one_way_margin(layer["value"], index, float(params.get("one_way_margin", 1.0)))
	return _finish(ts, open["path"], params, {"polygon_index": index, "polygons": td.get_collision_polygons_count(layer["value"])})


func _tile_remove_collision(params: Dictionary) -> Dictionary:
	var open := _open(params)
	if not open["ok"]:
		return open
	var ts: TileSet = open["ts"]
	var a := _atlas(ts, params)
	if not a["ok"]:
		return a
	var t := _tile(a["source"] as TileSetAtlasSource, params)
	if not t["ok"]:
		return t
	var layer := _physics_index(ts, params)
	if not layer["ok"]:
		return layer
	var td: TileData = t["tile"]
	var count := td.get_collision_polygons_count(layer["value"])
	if params.has("polygon_index"):
		if not MCPDataUtil._is_num(params["polygon_index"]) or int(params["polygon_index"]) < 0 or int(params["polygon_index"]) >= count:
			return _fail("NOT_FOUND", "polygon_index must be between 0 and %d" % maxi(count - 1, 0))
		td.remove_collision_polygon(layer["value"], int(params["polygon_index"]))
	else:
		td.set_collision_polygons_count(layer["value"], 0)
	return _finish(ts, open["path"], params, {"polygons": td.get_collision_polygons_count(layer["value"])})


func _tile_set_navigation(params: Dictionary) -> Dictionary:
	var open := _open(params)
	if not open["ok"]:
		return open
	var ts: TileSet = open["ts"]
	var a := _atlas(ts, params)
	if not a["ok"]:
		return a
	var t := _tile(a["source"] as TileSetAtlasSource, params)
	if not t["ok"]:
		return t
	var layer := _resource_index(ts, params, "layer", ts.get_navigation_layers_count(), "navigation")
	if not layer["ok"]:
		return layer
	var td: TileData = t["tile"]
	var outlines := _polygons(params.get("outlines", []))
	if not outlines["ok"]:
		return _bad(outlines)
	if outlines["value"].is_empty():
		td.set_navigation_polygon(layer["value"], null)
		return _finish(ts, open["path"], params, {"navigation": null})
	var nav := NavigationPolygon.new()
	var built := _navigation_from(outlines["value"], nav)
	if not built["ok"]:
		return _bad(built)
	td.set_navigation_polygon(layer["value"], nav)
	return _finish(ts, open["path"], params, {"navigation": _navigation_dict(nav)})


## Fill a NavigationPolygon from closed outlines: every outline is stored as
## such and triangulated with Geometry2D (each triangle becomes a polygon, as
## the editor's baking produces). Self-intersecting outlines are refused, and
## outlines are built independently, so one inside another is not a hole.
func _navigation_from(outlines: Array, nav: NavigationPolygon) -> Dictionary:
	var vertices := PackedVector2Array()
	for outline in outlines:
		var points: PackedVector2Array = outline["points"]
		var triangles := Geometry2D.triangulate_polygon(points)
		if triangles.is_empty():
			return MCPDataUtil.parse_error("an outline self-intersects or encloses no area; outlines must be simple closed loops")
		nav.add_outline(points)
		var first := vertices.size()
		vertices.append_array(points)
		nav.vertices = vertices
		for i in range(0, triangles.size(), 3):
			nav.add_polygon(PackedInt32Array([first + triangles[i], first + triangles[i + 1], first + triangles[i + 2]]))
	return MCPDataUtil.parsed(true)


func _tile_set_occluder(params: Dictionary) -> Dictionary:
	var open := _open(params)
	if not open["ok"]:
		return open
	var ts: TileSet = open["ts"]
	var a := _atlas(ts, params)
	if not a["ok"]:
		return a
	var t := _tile(a["source"] as TileSetAtlasSource, params)
	if not t["ok"]:
		return t
	var layer := _resource_index(ts, params, "layer", ts.get_occlusion_layers_count(), "occlusion")
	if not layer["ok"]:
		return layer
	var points := MCPDataUtil.parse_points(params.get("points", []))
	if not points["ok"]:
		return _bad(points)
	var td: TileData = t["tile"]
	if points["value"].is_empty():
		td.set_occluder(layer["value"], null)
		return _finish(ts, open["path"], params, {"occluder": null})
	if points["value"].size() < 3:
		return _bad(MCPDataUtil.parse_error("an occluder polygon needs at least 3 points"))
	var poly := OccluderPolygon2D.new()
	poly.polygon = points["value"]
	if params.has("cull_mode"):
		poly.cull_mode = int(params["cull_mode"])
	if params.has("polygon_mode"):
		poly.polygon_mode = int(params["polygon_mode"])
	td.set_occluder(layer["value"], poly)
	return _finish(ts, open["path"], params, {"occluder": {"points": _points_out(poly.polygon), "cull_mode": poly.cull_mode}})


func _tile_set_custom_data(params: Dictionary) -> Dictionary:
	var open := _open(params)
	if not open["ok"]:
		return open
	var ts: TileSet = open["ts"]
	var a := _atlas(ts, params)
	if not a["ok"]:
		return a
	var t := _tile(a["source"] as TileSetAtlasSource, params)
	if not t["ok"]:
		return t
	var layer := _custom_layer_index(ts, params)
	if not layer["ok"]:
		return _or_bad(layer)
	var vtype := ts.get_custom_data_layer_type(layer["value"])
	var value = params.get("value")
	if vtype == TYPE_OBJECT:
		var res_path := String(value)
		if not ResourceLoader.exists(res_path):
			return _bad(MCPDataUtil.parse_error("value must be the path of a resource"))
		value = load(res_path)
	elif not MCPDataUtil.type_matches(value, vtype):
		return _bad(MCPDataUtil.parse_error("value does not match the layer type %s" % type_string(vtype)))
	else:
		value = MCPDataUtil.decode_typed(value, vtype)
	(t["tile"] as TileData).set_custom_data_by_layer_id(layer["value"], value)
	return _finish(ts, open["path"], params, {"layer": ts.get_custom_data_layer_name(layer["value"]),
		"value": MCPDataUtil.encode(value)})


func _tile_clear_custom_data(params: Dictionary) -> Dictionary:
	var open := _open(params)
	if not open["ok"]:
		return open
	var ts: TileSet = open["ts"]
	var a := _atlas(ts, params)
	if not a["ok"]:
		return a
	var t := _tile(a["source"] as TileSetAtlasSource, params)
	if not t["ok"]:
		return t
	var layer := _custom_layer_index(ts, params)
	if not layer["ok"]:
		return _or_bad(layer)
	var td: TileData = t["tile"]
	var name := ts.get_custom_data_layer_name(layer["value"])
	# Storing null does not erase the entry: the engine keeps the slot and a
	# reload turns null into the type's default. Store that default directly
	# so the file reads the same before and after it is reloaded.
	var vtype := ts.get_custom_data_layer_type(layer["value"])
	var value = MCPDataUtil.type_default(vtype)
	td.set_custom_data_by_layer_id(layer["value"], value)
	return _finish(ts, open["path"], params, {"layer": name, "value": MCPDataUtil.encode(value),
		"custom_data": _tile_data_dict(ts, td)["custom_data"]})


# ---- patterns -------------------------------------------------------------

func _patterns_list(params: Dictionary) -> Dictionary:
	var open := _open(params)
	if not open["ok"]:
		return open
	var ts: TileSet = open["ts"]
	var patterns: Array = []
	for i in ts.get_patterns_count():
		patterns.append(_pattern_dict(ts.get_pattern(i), i))
	return MCPDataUtil.ok({"patterns": patterns, "count": patterns.size()})


func _pattern_add(params: Dictionary) -> Dictionary:
	var open := _open(params)
	if not open["ok"]:
		return open
	var ts: TileSet = open["ts"]
	var cells = params.get("cells")
	if typeof(cells) != TYPE_ARRAY or (cells as Array).is_empty():
		return _bad(MCPDataUtil.parse_error("cells must be a non-empty array"))
	var pattern := TileMapPattern.new()
	for c in cells:
		if typeof(c) != TYPE_DICTIONARY or not c.has_all(["x", "y", "source_id", "atlas_x", "atlas_y"]):
			return _bad(MCPDataUtil.parse_error("every cell needs x, y, source_id, atlas_x and atlas_y"))
		if not MCPDataUtil._is_num(c["x"]) or not MCPDataUtil._is_num(c["y"]) or not MCPDataUtil._is_num(c["source_id"]) \
				or not MCPDataUtil._is_num(c["atlas_x"]) or not MCPDataUtil._is_num(c["atlas_y"]):
			return _bad(MCPDataUtil.parse_error("x, y, source_id, atlas_x, atlas_y and alternative must be integers"))
		var sid := int(c["source_id"])
		if not ts.has_source(sid) or not (ts.get_source(sid) is TileSetAtlasSource):
			return _fail("NOT_FOUND", "the TileSet has no atlas source with id %d" % sid)
		var atlas := ts.get_source(sid) as TileSetAtlasSource
		var atlas_coords := Vector2i(int(c["atlas_x"]), int(c["atlas_y"]))
		var alt := int(c.get("alternative", 0))
		if not atlas.has_tile(atlas_coords) or not atlas.has_alternative_tile(atlas_coords, alt):
			return _fail("NOT_FOUND", "source %d has no tile at (%d, %d) with alternative %d" % [sid, atlas_coords.x, atlas_coords.y, alt])
		var cell := Vector2i(int(c["x"]), int(c["y"]))
		if float(cell.x) != float(c["x"]) or float(cell.y) != float(c["y"]):
			return _bad(MCPDataUtil.parse_error("pattern cell x and y must be integers"))
		if cell.x < 0 or cell.y < 0:
			return _bad(MCPDataUtil.parse_error("pattern cell x and y must be zero or positive"))
		if pattern.has_cell(cell):
			return _bad(MCPDataUtil.parse_error("cell (%d, %d) is listed twice" % [cell.x, cell.y]))
		pattern.set_cell(cell, sid, atlas_coords, alt)
	var index := ts.add_pattern(pattern, int(params.get("index", -1)))
	return _finish(ts, open["path"], params, {"index": index, "patterns": ts.get_patterns_count()})


func _pattern_remove(params: Dictionary) -> Dictionary:
	var open := _open(params)
	if not open["ok"]:
		return open
	var ts: TileSet = open["ts"]
	var count := ts.get_patterns_count()
	if not MCPDataUtil._is_num(params.get("index")) or int(params["index"]) < 0 or int(params["index"]) >= count:
		return _fail("NOT_FOUND", "index must be between 0 and %d (the TileSet has %d patterns)" % [maxi(count - 1, 0), count])
	ts.remove_pattern(int(params["index"]))
	return _finish(ts, open["path"], params, {"patterns": ts.get_patterns_count()})
