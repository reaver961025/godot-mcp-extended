@tool
class_name MCPPhysicsSuite
extends MCPExtension
## Physics tools: joints, PhysicsMaterial resources, collision layer names
## and 2D collision polygons. All tools live in the "physics" group.


const GROUP := "physics"
const GROUP_DESC := "Physics tools: joints, physics materials, collision layers and 2D shapes"
const GROUP_KW := ["physics", "joint", "pin", "hinge", "spring", "groove", "damped", "physics_material", "friction", "bounce", "collision", "layer", "polygon"]

const JOINTS_2D := ["PinJoint2D", "GrooveJoint2D", "DampedSpringJoint2D"]
const JOINTS_3D := ["PinJoint3D", "HingeJoint3D", "SliderJoint3D", "GrooveJoint3D", "ConeTwistJoint3D", "Generic6DOFJoint3D"]


func register(registry: MCPToolRegistry, _server: Node) -> void:
	var g := func(desc: String) -> MCPToolOptions:
		return MCPToolOptions.new().with_description(desc).with_group(GROUP, GROUP_DESC, GROUP_KW)

	registry.add("physics.joint_create", _joint_create, g.call("Add a physics joint node to the open scene (PinJoint2D, HingeJoint3D, ...). Position via {x,y(,z)}.")
		.with_schema({"type": "object", "properties": {
			"class_name": {"type": "string"}, "name": {"type": "string"},
			"parent": {"type": "string", "default": "."},
			"position": {"type": "object"}},
			"required": ["class_name"]}))
	registry.add("physics.joint_list", _joint_list, g.call("List joint nodes across project scenes (or one scene) with their parameters.").mark_read_only()
		.with_schema({"type": "object", "properties": {"scene": {"type": "string"}}}))
	registry.add("physics.joint_set_param", _joint_set_param, g.call("Set a parameter on a joint node in the open scene (e.g. softness, bias, angular_limit).")
		.with_schema({"type": "object", "properties": {
			"scene_node": {"type": "string", "description": "\"scene.tscn:Node/Path\""},
			"property": {"type": "string"}, "value": {}},
			"required": ["scene_node", "property"]}))
	registry.add("physics.joint_delete", _joint_delete, g.call("Delete a joint node from the open scene.")
		.mark_destructive().with_schema({"type": "object", "properties": {
			"scene_node": {"type": "string", "description": "joint node path in the open scene (\"Node/Path\")"}},
			"required": ["scene_node"]}))
	registry.add("physics.material_list", _material_list, g.call("List PhysicsMaterial resources (.tres) with friction and bounce.").mark_read_only()
		.with_schema({"type": "object", "properties": {"dir": {"type": "string", "default": "res://"}}}))
	registry.add("physics.material_read", _material_read, g.call("Read a PhysicsMaterial resource: friction, bounce, rough, absorbent.").mark_read_only()
		.with_schema({"type": "object", "properties": {"path": {"type": "string"}}, "required": ["path"]}))
	registry.add("physics.material_create", _material_create, g.call("Create a PhysicsMaterial resource (.tres) with friction and bounce.")
		.with_schema({"type": "object", "properties": {
			"path": {"type": "string"}, "friction": {"type": "number", "default": 1.0},
			"bounce": {"type": "number", "default": 0.0},
			"rough": {"type": "boolean", "default": true}, "absorbent": {"type": "boolean", "default": false}},
			"required": ["path"]}))
	registry.add("physics.collision_layers_read", _collision_layers, g.call("Read named collision layers and 2D/3D physics settings from project.godot.").mark_read_only()
		.with_schema({"type": "object", "properties": {}}))
	registry.add("physics.collision_polygon_set_points", _polygon_set_points, g.call("Set the polygon points of a CollisionPolygon2D node in the open scene from [[x,y], ...].")
		.with_schema({"type": "object", "properties": {
			"scene_node": {"type": "string"}, "points": {"type": "array", "items": {"type": "array", "items": {"type": "number"}}}},
			"required": ["scene_node", "points"]}))


## Parse "scene.tscn:Node/Path" into {scene, node}; empty scene means the
## open editor scene.
func _scene_node_ref(spec: String) -> Dictionary:
	if ":" in spec:
		var parts := spec.split(":", true, 1)
		return {"scene": parts[0], "node": parts[1]}
	return {"scene": "", "node": spec}


func _open_scene_root() -> Node:
	var edited := EditorInterface.get_edited_scene_root()
	if edited == null:
		return null
	return edited


func _joint_create(params: Dictionary) -> Dictionary:
	var cls := String(params.get("class_name", ""))
	if not (cls in JOINTS_2D or cls in JOINTS_3D):
		return MCPDataUtil.err("INVALID_PARAMS", "unknown joint class (2D: %s; 3D: %s)" % [", ".join(JOINTS_2D), ", ".join(JOINTS_3D)])
	var root := _open_scene_root()
	if root == null:
		return MCPDataUtil.err("NO_SCENE", "no scene is open in the editor")
	var parent := root.get_node_or_null(NodePath(String(params.get("parent", "."))))
	if parent == null:
		return MCPDataUtil.err("NODE_NOT_FOUND", "parent not found: %s" % params.get("parent", "."))
	var joint: Node = ClassDB.instantiate(cls)
	joint.name = String(params.get("name", cls))
	var pos: Dictionary = params.get("position", {})
	if cls.ends_with("2D"):
		joint.set("position", Vector2(float(pos.get("x", 0)), float(pos.get("y", 0))))
	else:
		joint.set("position", Vector3(float(pos.get("x", 0)), float(pos.get("y", 0)), float(pos.get("z", 0))))
	parent.add_child(joint)
	joint.owner = root
	return MCPDataUtil.ok({"class": cls, "name": String(joint.name),
		"scene": root.scene_file_path,
		"note": "created in the open scene; save it with scene.save"})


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


func _joint_summary(node: Node) -> Dictionary:
	var out := {"class": node.get_class()}
	var interesting := ["node_a", "node_b", "bias", "softness", "exclude_nodes_from_collision"]
	for p in node.get_property_list():
		var name := String(p.get("name", ""))
		var usage := int(p.get("usage", 0))
		if not name.begins_with("_") and name in interesting and usage & PropertyUsageFlags.PROPERTY_USAGE_STORAGE:
			out[name] = MCPDataUtil.encode(node.get(name))
	return out


func _joint_list(params: Dictionary) -> Dictionary:
	return _walk_scenes(params, func(root: Node, out: Array, scene: String) -> void:
		var stack: Array = [root]
		while not stack.is_empty():
			var n: Node = stack.pop_back()
			if n.is_class("Joint2D") or n.is_class("Joint3D"):
				var entry := _joint_summary(n)
				entry["scene"] = scene
				entry["path"] = String(root.get_path_to(n))
				entry["name"] = String(n.name)
				out.append(entry)
			for c in n.get_children():
				stack.push_back(c))


func _find_in_edited_scene(path: String) -> Node:
	var root := _open_scene_root()
	if root == null:
		return null
	return root.get_node_or_null(NodePath(path))


func _joint_set_param(params: Dictionary) -> Dictionary:
	var ref := _scene_node_ref(String(params.get("scene_node", "")))
	if ref["scene"] != "":
		return MCPDataUtil.err("INVALID_PARAMS", "joint_set_param works on the OPEN scene; pass just the node path")
	var node := _find_in_edited_scene(ref["node"])
	if node == null or not (node.is_class("Joint2D") or node.is_class("Joint3D")):
		return MCPDataUtil.err("NODE_NOT_FOUND", "joint not found in the open scene: %s" % ref["node"])
	var prop := String(params.get("property", ""))
	node.set(prop, MCPDataUtil.decode(params.get("value")))
	return MCPDataUtil.ok({"node": ref["node"], "property": prop,
		"value": MCPDataUtil.encode(node.get(prop))})


func _joint_delete(params: Dictionary) -> Dictionary:
	var ref := _scene_node_ref(String(params.get("scene_node", "")))
	if ref["scene"] != "":
		return MCPDataUtil.err("INVALID_PARAMS", "joint_delete works on the OPEN scene; pass just the node path")
	var node := _find_in_edited_scene(ref["node"])
	if node == null or not (node.is_class("Joint2D") or node.is_class("Joint3D")):
		return MCPDataUtil.err("NODE_NOT_FOUND", "joint not found in the open scene: %s" % ref["node"])
	var parent := node.get_parent()
	if parent == null:
		return MCPDataUtil.err("INVALID_PARAMS", "the joint is the scene root; delete the scene itself instead")
	var joint_class: String = node.get_class()
	parent.remove_child(node)
	node.queue_free()
	MCPSceneUtil.mark_unsaved()
	return MCPDataUtil.ok({"deleted": ref["node"], "class": joint_class,
		"parent": MCPSceneUtil.relative(parent)})


func _material_list(params: Dictionary) -> Dictionary:
	var files: Array = []
	MCPDataUtil.walk_files(String(params.get("dir", "res://")), [".tres"], files, 200)
	var out: Array = []
	for p in files:
		var res = MCPDataUtil.load_resource(p)
		if res != null and res is PhysicsMaterial:
			out.append({"path": p, "friction": res.friction, "bounce": res.bounce,
				"rough": res.rough, "absorbent": res.absorbent})
	return MCPDataUtil.ok({"materials": out, "count": out.size()})


func _material_read(params: Dictionary) -> Dictionary:
	var res = MCPDataUtil.load_resource(String(params.get("path", "")))
	if not (res is PhysicsMaterial):
		return MCPDataUtil.err("NOT_FOUND", "PhysicsMaterial not found")
	return MCPDataUtil.ok({"path": String(params.get("path", "")), "friction": res.friction,
		"bounce": res.bounce, "rough": res.rough, "absorbent": res.absorbent})


func _material_create(params: Dictionary) -> Dictionary:
	var path := String(params.get("path", ""))
	if not MCPDataUtil.valid_res_path(path):
		return MCPDataUtil.err("INVALID_PATH", "path must be res:// .tres")
	if FileAccess.file_exists(path):
		return MCPDataUtil.err("ALREADY_EXISTS", "file already exists: %s" % path)
	var mat := PhysicsMaterial.new()
	mat.friction = float(params.get("friction", 1.0))
	mat.bounce = float(params.get("bounce", 0.0))
	mat.rough = bool(params.get("rough", true))
	mat.absorbent = bool(params.get("absorbent", false))
	var e := ResourceSaver.save(mat, path)
	if e != OK:
		return MCPDataUtil.err("SAVE_FAILED", "save failed (code %d)" % e)
	return MCPDataUtil.ok({"path": path, "friction": mat.friction, "bounce": mat.bounce})


func _collision_layers(_params: Dictionary) -> Dictionary:
	var layers := {"2d_physics": {}, "3d_physics": {}, "2d_render": {}, "3d_render": {}}
	for kind in layers:
		for i in range(1, 33):
			var setting := "layer_names/%s/layer_%d" % [kind, i]
			if ProjectSettings.has_setting(setting):
				var name := String(ProjectSettings.get_setting(setting))
				if not name.is_empty():
					layers[kind][str(i)] = name
	var settings := {}
	for key in ["physics/common/physics_ticks_per_second", "physics/2d/default_gravity", "physics/3d/default_gravity"]:
		if ProjectSettings.has_setting(key):
			settings[key] = ProjectSettings.get_setting(key)
	return MCPDataUtil.ok({"layers": layers, "settings": settings})


func _polygon_set_points(params: Dictionary) -> Dictionary:
	var ref := _scene_node_ref(String(params.get("scene_node", "")))
	if ref["scene"] != "":
		return MCPDataUtil.err("INVALID_PARAMS", "works on the OPEN scene; pass just the node path")
	var node := _find_in_edited_scene(ref["node"])
	if node == null or not node.is_class("CollisionPolygon2D"):
		return MCPDataUtil.err("NODE_NOT_FOUND", "CollisionPolygon2D not found in the open scene: %s" % ref["node"])
	var points := PackedVector2Array()
	for pair in params.get("points", []):
		if typeof(pair) == TYPE_ARRAY and pair.size() >= 2:
			points.append(Vector2(float(pair[0]), float(pair[1])))
		elif typeof(pair) == TYPE_DICTIONARY:
			points.append(Vector2(float(pair.get("x", 0)), float(pair.get("y", 0))))
		else:
			return MCPDataUtil.err("INVALID_PARAMS", "points must be [[x,y], ...] or [{x,y}, ...]")
	node.set("polygon", points)
	return MCPDataUtil.ok({"node": ref["node"], "points": points.size()})
