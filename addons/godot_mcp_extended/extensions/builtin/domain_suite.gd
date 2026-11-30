@tool
class_name MCPDomainSuite
extends MCPExtension
## Domain data tools: Curve, Gradient, Path2D/3D curves, Skeleton3D,
## MultiMesh, ReflectionProbe and FastNoiseLite resources.
## All tools live in the "domain" on-demand group.


const GROUP := "domain"
const GROUP_DESC := "Domain data: curves, gradients, paths, skeletons, multimesh, probes and noise textures"
const GROUP_KW := ["domain", "curve", "gradient", "path", "skeleton", "multimesh", "probe", "noise", "fastnoiselite"]

const NOISE_TYPES := {"opensimplex2": FastNoiseLite.TYPE_SIMPLEX, "opensimplex2s": FastNoiseLite.TYPE_SIMPLEX_SMOOTH,
	"cellular": FastNoiseLite.TYPE_CELLULAR, "perlin": FastNoiseLite.TYPE_PERLIN,
	"valuecubic": FastNoiseLite.TYPE_VALUE_CUBIC, "value": FastNoiseLite.TYPE_VALUE}


func register(registry: MCPToolRegistry, _server: Node) -> void:
	var g := func(desc: String) -> MCPToolOptions:
		return MCPToolOptions.new().with_description(desc).with_group(GROUP, GROUP_DESC, GROUP_KW)

	registry.add("domain.curve_read", _curve_read, g.call("Read a Curve/Curve2D/Curve3D resource: points and ranges.").mark_read_only()
		.with_schema({"type": "object", "properties": {"path": {"type": "string"}}, "required": ["path"]}))
	registry.add("domain.curve_create", _curve_create, g.call("Create a Curve resource (.tres) from control points ({\"x\": time, \"y\": value} dicts).")
		.with_schema({"type": "object", "properties": {
			"path": {"type": "string"}, "points": {"type": "array", "items": {"type": "object"}},
			"min_value": {"type": "number", "default": 0.0}, "max_value": {"type": "number", "default": 1.0}},
			"required": ["path", "points"]}))
	registry.add("domain.gradient_read", _gradient_read, g.call("Read a Gradient resource: offsets and colors.").mark_read_only()
		.with_schema({"type": "object", "properties": {"path": {"type": "string"}}, "required": ["path"]}))
	registry.add("domain.gradient_create", _gradient_create, g.call("Create a Gradient resource (.tres) from stops: [{\"offset\": 0.0, \"color\": {\"r\":..,\"g\":..,\"b\":..}}].")
		.with_schema({"type": "object", "properties": {
			"path": {"type": "string"}, "stops": {"type": "array", "items": {"type": "object"}}},
			"required": ["path", "stops"]}))
	registry.add("domain.path_list", _path_list, g.call("List every Path2D/Path3D node across project scenes (or one scene).").mark_read_only()
		.with_schema({"type": "object", "properties": {
			"scene": {"type": "string", "description": "Limit to one scene path."}}}))
	registry.add("domain.path_read", _path_read, g.call("Read the curve of a Path2D/Path3D node in a scene: every control point.").mark_read_only()
		.with_schema({"type": "object", "properties": {
			"scene": {"type": "string"}, "node": {"type": "string"}},
			"required": ["scene", "node"]}))
	registry.add("domain.skeleton_read", _skeleton_read, g.call("Read a Skeleton3D node in a scene: bones with names, parents and rest transforms.").mark_read_only()
		.with_schema({"type": "object", "properties": {
			"scene": {"type": "string"}, "node": {"type": "string"}},
			"required": ["scene", "node"]}))
	registry.add("domain.multimesh_read", _multimesh_read, g.call("Read a MultiMeshInstance3D node: instance count, transform format and mesh summary.").mark_read_only()
		.with_schema({"type": "object", "properties": {
			"scene": {"type": "string"}, "node": {"type": "string"}},
			"required": ["scene", "node"]}))
	registry.add("domain.probe_read", _probe_read, g.call("Read a ReflectionProbe/LightmapProbe's storage properties from a scene.").mark_read_only()
		.with_schema({"type": "object", "properties": {
			"scene": {"type": "string"}, "node": {"type": "string"}},
			"required": ["scene", "node"]}))
	registry.add("domain.noise_create", _noise_create, g.call("Create a FastNoiseLite resource (.tres); noise_type is opensimplex2 | opensimplex2s | cellular | perlin | valuecubic | value.")
		.with_schema({"type": "object", "properties": {
			"path": {"type": "string"}, "seed": {"type": "integer", "default": 0},
			"noise_type": {"type": "string", "default": "opensimplex2"},
			"frequency": {"type": "number", "default": 0.01}},
			"required": ["path"]}))


## Instantiate a scene file and return {node, root, error}.
func _scene_node(params: Dictionary, klass: String = "") -> Dictionary:
	var scene_path := String(params.get("scene", ""))
	if not FileAccess.file_exists(scene_path):
		return {"error": MCPDataUtil.err("NOT_FOUND", "scene not found: %s" % scene_path)}
	var packed := load(scene_path) as PackedScene
	if packed == null:
		return {"error": MCPDataUtil.err("INVALID_RESOURCE", "not a scene: %s" % scene_path)}
	var root := packed.instantiate()
	var node := root
	var np := String(params.get("node", ""))
	if np != "":
		node = root.get_node_or_null(NodePath(np))
		if node == null:
			root.queue_free()
			return {"error": MCPDataUtil.err("NODE_NOT_FOUND", "node not found: %s" % np)}
	if klass != "" and not node.is_class(klass):
		root.queue_free()
		return {"error": MCPDataUtil.err("INVALID_NODE", "node is %s, expected %s" % [node.get_class(), klass])}
	return {"node": node, "root": root}


func _read_scenes(params: Dictionary, cb: Callable) -> Dictionary:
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


func _collect(root: Node, out: Array, scene: String, klasses: Array) -> void:
	var stack: Array = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		for k in klasses:
			if n.is_class(k):
				out.append({"scene": scene, "path": String(root.get_path_to(n)),
					"name": String(n.name), "class": n.get_class()})
				break
		for c in n.get_children():
			stack.push_back(c)


func _curve_read(params: Dictionary) -> Dictionary:
	var res = MCPDataUtil.load_resource(String(params.get("path", "")))
	if res == null:
		return MCPDataUtil.err("NOT_FOUND", "curve resource not found")
	if res is Curve:
		var points := []
		for i in res.point_count:
			points.append({"x": res.get_point_position(i).x, "y": res.get_point_position(i).y})
		return MCPDataUtil.ok({"class": "Curve", "points": points,
			"min_value": res.min_value, "max_value": res.max_value})
	if res is Curve2D or res is Curve3D:
		var pts := []
		for i in res.point_count:
			pts.append(MCPDataUtil.encode(res.get_point_position(i)))
		return MCPDataUtil.ok({"class": res.get_class(), "points": pts})
	return MCPDataUtil.err("INVALID_RESOURCE", "not a curve: %s" % res.get_class())


func _curve_create(params: Dictionary) -> Dictionary:
	var path := String(params.get("path", ""))
	if not MCPDataUtil.valid_res_path(path):
		return MCPDataUtil.err("INVALID_PATH", "path must be res:// .tres")
	if FileAccess.file_exists(path):
		return MCPDataUtil.err("ALREADY_EXISTS", "file already exists: %s" % path)
	var curve := Curve.new()
	curve.min_value = float(params.get("min_value", 0.0))
	curve.max_value = float(params.get("max_value", 1.0))
	for p in params.get("points", []):
		curve.add_point(Vector2(float(p.get("x", 0.0)), float(p.get("y", 0.0))))
	var e := ResourceSaver.save(curve, path)
	if e != OK:
		return MCPDataUtil.err("SAVE_FAILED", "save failed (code %d)" % e)
	return MCPDataUtil.ok({"path": path, "points": curve.point_count})


func _gradient_read(params: Dictionary) -> Dictionary:
	var res = MCPDataUtil.load_resource(String(params.get("path", "")))
	if not (res is Gradient):
		return MCPDataUtil.err("NOT_FOUND", "gradient resource not found")
	var stops := []
	for i in res.offsets.size():
		stops.append({"offset": res.offsets[i], "color": MCPDataUtil.encode(res.colors[i])})
	return MCPDataUtil.ok({"class": "Gradient", "stops": stops})


func _gradient_create(params: Dictionary) -> Dictionary:
	var path := String(params.get("path", ""))
	if not MCPDataUtil.valid_res_path(path):
		return MCPDataUtil.err("INVALID_PATH", "path must be res:// .tres")
	if FileAccess.file_exists(path):
		return MCPDataUtil.err("ALREADY_EXISTS", "file already exists: %s" % path)
	var offsets := PackedFloat32Array()
	var colors := PackedColorArray()
	for stop in params.get("stops", []):
		offsets.append(float(stop.get("offset", 0.0)))
		var c: Dictionary = stop.get("color", {})
		colors.append(Color(float(c.get("r", 0)), float(c.get("g", 0)), float(c.get("b", 0)), float(c.get("a", 1))))
	var gradient := Gradient.new()
	gradient.offsets = offsets
	gradient.colors = colors
	var e := ResourceSaver.save(gradient, path)
	if e != OK:
		return MCPDataUtil.err("SAVE_FAILED", "save failed (code %d)" % e)
	return MCPDataUtil.ok({"path": path, "stops": offsets.size()})


func _path_list(params: Dictionary) -> Dictionary:
	return _read_scenes(params, func(root: Node, out: Array, scene: String) -> void:
		_collect(root, out, scene, ["Path2D", "Path3D"]))


func _path_read(params: Dictionary) -> Dictionary:
	var r := _scene_node(params)
	if r.has("error"):
		return r["error"]
	var node: Node = r["node"]
	var curve = node.get("curve")
	if curve == null or not (curve is Curve2D or curve is Curve3D):
		r["root"].queue_free()
		return MCPDataUtil.err("INVALID_NODE", "node has no curve: %s" % node.get_class())
	var pts := []
	for i in curve.point_count:
		pts.append(MCPDataUtil.encode(curve.get_point_position(i)))
	var out := {"class": node.get_class(), "curve_class": curve.get_class(), "points": pts}
	r["root"].queue_free()
	return MCPDataUtil.ok(out)


func _skeleton_read(params: Dictionary) -> Dictionary:
	var r := _scene_node(params, "Skeleton3D")
	if r.has("error"):
		return r["error"]
	var skel := r["node"] as Skeleton3D
	var bones := []
	for i in skel.get_bone_count():
		var parent := skel.get_bone_parent(i)
		bones.append({
			"name": skel.get_bone_name(i),
			"parent": skel.get_bone_name(parent) if parent >= 0 else "",
			"rest": MCPDataUtil.encode(skel.get_bone_rest(i)),
		})
	r["root"].queue_free()
	return MCPDataUtil.ok({"class": "Skeleton3D", "bones": bones, "count": bones.size()})


func _multimesh_read(params: Dictionary) -> Dictionary:
	var r := _scene_node(params, "MultiMeshInstance3D")
	if r.has("error"):
		return r["error"]
	var inst: Node = r["node"]
	var mm = inst.get("multimesh")
	var out := {"class": "MultiMeshInstance3D"}
	if mm != null and mm is MultiMesh:
		out["instance_count"] = mm.instance_count
		out["transform_format"] = "3D" if mm.transform_format == MultiMesh.TRANSFORM_3D else "2D"
		var mesh = mm.mesh
		if mesh != null and mesh is Mesh:
			out["mesh"] = {"class": mesh.get_class(), "surface_count": mesh.get_surface_count()}
	r["root"].queue_free()
	return MCPDataUtil.ok(out)


func _probe_read(params: Dictionary) -> Dictionary:
	var r := _scene_node(params)
	if r.has("error"):
		return r["error"]
	var node: Node = r["node"]
	if not (node.is_class("ReflectionProbe") or node.is_class("LightmapProbe")):
		r["root"].queue_free()
		return MCPDataUtil.err("INVALID_NODE", "node is not a probe: %s" % node.get_class())
	var props := {}
	for p in node.get_property_list():
		var name := String(p.get("name", ""))
		var usage := int(p.get("usage", 0))
		if not name.begins_with("_") and usage & PropertyUsageFlags.PROPERTY_USAGE_STORAGE \
				and not (usage & PropertyUsageFlags.PROPERTY_USAGE_CATEGORY):
			var v = node.get(name)
			if typeof(v) != TYPE_OBJECT and typeof(v) != TYPE_CALLABLE and typeof(v) != TYPE_SIGNAL:
				props[name] = MCPDataUtil.encode(v)
	var out := {"class": node.get_class(), "properties": props}
	r["root"].queue_free()
	return MCPDataUtil.ok(out)


func _noise_create(params: Dictionary) -> Dictionary:
	var path := String(params.get("path", ""))
	if not MCPDataUtil.valid_res_path(path):
		return MCPDataUtil.err("INVALID_PATH", "path must be res:// .tres")
	if FileAccess.file_exists(path):
		return MCPDataUtil.err("ALREADY_EXISTS", "file already exists: %s" % path)
	var noise := FastNoiseLite.new()
	noise.seed = int(params.get("seed", 0))
	noise.frequency = float(params.get("frequency", 0.01))
	var ntype := String(params.get("noise_type", "opensimplex2")).to_lower()
	if not NOISE_TYPES.has(ntype):
		return MCPDataUtil.err("INVALID_PARAMS", "unknown noise_type (use %s)" % ", ".join(NOISE_TYPES.keys()))
	noise.noise_type = NOISE_TYPES[ntype]
	var e := ResourceSaver.save(noise, path)
	if e != OK:
		return MCPDataUtil.err("SAVE_FAILED", "save failed (code %d)" % e)
	return MCPDataUtil.ok({"path": path, "class": "FastNoiseLite", "noise_type": ntype, "seed": noise.seed})
