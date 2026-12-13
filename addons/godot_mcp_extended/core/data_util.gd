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


# ---- JSON input parsing (tile suites and other grid-based tools) ---------
# Parsers answer {"ok": true, "value": v} or {"ok": false, "error": msg} so a
# handler can return the message as INVALID_PARAMS without aborting.

static func parsed(value) -> Dictionary:
	return {"ok": true, "value": value}


static func parse_error(msg: String) -> Dictionary:
	return {"ok": false, "error": msg}


static func _is_num(v) -> bool:
	return typeof(v) == TYPE_INT or typeof(v) == TYPE_FLOAT


## [x, y] or {x, y} -> Vector2i. Fractional numbers are refused, not truncated.
static func parse_vec2i(v, what := "coords") -> Dictionary:
	var r := parse_vec2(v, what)
	if not r["ok"]:
		return r
	var vec: Vector2 = r["value"]
	if vec.x != floorf(vec.x) or vec.y != floorf(vec.y):
		return parse_error("%s must contain integers" % what)
	return parsed(Vector2i(vec))


## [x, y] or {x, y} -> Vector2 (polygon points may be fractional).
static func parse_vec2(v, what := "coords") -> Dictionary:
	var x
	var y
	if typeof(v) == TYPE_DICTIONARY and v.has("x") and v.has("y"):
		x = v["x"]
		y = v["y"]
	elif typeof(v) == TYPE_ARRAY and v.size() >= 2:
		x = v[0]
		y = v[1]
	else:
		return parse_error("%s must be [x, y] or {x, y}" % what)
	if not _is_num(x) or not _is_num(y):
		return parse_error("%s must contain numbers" % what)
	return parsed(Vector2(float(x), float(y)))


## {x, y, w, h} or [x, y, w, h] -> Rect2i.
static func parse_recti(v) -> Dictionary:
	var n
	if typeof(v) == TYPE_DICTIONARY and v.has_all(["x", "y", "w", "h"]):
		n = [v["x"], v["y"], v["w"], v["h"]]
	elif typeof(v) == TYPE_ARRAY and v.size() >= 4:
		n = v.slice(0, 4)
	else:
		return parse_error("rect must be {x, y, w, h} or [x, y, w, h]")
	for i in n:
		if not _is_num(i):
			return parse_error("rect values must be numbers")
	return parsed(Rect2i(int(n[0]), int(n[1]), int(n[2]), int(n[3])))


## "#rrggbb", "#rrggbbaa", a CSS color name or {r, g, b[, a]} -> Color.
static func parse_color(v) -> Dictionary:
	if typeof(v) == TYPE_DICTIONARY and v.has_all(["r", "g", "b"]):
		if not _is_num(v["r"]) or not _is_num(v["g"]) or not _is_num(v["b"]):
			return parse_error("color components must be numbers")
		var alpha = v.get("a", 1.0)
		if not _is_num(alpha):
			return parse_error("color component a must be a number")
		return parsed(Color(float(v["r"]), float(v["g"]), float(v["b"]), float(alpha)))
	if typeof(v) != TYPE_STRING:
		return parse_error("color must be a hex string like #6ab04c, a color name or {r, g, b}")
	var text := String(v).strip_edges()
	if text.is_empty():
		return parse_error("color is empty")
	if text.begins_with("#") and not Color.html_is_valid(text):
		return parse_error("color must be #rrggbb or #rrggbbaa")
	# from_string accepts hex codes and the engine's named colors (any case,
	# spaces, "_" and "-" are ignored) and hands back the default when it
	# cannot parse the text.
	var rejected := Color(-1.0, -2.0, -3.0, -4.0)
	var color := Color.from_string(text, rejected)
	if color == rejected:
		return parse_error("unknown color: %s (use #rrggbb or a color name like red)" % text)
	return parsed(color)


## [[x, y], ...] or [{x, y}, ...] -> PackedVector2Array.
static func parse_points(v) -> Dictionary:
	if typeof(v) != TYPE_ARRAY:
		return parse_error("points must be an array of [x, y]")
	var out := PackedVector2Array()
	for p in v:
		var r := parse_vec2(p, "point")
		if not r["ok"]:
			return r
		out.append(r["value"])
	return parsed(out)


## [[x, y], ...] or [{x, y}, ...] -> Array[Vector2i]. A single [x, y] is
## accepted as a one-cell list.
static func parse_cells(v) -> Dictionary:
	var out: Array[Vector2i] = []
	if typeof(v) == TYPE_ARRAY and (v.is_empty() or typeof(v[0]) == TYPE_ARRAY or typeof(v[0]) == TYPE_DICTIONARY):
		for c in v:
			var r := parse_vec2i(c, "cell")
			if not r["ok"]:
				return r
			out.append(r["value"])
		return parsed(out)
	# A single [x, y] / {x, y} is a one-cell list.
	var single := parse_vec2i(v, "cell")
	if not single["ok"]:
		return single
	out.append(single["value"])
	return parsed(out)


## Variant type number for a type name used in custom-data layers ("int",
## "Vector2i", "color", ...); -1 when unknown. Numbers pass through.
static func variant_type(name) -> int:
	if _is_num(name):
		return int(name)
	var table := {
		"null": TYPE_NIL, "bool": TYPE_BOOL, "int": TYPE_INT, "float": TYPE_FLOAT,
		"string": TYPE_STRING, "vector2": TYPE_VECTOR2, "vector2i": TYPE_VECTOR2I,
		"rect2": TYPE_RECT2, "rect2i": TYPE_RECT2I, "vector3": TYPE_VECTOR3, "vector3i": TYPE_VECTOR3I,
		"vector4": TYPE_VECTOR4, "vector4i": TYPE_VECTOR4I, "color": TYPE_COLOR,
		"array": TYPE_ARRAY, "packedstringarray": TYPE_PACKED_STRING_ARRAY,
		"packedint32array": TYPE_PACKED_INT32_ARRAY, "packedint64array": TYPE_PACKED_INT64_ARRAY,
		"packedfloat32array": TYPE_PACKED_FLOAT32_ARRAY, "packedfloat64array": TYPE_PACKED_FLOAT64_ARRAY,
		"packedvector2array": TYPE_PACKED_VECTOR2_ARRAY, "packedvector3array": TYPE_PACKED_VECTOR3_ARRAY,
		"packedcolorarray": TYPE_PACKED_COLOR_ARRAY, "packedbytearray": TYPE_PACKED_BYTE_ARRAY,
		"transform2d": TYPE_TRANSFORM2D, "transform3d": TYPE_TRANSFORM3D, "dictionary": TYPE_DICTIONARY,
	}
	return int(table.get(String(name).to_lower(), -1))


## Value may be the enum number or one of the table's keys
## (case-insensitive: "square" or 0 for TILE_SHAPES).
static func parse_enum(table: Dictionary, v, what: String) -> Dictionary:
	if typeof(v) == TYPE_INT or typeof(v) == TYPE_FLOAT:
		return parsed(int(v))
	if typeof(v) == TYPE_STRING and table.has(String(v).to_lower()):
		return parsed(table[String(v).to_lower()])
	return parse_error("%s must be a number or one of: %s" % [what, ", ".join(table.keys())])


## Names of TileSet.CellNeighbor values 0-15, used for terrain peering bits.
const PEERING_NAMES := ["right_side", "right_corner", "bottom_right_side", "bottom_right_corner",
	"bottom_side", "bottom_corner", "bottom_left_side", "bottom_left_corner", "left_side", "left_corner",
	"top_left_side", "top_left_corner", "top_side", "top_corner", "top_right_side", "top_right_corner"]
const TILE_SHAPES := {"square": TileSet.TILE_SHAPE_SQUARE, "isometric": TileSet.TILE_SHAPE_ISOMETRIC,
	"half_offset_square": TileSet.TILE_SHAPE_HALF_OFFSET_SQUARE, "hexagon": TileSet.TILE_SHAPE_HEXAGON}
const TILE_LAYOUTS := {"stacked": TileSet.TILE_LAYOUT_STACKED, "stacked_offset": TileSet.TILE_LAYOUT_STACKED_OFFSET,
	"stairs_right": TileSet.TILE_LAYOUT_STAIRS_RIGHT, "stairs_down": TileSet.TILE_LAYOUT_STAIRS_DOWN,
	"diamond_right": TileSet.TILE_LAYOUT_DIAMOND_RIGHT, "diamond_down": TileSet.TILE_LAYOUT_DIAMOND_DOWN}
const TILE_OFFSET_AXES := {"horizontal": TileSet.TILE_OFFSET_AXIS_HORIZONTAL, "vertical": TileSet.TILE_OFFSET_AXIS_VERTICAL}
const TERRAIN_MODES := {"match_corners_and_sides": TileSet.TERRAIN_MODE_MATCH_CORNERS_AND_SIDES,
	"match_corners": TileSet.TERRAIN_MODE_MATCH_CORNERS, "match_sides": TileSet.TERRAIN_MODE_MATCH_SIDES}


## Peering directions a terrain mode uses for a tile shape. This is the rule
## of TileSet.is_valid_terrain_peering_bit_for_mode, which scripts cannot
## call: square tiles use 4 sides and 4 corners, isometric tiles call their
## diagonal neighbours "sides", hexagonal tiles have 6 of each.
static func valid_peering_names(shape: int, offset_axis: int, mode: int) -> Array:
	var sides: Array = []
	var corners: Array = []
	if shape == TileSet.TILE_SHAPE_SQUARE:
		sides = ["right_side", "bottom_side", "left_side", "top_side"]
		corners = ["bottom_right_corner", "bottom_left_corner", "top_left_corner", "top_right_corner"]
	elif shape == TileSet.TILE_SHAPE_ISOMETRIC:
		sides = ["bottom_right_side", "bottom_left_side", "top_left_side", "top_right_side"]
		corners = ["right_corner", "bottom_corner", "left_corner", "top_corner"]
	elif offset_axis == TileSet.TILE_OFFSET_AXIS_HORIZONTAL:
		sides = ["right_side", "bottom_right_side", "bottom_left_side", "left_side", "top_left_side", "top_right_side"]
		corners = ["bottom_right_corner", "bottom_corner", "bottom_left_corner", "top_left_corner", "top_corner", "top_right_corner"]
	else:
		sides = ["bottom_right_side", "bottom_side", "bottom_left_side", "top_left_side", "top_side", "top_right_side"]
		corners = ["right_corner", "bottom_right_corner", "bottom_left_corner", "left_corner", "top_left_corner", "top_right_corner"]
	var out: Array = []
	if mode != TileSet.TERRAIN_MODE_MATCH_CORNERS:
		out.append_array(sides)
	if mode != TileSet.TERRAIN_MODE_MATCH_SIDES:
		out.append_array(corners)
	return out


## Peering-bit name ("right_side", ...) for a TileSet.CellNeighbor value.
static func peering_name(bit: int) -> String:
	return PEERING_NAMES[bit] if bit >= 0 and bit < PEERING_NAMES.size() else str(bit)


## CellNeighbor value for a peering-bit name (case-insensitive, "-" and " "
## become "_"), or -1.
static func peering_bit(name) -> int:
	var key := String(name).to_lower().replace("-", "_").replace(" ", "_")
	return PEERING_NAMES.find(key)


## Decode a JSON value for assignment to a property whose declared Variant
## type is ptype (0 when unknown). {x, y} or [x, y] becomes the integer or
## float vector the property wants, {r, g, b} a Color, a plain Array becomes
## the property's packed array, and strings go through str_to_var only for
## non-string properties ("Vector2i(16, 16)" -> Vector2i while "grass" stays
## a String).
static func decode_typed(v, ptype: int) -> Variant:
	var decoded = decode(v)
	if typeof(decoded) == TYPE_ARRAY:
		decoded = _array_to_typed(decoded, ptype)
	elif typeof(decoded) == TYPE_DICTIONARY and decoded.has_all(["x", "y", "w", "h"]) \
			and (ptype == TYPE_RECT2 or ptype == TYPE_RECT2I):
		var r: Dictionary = decoded
		var rect := Rect2(float(r["x"]), float(r["y"]), float(r["w"]), float(r["h"]))
		decoded = Rect2i(rect) if ptype == TYPE_RECT2I else rect
	if typeof(decoded) == TYPE_VECTOR2:
		match ptype:
			TYPE_VECTOR2I:
				decoded = Vector2i(decoded)
			TYPE_VECTOR3:
				decoded = Vector3(decoded.x, decoded.y, 0.0)
			TYPE_VECTOR3I:
				decoded = Vector3i(int(decoded.x), int(decoded.y), 0)
			TYPE_VECTOR4:
				decoded = Vector4(decoded.x, decoded.y, 0.0, 0.0)
	elif typeof(decoded) == TYPE_VECTOR3 and ptype == TYPE_VECTOR3I:
		decoded = Vector3i(int(decoded.x), int(decoded.y), int(decoded.z))
	elif typeof(decoded) == TYPE_STRING and not ptype in [TYPE_STRING, TYPE_STRING_NAME, TYPE_NIL]:
		var literal = str_to_var(decoded)
		if literal != null:
			decoded = literal
	return decoded


static func _array_to_typed(arr: Array, ptype: int) -> Variant:
	match ptype:
		TYPE_VECTOR2, TYPE_VECTOR2I, TYPE_VECTOR3, TYPE_VECTOR3I, TYPE_VECTOR4, TYPE_VECTOR4I:
			if arr.size() < 2 or not _is_num(arr[0]):
				return arr
			var v := []
			for n in arr:
				if not _is_num(n):
					return arr
				v.append(float(n))
			while v.size() < 4:
				v.append(0.0)
			match ptype:
				TYPE_VECTOR2:
					return Vector2(v[0], v[1])
				TYPE_VECTOR2I:
					return Vector2i(int(v[0]), int(v[1]))
				TYPE_VECTOR3:
					return Vector3(v[0], v[1], v[2])
				TYPE_VECTOR3I:
					return Vector3i(int(v[0]), int(v[1]), int(v[2]))
				TYPE_VECTOR4:
					return Vector4(v[0], v[1], v[2], v[3])
				_:
					return Vector4i(int(v[0]), int(v[1]), int(v[2]), int(v[3]))
		TYPE_PACKED_BYTE_ARRAY:
			return PackedByteArray(arr)
		TYPE_PACKED_INT32_ARRAY:
			return PackedInt32Array(arr)
		TYPE_PACKED_INT64_ARRAY:
			return PackedInt64Array(arr)
		TYPE_PACKED_FLOAT32_ARRAY:
			return PackedFloat32Array(arr)
		TYPE_PACKED_FLOAT64_ARRAY:
			return PackedFloat64Array(arr)
		TYPE_PACKED_STRING_ARRAY:
			return PackedStringArray(arr)
		TYPE_PACKED_VECTOR2_ARRAY:
			return PackedVector2Array(arr)
		TYPE_PACKED_VECTOR3_ARRAY:
			return PackedVector3Array(arr)
		TYPE_PACKED_COLOR_ARRAY:
			return PackedColorArray(arr)
		_:
			return arr


## Set every entry of `properties` on `target` (property name -> JSON value).
## Returns {"applied": [names], "failed": [{property, error}]}: unknown
## properties and resource paths that cannot be loaded are reported, not
## ignored.
static func apply_properties(target: Object, properties) -> Dictionary:
	var applied := []
	var failed := []
	if typeof(properties) != TYPE_DICTIONARY:
		return {"applied": applied, "failed": failed, "error": "properties must be an object"}
	var types := {}
	for p in target.get_property_list():
		types[String(p.get("name", ""))] = int(p.get("type", 0))
	for name in properties:
		var pname := String(name)
		if not types.has(pname):
			failed.append({"property": pname, "error": "unknown property"})
			continue
		var ptype: int = types[pname]
		var value = properties[name]
		if ptype == TYPE_OBJECT and typeof(value) == TYPE_STRING:
			if not ResourceLoader.exists(String(value)):
				failed.append({"property": pname, "error": "resource not found: %s" % value})
				continue
			value = load(String(value))
		else:
			value = decode_typed(value, ptype)
		target.set(pname, value)
		var stored = target.get(pname)
		# Object.set() silently keeps the old value when the type does not
		# match, and some setters refuse a value outright (flip_h on a base
		# tile, an unsupported custom data type...). Only list a property as
		# applied when the object really holds the value now.
		if value != null and (not _same_kind(value, stored) or _differs(value, stored)):
			failed.append({"property": pname, "error": "the engine rejected the value (the property still holds %s)" % _shown(stored)})
			continue
		applied.append(pname)
	return {"applied": applied, "failed": failed}


## Default value of a Variant type (what a cleared custom data slot holds).
## Types without a meaningful default answer null.
static func type_default(ptype: int) -> Variant:
	match ptype:
		TYPE_BOOL:
			return false
		TYPE_INT:
			return 0
		TYPE_FLOAT:
			return 0.0
		TYPE_STRING:
			return ""
		TYPE_VECTOR2:
			return Vector2.ZERO
		TYPE_VECTOR2I:
			return Vector2i.ZERO
		TYPE_RECT2:
			return Rect2()
		TYPE_RECT2I:
			return Rect2i()
		TYPE_VECTOR3:
			return Vector3.ZERO
		TYPE_VECTOR3I:
			return Vector3i.ZERO
		TYPE_COLOR:
			return Color(0, 0, 0, 1)
		TYPE_ARRAY, TYPE_DICTIONARY:
			return [] if ptype == TYPE_ARRAY else {}
		_:
			return null


## True when a stored value is not the value that was assigned (floats are
## compared with a tolerance: 0.2 comes back as a 32-bit float).
static func _differs(a, b) -> bool:
	return JSON.stringify(_comparable(a)) != JSON.stringify(_comparable(b))


static func _comparable(v) -> Variant:
	match typeof(v):
		TYPE_INT, TYPE_FLOAT:
			return snappedf(float(v), 0.000001)
		TYPE_VECTOR2, TYPE_VECTOR2I:
			return [float(v.x), float(v.y)]
		TYPE_VECTOR3, TYPE_VECTOR3I:
			return [float(v.x), float(v.y), float(v.z)]
		TYPE_VECTOR4, TYPE_VECTOR4I:
			return [float(v.x), float(v.y), float(v.z), float(v.w)]
		TYPE_COLOR:
			return [v.r, v.g, v.b, v.a]
		TYPE_RECT2, TYPE_RECT2I:
			return [float(v.position.x), float(v.position.y), float(v.size.x), float(v.size.y)]
		TYPE_ARRAY, TYPE_PACKED_BYTE_ARRAY, TYPE_PACKED_INT32_ARRAY, TYPE_PACKED_INT64_ARRAY, \
		TYPE_PACKED_FLOAT32_ARRAY, TYPE_PACKED_FLOAT64_ARRAY, TYPE_PACKED_STRING_ARRAY, \
		TYPE_PACKED_VECTOR2_ARRAY, TYPE_PACKED_VECTOR3_ARRAY, TYPE_PACKED_COLOR_ARRAY:
			var out := []
			for item in v:
				out.append(_comparable(item))
			return out
		_:
			return str(v)


static func _shown(v) -> String:
	var text := str(v)
	return text if text.length() <= 80 else text.substr(0, 77) + "..."


## True when `value` is a valid assignment for a property of Variant type
## ptype (null always is).
static func type_matches(value, ptype: int) -> bool:
	if value == null:
		return true
	if typeof(value) == ptype or (_is_num(value) and ptype in [TYPE_INT, TYPE_FLOAT]):
		return true
	var text := [TYPE_STRING, TYPE_STRING_NAME]
	return typeof(value) in text and ptype in text


## True when a and b are interchangeable for a property assignment.
static func _same_kind(a, b) -> bool:
	if typeof(a) == typeof(b) or (_is_num(a) and _is_num(b)):
		return true
	var text := [TYPE_STRING, TYPE_STRING_NAME]
	if typeof(a) in text and typeof(b) in text:
		return true
	return typeof(a) == TYPE_NODE_PATH and typeof(b) in text
