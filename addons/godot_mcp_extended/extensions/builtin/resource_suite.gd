@tool
class_name MCPResourceSuite
extends MCPExtension
## Resource (.tres/.res) tools: list, read, write, create materials/themes.
## All tools live in the "resources" on-demand group.


const GROUP := "resources"

const USABLE_CLASSES := "BaseMaterial3D, StandardMaterial3D, ORMMaterial3D, ShaderMaterial, Theme, Curve, Gradient, Curve2D, Curve3D, Font, LabelSettings, Environment, Sky, BoxShape3D, SphereShape3D, RectangleShape2D, CircleShape2D, PhysicsMaterial"


func register(registry: MCPToolRegistry, _server: Node) -> void:
	var g := func(desc: String) -> MCPToolOptions:
		return MCPToolOptions.new().with_description(desc).with_group(GROUP,
			"Resource tools: .tres/.res files, materials, themes and templates",
			["resource", "material", "theme", "tres", "curve", "gradient"])

	registry.add("resources.list", _list, g.call("List resource files (.tres/.res) under a directory with their resource class.")
		.mark_read_only()
		.with_schema({"type": "object", "properties": {"dir": {"type": "string", "default": "res://"}, "limit": {"type": "integer", "default": 100}}}))
	registry.add("resources.read", _read, g.call("Read a resource: class, script and every storage-serializable property.").mark_read_only()
		.with_schema({"type": "object", "properties": {"path": {"type": "string"}}, "required": ["path"]}))
	registry.add("resources.write", _write, g.call("Set properties on a resource and save it. String values are parsed with str_to_var, so pass e.g. `Vector3(1, 2, 3)` or `Color(1, 0, 0)`.")
		.with_schema({"type": "object", "properties": {
			"path": {"type": "string"}, "properties": {"type": "object", "description": "{name: value}"}},
			"required": ["path", "properties"]}))
	registry.add("resources.create", _create, g.call("Create a new resource file from a class name. Usable classes: %s." % USABLE_CLASSES)
		.with_schema({"type": "object", "properties": {
			"path": {"type": "string"}, "class_name": {"type": "string"}},
			"required": ["path", "class_name"]}))
	registry.add("resources.set_material_param", _set_material_param, g.call("Set a shader/base material parameter on a material resource and save it.")
		.with_schema({"type": "object", "properties": {
			"path": {"type": "string"}, "param": {"type": "string"}, "value": {}},
			"required": ["path", "param", "value"]}))
	registry.add("resources.read_theme", _read_theme, g.call("Read a Theme resource: types with their colors, fonts, font sizes and styles.").mark_read_only()
		.with_schema({"type": "object", "properties": {"path": {"type": "string"}}, "required": ["path"]}))


func _decode_value(v):
	if typeof(v) == TYPE_STRING:
		var parsed = str_to_var(v)
		return parsed if parsed != null else v
	if typeof(v) == TYPE_DICTIONARY:
		var d: Dictionary = v
		if d.has("x") and d.has("y"):
			if d.has("z"):
				return Vector3(d["x"], d["y"], d["z"])
			return Vector2(d["x"], d["y"])
		if d.has("r") and d.has("g") and d.has("b"):
			return Color(d["r"], d["g"], d["b"], d.get("a", 1.0))
	return v


func _values_equal(a, b) -> bool:
	# float32-backed storage rounds JSON float64 values: compare numerics
	# (and engine math types) with is_equal_approx, everything else exactly.
	if a is float or a is int:
		return is_equal_approx(float(a), float(b)) if b is float or b is int else false
	if a is Object and a.has_method("is_equal_approx") and b != null and typeof(a) == typeof(b):
		return a.is_equal_approx(b)
	return a == b


func _serializable_properties(res: Resource) -> Dictionary:
	var out := {}
	for p in res.get_property_list():
		var name := String(p.get("name", ""))
		var usage := int(p.get("usage", 0))
		if name.begins_with("_") or usage & PropertyUsageFlags.PROPERTY_USAGE_CATEGORY or not (usage & PropertyUsageFlags.PROPERTY_USAGE_STORAGE):
			continue
		if name == "script" or name == "resource_name" or name == "resource_local_to_scene" \
				or name == "resource_path" or name == "resource_scene_unique_id" or name == "metadata":
			continue
		var v = res.get(name)
		if v == null or typeof(v) == TYPE_OBJECT:
			var obj = v as Resource
			out[name] = {"class": obj.get_class(), "path": obj.resource_path} if obj != null else null
		elif typeof(v) == TYPE_CALLABLE or typeof(v) == TYPE_SIGNAL:
			continue
		else:
			out[name] = v
	return out


func _list(params: Dictionary) -> Dictionary:
	var dir := String(params.get("dir", "res://"))
	var limit := int(params.get("limit", 100))
	var out := []
	_walk(dir, out, limit)
	return {"success": true, "resources": out, "count": out.size()}


func _walk(dir: String, out: Array, limit: int) -> void:
	if out.size() >= limit:
		return
	var d := DirAccess.open(dir)
	if d == null:
		return
	d.list_dir_begin()
	var entry := d.get_next()
	while entry != "":
		if entry.begins_with("."):
			entry = d.get_next()
			continue
		var full := dir.path_join(entry)
		if d.current_is_dir():
			_walk(full, out, limit)
		elif entry.ends_with(".tres") or entry.ends_with(".res"):
			var cls := ""
			var res := load(full)
			if res != null:
				cls = res.get_class()
			out.append({"path": full, "class": cls})
			if out.size() >= limit:
				return
		entry = d.get_next()


func _read(params: Dictionary) -> Dictionary:
	var path := String(params.get("path", ""))
	if not ResourceLoader.exists(path):
		return {"success": false, "error": "resource not found: %s" % path, "code": "NOT_FOUND"}
	var res := load(path)
	if res == null or not (res is Resource):
		return {"success": false, "error": "not a resource: %s" % path, "code": "INVALID_RESOURCE"}
	return {
		"success": true,
		"path": path,
		"class": res.get_class(),
		"script": res.get_script().resource_path if res.get_script() != null else "",
		"properties": _serializable_properties(res),
	}


func _write(params: Dictionary) -> Dictionary:
	var path := String(params.get("path", ""))
	if not path.begins_with("res://") or path.ends_with("project.godot"):
		return {"success": false, "error": "invalid resource path", "code": "INVALID_PATH"}
	var res := load(path)
	if res == null or not (res is Resource):
		return {"success": false, "error": "resource not found: %s" % path, "code": "NOT_FOUND"}
	var props = params.get("properties")
	if typeof(props) != TYPE_DICTIONARY:
		return {"success": false, "error": "properties must be an object", "code": "INVALID_PARAMS"}
	var applied := []
	var failed := []
	for name in props:
		var v = _decode_value(props[name])
		res.set(name, v)
		if _values_equal(res.get(name), v):
			applied.append(name)
		else:
			failed.append(name)
	var err := ResourceSaver.save(res, path)
	if err != OK:
		return {"success": false, "error": "save failed (code %d)" % err, "code": "SAVE_FAILED"}
	var out := {"success": true, "path": path, "applied": applied}
	if not failed.is_empty():
		out["failed"] = failed
		out["note"] = "failing properties kept their previous value"
	return out


func _create(params: Dictionary) -> Dictionary:
	var path := String(params.get("path", ""))
	var cls := String(params.get("class_name", ""))
	if not path.begins_with("res://"):
		return {"success": false, "error": "invalid resource path", "code": "INVALID_PATH"}
	if not ClassDB.class_exists(cls) or not ClassDB.is_parent_class(cls, "Resource"):
		return {"success": false, "error": "not a Resource class: %s" % cls, "code": "UNKNOWN_CLASS"}
	if not ClassDB.can_instantiate(cls):
		return {"success": false, "error": "class is abstract: %s" % cls, "code": "UNKNOWN_CLASS"}
	if FileAccess.file_exists(path):
		return {"success": false, "error": "file already exists: %s" % path, "code": "ALREADY_EXISTS"}
	var res: Resource = ClassDB.instantiate(cls)
	var err := ResourceSaver.save(res, path)
	if err != OK:
		return {"success": false, "error": "save failed (code %d)" % err, "code": "SAVE_FAILED"}
	return {"success": true, "path": path, "class": cls}


func _set_material_param(params: Dictionary) -> Dictionary:
	var path := String(params.get("path", ""))
	var param := String(params.get("param", ""))
	if not ResourceLoader.exists(path):
		return {"success": false, "error": "material not found: %s" % path, "code": "NOT_FOUND"}
	var res := load(path)
	var value = _decode_value(params.get("value"))
	if res is ShaderMaterial:
		res.set_shader_parameter(param, value)
	elif res is BaseMaterial3D:
		res.set(param, value)
		if not _values_equal(res.get(param), value):
			return {"success": false, "error": "unknown material property: %s" % param, "code": "INVALID_PARAMS"}
	else:
		return {"success": false, "error": "not a material: %s" % res.get_class(), "code": "INVALID_RESOURCE"}
	var err := ResourceSaver.save(res, path)
	if err != OK:
		return {"success": false, "error": "save failed (code %d)" % err, "code": "SAVE_FAILED"}
	return {"success": true, "path": path, "param": param}


func _read_theme(params: Dictionary) -> Dictionary:
	var path := String(params.get("path", ""))
	if not ResourceLoader.exists(path):
		return {"success": false, "error": "theme not found: %s" % path, "code": "NOT_FOUND"}
	var theme := load(path) as Theme
	if theme == null:
		return {"success": false, "error": "not a Theme: %s" % path, "code": "INVALID_RESOURCE"}
	var types := []
	for type_name in theme.get_type_list():
		var entry := {"type": type_name, "colors": theme.get_color_list(type_name),
			"fonts": theme.get_font_list(type_name), "font_sizes": theme.get_font_size_list(type_name),
			"icons": theme.get_icon_list(type_name), "styles": theme.get_stylebox_list(type_name)}
		types.append(entry)
	return {"success": true, "path": path, "types": types, "default_font": theme.default_font.resource_path if theme.default_font != null else ""}
