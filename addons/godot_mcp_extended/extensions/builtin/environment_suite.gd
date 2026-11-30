@tool
class_name MCPEnvironmentSuite
extends MCPExtension
## Environment tools: .tres environments, World3D environments in scenes.
## All tools live in the "environment" on-demand group.


const GROUP := "environment"
const GROUP_DESC := "Environment tools: read, create and tune Environment resources and scene worlds"
const GROUP_KW := ["environment", "world", "sky", "fog", "glow", "ambient", "ssao", "ssr", "gl_compatibility"]


func register(registry: MCPToolRegistry, _server: Node) -> void:
	var g := func(desc: String) -> MCPToolOptions:
		return MCPToolOptions.new().with_description(desc).with_group(GROUP, GROUP_DESC, GROUP_KW)

	registry.add("environment.list", _list, g.call("List Environment resources (.tres) and scenes with a World3D environment.").mark_read_only()
		.with_schema({"type": "object", "properties": {
			"dir": {"type": "string", "default": "res://"}, "limit": {"type": "integer", "default": 100}}}))
	registry.add("environment.read", _read, g.call("Read an Environment resource: every storage property.").mark_read_only()
		.with_schema({"type": "object", "properties": {"path": {"type": "string"}}, "required": ["path"]}))
	registry.add("environment.create", _create, g.call("Create an Environment resource (.tres) from a preset: basic | day | night | studio.")
		.with_schema({"type": "object", "properties": {
			"path": {"type": "string"}, "preset": {"type": "string", "default": "basic"}},
			"required": ["path"]}))
	registry.add("environment.set_param", _set_param, g.call("Set one storage property on an Environment resource and save (e.g. fog_enabled, glow_enabled).")
		.with_schema({"type": "object", "properties": {
			"path": {"type": "string"}, "property": {"type": "string"}, "value": {}},
			"required": ["path", "property", "value"]}))
	registry.add("environment.read_scene_world", _read_scene_world, g.call("Read the environment of a scene's World3D (environment + camera attributes).").mark_read_only()
		.with_schema({"type": "object", "properties": {"scene": {"type": "string"}}, "required": ["scene"]}))


func _list(_params: Dictionary) -> Dictionary:
	var limit := int(_params.get("limit", 100))
	var tres: Array = []
	MCPDataUtil.walk_files(String(_params.get("dir", "res://")), [".tres"], tres, limit)
	var envs: Array = []
	for path in tres:
		var res = MCPDataUtil.load_resource(path)
		if res != null and res is Environment:
			envs.append(path)
			if envs.size() >= limit:
				break
	var scenes: Array = []
	MCPDataUtil.walk_files("res://", [".tscn"], scenes, 100)
	var with_world: Array = []
	for s in scenes:
		var packed := load(s) as PackedScene
		if packed == null:
			continue
		var root := packed.instantiate()
		if root is Node3D and root.get("world_3d") != null:
			var world = root.get("world_3d")
			if world is World3D and world.get("environment") != null:
				with_world.append(s)
		if root != null:
			root.queue_free()
	return MCPDataUtil.ok({"environments": envs, "scenes_with_environment": with_world})


func _read(params: Dictionary) -> Dictionary:
	var res = MCPDataUtil.load_resource(String(params.get("path", "")))
	if not (res is Environment):
		return MCPDataUtil.err("NOT_FOUND", "environment resource not found")
	return MCPDataUtil.ok({"path": String(params.get("path", "")), "class": "Environment",
		"properties": MCPDataUtil.serializable(res)})


const PRESETS := {
	"basic": {},
	"day": {"background_mode": 2, "ambient_light_source": 1, "ambient_light_energy": 1.0},
	"night": {"background_mode": 0, "ambient_light_source": 0, "ambient_light_energy": 0.1},
	"studio": {"background_mode": 1, "ambient_light_source": 0, "ambient_light_energy": 0.8, "glow_enabled": true},
}


func _create(params: Dictionary) -> Dictionary:
	var path := String(params.get("path", ""))
	if not MCPDataUtil.valid_res_path(path):
		return MCPDataUtil.err("INVALID_PATH", "path must be res:// .tres")
	if FileAccess.file_exists(path):
		return MCPDataUtil.err("ALREADY_EXISTS", "file already exists: %s" % path)
	var preset := String(params.get("preset", "basic"))
	if not PRESETS.has(preset):
		return MCPDataUtil.err("INVALID_PARAMS", "unknown preset (use %s)" % ", ".join(PRESETS.keys()))
	var env := Environment.new()
	for prop in PRESETS[preset]:
		env.set(prop, PRESETS[preset][prop])
	var e := ResourceSaver.save(env, path)
	if e != OK:
		return MCPDataUtil.err("SAVE_FAILED", "save failed (code %d)" % e)
	return MCPDataUtil.ok({"path": path, "class": "Environment", "preset": preset})


func _set_param(params: Dictionary) -> Dictionary:
	var path := String(params.get("path", ""))
	var res = MCPDataUtil.load_resource(path)
	if not (res is Environment):
		return MCPDataUtil.err("NOT_FOUND", "environment resource not found")
	var prop := String(params.get("property", ""))
	var value = MCPDataUtil.decode(params.get("value"))
	res.set(prop, value)
	var e := ResourceSaver.save(res, path)
	if e != OK:
		return MCPDataUtil.err("SAVE_FAILED", "save failed (code %d)" % e)
	return MCPDataUtil.ok({"path": path, "property": prop, "value": MCPDataUtil.encode(res.get(prop))})


func _read_scene_world(params: Dictionary) -> Dictionary:
	var scene_path := String(params.get("scene", ""))
	if not FileAccess.file_exists(scene_path):
		return MCPDataUtil.err("NOT_FOUND", "scene not found: %s" % scene_path)
	var packed := load(scene_path) as PackedScene
	if packed == null:
		return MCPDataUtil.err("INVALID_RESOURCE", "not a scene: %s" % scene_path)
	var root := packed.instantiate()
	if root == null:
		return MCPDataUtil.err("INVALID_RESOURCE", "scene failed to instantiate")
	var out := {"scene": scene_path}
	var world = root.get("world_3d") if root.get("world_3d") != null else null
	if world != null and world is World3D:
		var env = world.get("environment")
		out["environment"] = {"source": env.resource_path, "properties": MCPDataUtil.serializable(env)} if env != null else null
		var cam = world.get("camera_attributes")
		out["camera_attributes"] = {"source": cam.resource_path, "properties": MCPDataUtil.serializable(cam)} if cam != null else null
	else:
		out["note"] = "scene root is not Node3D or has no World3D"
	root.queue_free()
	return MCPDataUtil.ok(out)
