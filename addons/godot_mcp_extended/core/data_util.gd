@tool
class_name MCPDataUtil
extends RefCounted
## Shared helpers for the data-oriented extension suites (domain, shader,
## tilemap, translation, ...). Static functions only; keep suites thin.


## Standard error envelope.
static func err(code: String, msg: String) -> Dictionary:
	return {"success": false, "error": msg, "code": code}


## Standard success envelope.
static func ok(data: Dictionary) -> Dictionary:
	data["success"] = true
	return data


## True when path is inside res:// and not an obviously wrong target.
static func valid_res_path(path: String) -> bool:
	return path.begins_with("res://") and not path.ends_with("/")


## Walk dir collecting files whose extension is in exts, res://-rooted.
static func walk_files(dir: String, exts: Array, out: Array, limit: int = 200) -> void:
	if out.size() >= limit:
		return
	var d := DirAccess.open(dir)
	if d == null:
		return
	d.list_dir_begin()
	var entry := d.get_next()
	while entry != "":
		if not entry.begins_with("."):
			var full := dir.path_join(entry)
			if d.current_is_dir():
				if full != "res://.godot":
					walk_files(full, exts, out, limit)
			else:
				for ext in exts:
					if entry.ends_with(ext):
						out.append(full)
						break
		if out.size() >= limit:
			return
		entry = d.get_next()


## Load a Resource with the standard error envelope.
static func load_resource(path: String) -> Variant:
	if not valid_res_path(path) or not ResourceLoader.exists(path):
		return null
	return load(path)


## JSON-safe encoding of engine variants (mirrors the runtime agent encoder).
static func encode(v) -> Variant:
	match typeof(v):
		TYPE_NIL:
			return null
		TYPE_VECTOR2, TYPE_VECTOR2I:
			return {"x": v.x, "y": v.y}
		TYPE_VECTOR3, TYPE_VECTOR3I:
			return {"x": v.x, "y": v.y, "z": v.z}
		TYPE_VECTOR4:
			return {"x": v.x, "y": v.y, "z": v.z, "w": v.w}
		TYPE_RECT2, TYPE_RECT2I:
			return {"x": v.position.x, "y": v.position.y, "w": v.size.x, "h": v.size.y}
		TYPE_COLOR:
			return {"r": v.r, "g": v.g, "b": v.b, "a": v.a}
		TYPE_QUATERNION:
			return {"x": v.x, "y": v.y, "z": v.z, "w": v.w}
		TYPE_TRANSFORM2D:
			return {"origin": encode(v.origin), "x_axis": encode(v.x), "y_axis": encode(v.y)}
		TYPE_TRANSFORM3D:
			return {"origin": encode(v.origin), "basis_x": encode(v.basis.x),
				"basis_y": encode(v.basis.y), "basis_z": encode(v.basis.z)}
		TYPE_NODE_PATH, TYPE_STRING_NAME, TYPE_CALLABLE, TYPE_SIGNAL:
			return String(v)
		TYPE_OBJECT:
			var obj := v as Object
			if obj == null:
				return null
			var res := obj as Resource
			if res != null:
				return {"class": obj.get_class(), "path": res.resource_path}
			var nd := obj as Node
			if nd != null:
				return {"class": obj.get_class(), "name": String(nd.name)}
			return {"class": obj.get_class()}
		TYPE_ARRAY, TYPE_PACKED_VECTOR2_ARRAY, TYPE_PACKED_VECTOR3_ARRAY, \
		TYPE_PACKED_COLOR_ARRAY, TYPE_PACKED_STRING_ARRAY, TYPE_PACKED_FLOAT32_ARRAY, \
		TYPE_PACKED_INT32_ARRAY, TYPE_PACKED_BYTE_ARRAY:
			var arr := []
			for item in v:
				arr.append(encode(item))
			return arr
		TYPE_DICTIONARY:
			var d := {}
			for k in v:
				d[String(k)] = encode(v[k])
			return d
		_:
			return v


## Decode JSON values into engine types ({x,y} -> Vector2, {r,g,b} -> Color...).
static func decode(v) -> Variant:
	match typeof(v):
		TYPE_DICTIONARY:
			var d: Dictionary = v
			if d.has("r") and d.has("g") and d.has("b"):
				return Color(d["r"], d["g"], d["b"], d.get("a", 1.0))
			if d.has("x") and d.has("y"):
				if d.has("z"):
					return Vector3(d["x"], d["y"], d["z"])
				return Vector2(d["x"], d["y"])
			return d
		TYPE_ARRAY:
			var arr := []
			for item in v:
				arr.append(decode(item))
			return arr
		_:
			return v


## Storage-serializable properties of a resource (same filter as the
## resources suite), JSON-encoded.
static func serializable(res: Resource) -> Dictionary:
	var out := {}
	for p in res.get_property_list():
		var name := String(p.get("name", ""))
		var usage := int(p.get("usage", 0))
		if name.begins_with("_") or usage & PropertyUsageFlags.PROPERTY_USAGE_CATEGORY \
				or not (usage & PropertyUsageFlags.PROPERTY_USAGE_STORAGE):
			continue
		if name in ["script", "resource_name", "resource_local_to_scene", "resource_path",
				"resource_scene_unique_id", "metadata"]:
			continue
		var v = res.get(name)
		if typeof(v) == TYPE_CALLABLE or typeof(v) == TYPE_SIGNAL:
			continue
		out[name] = encode(v)
	return out


## Parse a Godot ConfigFile/INI-style text into {section: {key: value}},
## without instantiating ConfigFile (works for .import/.gdextension).
static func parse_ini_text(text: String) -> Dictionary:
	var out := {}
	var section := ""
	for raw in text.split("\n"):
		var line := raw.strip_edges()
		if line.is_empty() or line.begins_with(";") or line.begins_with("#"):
			continue
		if line.begins_with("[") and line.ends_with("]"):
			section = line.substr(1, line.length() - 2)
			out[section] = {}
			continue
		var eq := line.find("=")
		if eq < 0:
			continue
		var key := line.substr(0, eq).strip_edges()
		var val := line.substr(eq + 1).strip_edges()
		if not section.is_empty():
			out[section][key] = val
	return out


## Serialize {section: {key: value}} back to ConfigFile text.
static func write_ini_text(data: Dictionary) -> String:
	var text := ""
	for section in data:
		text += "[%s]\n\n" % section
		for key in data[section]:
			text += "%s=%s\n" % [key, data[section][key]]
		text += "\n"
	return text
