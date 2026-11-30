@tool
class_name MCPTilemapSuite
extends MCPExtension
## TileMap tools: TileSet resources and TileMapLayer nodes in scenes.
## All tools live in the "tilemap" on-demand group.


const GROUP := "tilemap"
const GROUP_DESC := "TileMap tools: TileSet resources and TileMapLayer cells"
const GROUP_KW := ["tilemap", "tileset", "tiles", "layer", "cells", "atlas", "grid"]


func register(registry: MCPToolRegistry, _server: Node) -> void:
	var g := func(desc: String) -> MCPToolOptions:
		return MCPToolOptions.new().with_description(desc).with_group(GROUP, GROUP_DESC, GROUP_KW)

	registry.add("tileset.list", _tileset_list, g.call("List TileSet resources (.tres) with tile size and source count.").mark_read_only()
		.with_schema({"type": "object", "properties": {"dir": {"type": "string", "default": "res://"}}}))
	registry.add("tileset.read", _tileset_read, g.call("Read a TileSet: every source (atlas texture, tile size, physics layers).").mark_read_only()
		.with_schema({"type": "object", "properties": {"path": {"type": "string"}}, "required": ["path"]}))
	registry.add("tilemap.list", _tilemap_list, g.call("List TileMapLayer nodes across project scenes (or one scene).").mark_read_only()
		.with_schema({"type": "object", "properties": {"scene": {"type": "string"}}}))
	registry.add("tilemap.read", _tilemap_read, g.call("Read a TileMapLayer's used cells: coords with source/atlas/alternative ids.")
		.mark_read_only()
		.with_schema({"type": "object", "properties": {
			"scene": {"type": "string"}, "node": {"type": "string"}},
			"required": ["scene", "node"]}))
	registry.add("tilemap.stats", _tilemap_stats, g.call("Per-scene cell counts: how many used cells each TileMapLayer has.").mark_read_only()
		.with_schema({"type": "object", "properties": {"scene": {"type": "string"}}}))


func _tileset_list(params: Dictionary) -> Dictionary:
	var files: Array = []
	MCPDataUtil.walk_files(String(params.get("dir", "res://")), [".tres"], files, 200)
	var out: Array = []
	for p in files:
		var res = MCPDataUtil.load_resource(p)
		if res != null and res is TileSet:
			out.append({"path": p, "tile_size": MCPDataUtil.encode(res.tile_size),
				"sources": res.get_source_count()})
	return MCPDataUtil.ok({"tilesets": out, "count": out.size()})


func _tileset_read(params: Dictionary) -> Dictionary:
	var res = MCPDataUtil.load_resource(String(params.get("path", "")))
	if not (res is TileSet):
		return MCPDataUtil.err("NOT_FOUND", "TileSet not found")
	var ts := res as TileSet
	var sources := []
	for i in ts.get_source_count():
		var sid := ts.get_source_id(i)
		var src = ts.get_source(sid)
		var entry := {"id": sid, "class": src.get_class() if src != null else "null"}
		if src != null and src is TileSetAtlasSource:
			var atlas := src as TileSetAtlasSource
			var texture = atlas.texture
			entry["texture"] = texture.resource_path if texture != null else ""
			entry["tile_size"] = MCPDataUtil.encode(atlas.tile_size)
			entry["margins"] = MCPDataUtil.encode(atlas.margins)
			entry["separation"] = MCPDataUtil.encode(atlas.separation)
			if atlas.has_method("get_tiles_count"):
				entry["tiles"] = atlas.get_tiles_count()
		sources.append(entry)
	var physics_layers := []
	for i in ts.get_physics_layers_count():
		physics_layers.append({"collision_layer": ts.get_physics_layer_collision_layer(i),
			"collision_mask": ts.get_physics_layer_collision_mask(i)})
	return MCPDataUtil.ok({"path": String(params.get("path", "")), "tile_size": MCPDataUtil.encode(ts.tile_size),
		"sources": sources, "physics_layers": physics_layers})


func _walk_scenes(params: Dictionary, cb: Callable) -> Dictionary:
	var scene := String(params.get("scene", ""))
	var scenes: Array = []
	if scene != "":
		if not FileAccess.file_exists(scene):
			return MCPDataUtil.err("NOT_FOUND", "scene not found: %s" % scene)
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
			root.queue_free()
	return MCPDataUtil.ok({"results": out, "count": out.size()})


func _collect_layers(root: Node, out: Array, scene: String) -> void:
	var stack: Array = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n.is_class("TileMapLayer"):
			var layer := n as TileMapLayer
			var entry := {"scene": scene, "path": String(root.get_path_to(n)), "name": String(n.name),
				"enabled": layer.enabled if "enabled" in layer else true,
				"modulate": MCPDataUtil.encode(layer.modulate)}
			if layer.tile_set != null:
				entry["tileset"] = layer.tile_set.resource_path
			entry["cells"] = layer.get_used_cells().size()
			out.append(entry)
		for c in n.get_children():
			stack.push_back(c)


func _tilemap_list(params: Dictionary) -> Dictionary:
	return _walk_scenes(params, _collect_layers)


func _tilemap_stats(params: Dictionary) -> Dictionary:
	return _walk_scenes(params, func(root: Node, out: Array, scene: String) -> void:
		var stack: Array = [root]
		var total := 0
		while not stack.is_empty():
			var n: Node = stack.pop_back()
			if n.is_class("TileMapLayer"):
				total += (n as TileMapLayer).get_used_cells().size()
			for c in n.get_children():
				stack.push_back(c)
		out.append({"scene": scene, "total_cells": total}))


func _tilemap_read(params: Dictionary) -> Dictionary:
	var scene_path := String(params.get("scene", ""))
	if not FileAccess.file_exists(scene_path):
		return MCPDataUtil.err("NOT_FOUND", "scene not found: %s" % scene_path)
	var packed := load(scene_path) as PackedScene
	if packed == null:
		return MCPDataUtil.err("INVALID_RESOURCE", "not a scene: %s" % scene_path)
	var root := packed.instantiate()
	var node := root.get_node_or_null(NodePath(String(params.get("node", ""))))
	if node == null or not node.is_class("TileMapLayer"):
		root.queue_free()
		return MCPDataUtil.err("NODE_NOT_FOUND", "TileMapLayer not found at that path")
	var layer := node as TileMapLayer
	var cells := []
	for coords in layer.get_used_cells():
		cells.append({"coords": {"x": coords.x, "y": coords.y},
			"source_id": layer.get_cell_source_id(coords),
			"atlas_coords": MCPDataUtil.encode(layer.get_cell_atlas_coords(coords)),
			"alternative": layer.get_cell_alternative_tile(coords)})
	var out := {"scene": scene_path, "node": String(params.get("node", "")), "cells": cells,
		"count": cells.size()}
	root.queue_free()
	return MCPDataUtil.ok(out)
