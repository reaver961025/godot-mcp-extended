@tool
class_name MCPNavigationSuite
extends MCPExtension
## Navigation tools: NavigationRegion2D/3D nodes and NavigationMesh /
## NavigationPolygon resources. All tools live in the "navigation" group.


const GROUP := "navigation"
const GROUP_DESC := "Navigation tools: regions, navigation meshes and polygons"
const GROUP_KW := ["navigation", "navmesh", "nav", "region", "polygon", "agent", "pathfinding"]


func register(registry: MCPToolRegistry, _server: Node) -> void:
	var g := func(desc: String) -> MCPToolOptions:
		return MCPToolOptions.new().with_description(desc).with_group(GROUP, GROUP_DESC, GROUP_KW)

	registry.add("navigation.list_regions", _list_regions, g.call("List NavigationRegion2D/3D nodes across scenes (or one scene).").mark_read_only()
		.with_schema({"type": "object", "properties": {"scene": {"type": "string"}}}))
	registry.add("navigation.read_region", _read_region, g.call("Read a navigation region: navmesh vertices and polygon count.").mark_read_only()
		.with_schema({"type": "object", "properties": {
			"scene": {"type": "string"}, "node": {"type": "string"}},
			"required": ["scene", "node"]}))
	registry.add("navigation.read_mesh", _read_mesh, g.call("Read a NavigationMesh/NavigationPolygon resource: vertices and polygons.").mark_read_only()
		.with_schema({"type": "object", "properties": {"path": {"type": "string"}}, "required": ["path"]}))
	registry.add("navigation.create_mesh", _create_mesh, g.call("Create a NavigationMesh (3D) or NavigationPolygon (2D) resource (.tres) from vertices and polygon index lists.")
		.with_schema({"type": "object", "properties": {
			"path": {"type": "string"}, "dimension": {"type": "string", "enum": ["2d", "3d"], "default": "3d"},
			"vertices": {"type": "array", "items": {"type": "object"}, "description": "{x,y(,z)} points"},
			"polygons": {"type": "array", "items": {"type": "array", "items": {"type": "integer"}}}},
			"required": ["path"]}))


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


func _list_regions(params: Dictionary) -> Dictionary:
	return _walk_scenes(params, func(root: Node, out: Array, scene: String) -> void:
		var stack: Array = [root]
		while not stack.is_empty():
			var n: Node = stack.pop_back()
			if n.is_class("NavigationRegion2D") or n.is_class("NavigationRegion3D"):
				var entry := {"scene": scene, "path": String(root.get_path_to(n)),
					"name": String(n.name), "class": n.get_class(), "enabled": bool(n.get("enabled"))}
				var navmesh = n.get("navigation_polygon" if n.is_class("NavigationRegion2D") else "navigation_mesh")
				entry["navmesh"] = navmesh.resource_path if navmesh is Resource else null
				entry["polygons"] = _poly_count(navmesh)
				out.append(entry)
			for c in n.get_children():
				stack.push_back(c))


func _poly_count(navmesh) -> int:
	if navmesh == null:
		return 0
	if navmesh.has_method("get_polygon_count"):
		return navmesh.get_polygon_count()
	return 0


func _read_region(params: Dictionary) -> Dictionary:
	var scene_path := String(params.get("scene", ""))
	if not FileAccess.file_exists(scene_path):
		return MCPDataUtil.err("NOT_FOUND", "scene not found: %s" % scene_path)
	var packed := load(scene_path) as PackedScene
	if packed == null:
		return MCPDataUtil.err("INVALID_RESOURCE", "not a scene: %s" % scene_path)
	var root := packed.instantiate()
	var node := root.get_node_or_null(NodePath(String(params.get("node", ""))))
	if node == null or not (node.is_class("NavigationRegion2D") or node.is_class("NavigationRegion3D")):
		root.queue_free()
		return MCPDataUtil.err("NODE_NOT_FOUND", "navigation region not found at that path")
	var is2d := node.is_class("NavigationRegion2D")
	var navmesh = node.get("navigation_polygon" if is2d else "navigation_mesh")
	var out := {"scene": scene_path, "node": String(params.get("node", "")), "class": node.get_class()}
	if navmesh != null and navmesh is Resource:
		out["navmesh"] = _mesh_summary(navmesh)
	root.queue_free()
	return MCPDataUtil.ok(out)


func _mesh_summary(navmesh) -> Dictionary:
	var out := {"class": navmesh.get_class()}
	if navmesh is Resource and not String(navmesh.resource_path).is_empty():
		out["path"] = navmesh.resource_path
	var verts: Array = []
	if navmesh.has_method("get_vertices"):
		for v in navmesh.get_vertices():
			verts.append(MCPDataUtil.encode(v))
	out["vertices"] = verts
	out["polygon_count"] = _poly_count(navmesh)
	if navmesh is NavigationMesh:
		out["parsed_geometry_type"] = navmesh.parsed_geometry_type
		out["cell_size"] = navmesh.cell_size
	return out


func _read_mesh(params: Dictionary) -> Dictionary:
	var res = MCPDataUtil.load_resource(String(params.get("path", "")))
	if res == null or not (res is NavigationMesh or res is NavigationPolygon):
		return MCPDataUtil.err("NOT_FOUND", "navigation mesh resource not found")
	return MCPDataUtil.ok({"path": String(params.get("path", ""))}.merged(_mesh_summary(res)))


func _create_mesh(params: Dictionary) -> Dictionary:
	var path := String(params.get("path", ""))
	if not MCPDataUtil.valid_res_path(path):
		return MCPDataUtil.err("INVALID_PATH", "path must be res:// .tres")
	if FileAccess.file_exists(path):
		return MCPDataUtil.err("ALREADY_EXISTS", "file already exists: %s" % path)
	var dimension := String(params.get("dimension", "3d"))
	var navmesh: Resource = NavigationMesh.new() if dimension == "3d" else NavigationPolygon.new()
	var verts2 := PackedVector2Array()
	var verts3 := PackedVector3Array()
	for v in params.get("vertices", []):
		if dimension == "3d":
			verts3.append(Vector3(float(v.get("x", 0)), float(v.get("y", 0)), float(v.get("z", 0))))
		else:
			verts2.append(Vector2(float(v.get("x", 0)), float(v.get("y", 0))))
	var polygons: Array = []
	for poly in params.get("polygons", []):
		var idx: Array = []
		for i in poly:
			idx.append(int(i))
		polygons.append(idx)
	if dimension == "3d":
		navmesh.vertices = verts3
		for poly in polygons:
			navmesh.add_polygon(PackedInt32Array(poly))
	else:
		(navmesh as NavigationPolygon).vertices = verts2
		for poly in polygons:
			(navmesh as NavigationPolygon).add_polygon(PackedInt32Array(poly))
	var e := ResourceSaver.save(navmesh, path)
	if e != OK:
		return MCPDataUtil.err("SAVE_FAILED", "save failed (code %d)" % e)
	return MCPDataUtil.ok({"path": path, "class": navmesh.get_class(),
		"vertices": polygons.size() if polygons.size() > 0 else 0, "polygons": polygons.size()})
