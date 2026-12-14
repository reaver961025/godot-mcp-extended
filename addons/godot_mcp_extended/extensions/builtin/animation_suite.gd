@tool
class_name MCPAnimationSuite
extends MCPExtension
## Animation tools for AnimationPlayer nodes in the open scene.
## All tools live in the "animation" on-demand group and operate on the
## engine's native Animation/AnimationLibrary resources; call scene_save
## afterwards to persist the open scene.


const GROUP := "animation"


func register(registry: MCPToolRegistry, _server: Node) -> void:
	var g := func(desc: String) -> MCPToolOptions:
		return MCPToolOptions.new().with_description(desc).with_group(GROUP,
			"Animation tools for AnimationPlayer nodes (tracks, keyframes, libraries)",
			["animation", "anim", "keyframe", "track", "tween"])

	registry.add("animation.list", _list, g.call("List animations of an AnimationPlayer in the open scene (libraries, autoplay, current).").mark_read_only()
		.with_schema({"type": "object", "properties": {"player_path": {"type": "string"}}, "required": ["player_path"]}))
	registry.add("animation.read", _read, g.call("Read one animation: length, loop mode, step and every track with its keys.").mark_read_only()
		.with_schema({"type": "object", "properties": {"player_path": {"type": "string"}, "animation": {"type": "string"}}, "required": ["player_path", "animation"]}))
	registry.add("animation.create", _create, g.call("Create an empty animation in a library (default library when omitted).")
		.with_schema({"type": "object", "properties": {
			"player_path": {"type": "string"}, "animation": {"type": "string"},
			"library": {"type": "string", "default": ""},
			"length": {"type": "number", "default": 1.0},
			"loop": {"type": "boolean", "default": false}},
			"required": ["player_path", "animation"]}))
	registry.add("animation.add_track", _add_track, g.call("Add a track to an animation. track_type: value, position_3d, rotation_3d, scale_3d, blend_shape, method, bezier, audio, animation. Track path is <node>:<property> for value tracks.")
		.with_schema({"type": "object", "properties": {
			"player_path": {"type": "string"}, "animation": {"type": "string"},
			"track_type": {"type": "string"}, "node_path": {"type": "string"},
			"property": {"type": "string", "description": "Sub-property, e.g. position:x (value tracks)"}},
			"required": ["player_path", "animation", "track_type", "node_path"]}))
	registry.add("animation.set_keyframe", _set_keyframe, g.call("Insert a keyframe: value tracks take `value` (decoded from x/y or r/g/b dicts); method tracks take `method` (+ optional `args`).")
		.with_schema({"type": "object", "properties": {
			"player_path": {"type": "string"}, "animation": {"type": "string"},
			"track_index": {"type": "integer"}, "time": {"type": "number"},
			"value": {}, "method": {"type": "string"}, "args": {"type": "array"}},
			"required": ["player_path", "animation", "track_index", "time"]}))
	registry.add("animation.remove_keyframe", _remove_keyframe, g.call("Remove one keyframe of a track: by key index, or every key at a given time (the closest key within 0.001s).").mark_destructive()
		.with_schema({"type": "object", "properties": {
			"player_path": {"type": "string"}, "animation": {"type": "string"},
			"track_index": {"type": "integer"},
			"key_index": {"type": "integer", "description": "key position in the track (0..keys-1)"},
			"time": {"type": "number", "description": "alternative to key_index: remove the key at this time"}},
			"required": ["player_path", "animation", "track_index"]}))
	registry.add("animation.remove_track", _remove_track, g.call("Remove a track (and its keys) from an animation.").mark_destructive()
		.with_schema({"type": "object", "properties": {"player_path": {"type": "string"}, "animation": {"type": "string"}, "track_index": {"type": "integer"}}, "required": ["player_path", "animation", "track_index"]}))
	registry.add("animation.set_param", _set_param, g.call("Update animation settings: length (seconds), loop_mode (0=none, 1=linear, 2=pingpong), step (snap interval).")
		.with_schema({"type": "object", "properties": {
			"player_path": {"type": "string"}, "animation": {"type": "string"},
			"length": {"type": "number"}, "loop_mode": {"type": "integer"}, "step": {"type": "number"}},
			"required": ["player_path", "animation"]}))
	registry.add("animation.remove", _remove, g.call("Remove an animation from its library.").mark_destructive()
		.with_schema({"type": "object", "properties": {"player_path": {"type": "string"}, "animation": {"type": "string"}}, "required": ["player_path", "animation"]}))


func _player(params: Dictionary) -> Dictionary:
	var root := EditorInterface.get_edited_scene_root()
	if root == null:
		return {}
	var player := root.get_node_or_null(NodePath(String(params.get("player_path", ""))))
	if player == null or not (player is AnimationPlayer):
		return {}
	return {"root": root, "player": player}


func _mark() -> void:
	EditorInterface.mark_scene_as_unsaved()


func _track_type_from_string(t: String) -> int:
	match t:
		"value": return Animation.TrackType.TYPE_VALUE
		"position_3d": return Animation.TrackType.TYPE_POSITION_3D
		"rotation_3d": return Animation.TrackType.TYPE_ROTATION_3D
		"scale_3d": return Animation.TrackType.TYPE_SCALE_3D
		"blend_shape": return Animation.TrackType.TYPE_BLEND_SHAPE
		"method": return Animation.TrackType.TYPE_METHOD
		"bezier": return Animation.TrackType.TYPE_BEZIER
		"audio": return Animation.TrackType.TYPE_AUDIO
		"animation": return Animation.TrackType.TYPE_ANIMATION
	return -1


func _decode(v):
	if typeof(v) == TYPE_DICTIONARY:
		var d: Dictionary = v
		if d.has("x") and d.has("y"):
			if d.has("z"):
				if d.has("w"):
					return Vector4(d["x"], d["y"], d["z"], d["w"])
				return Vector3(d["x"], d["y"], d["z"])
			return Vector2(d["x"], d["y"])
		if d.has("r") and d.has("g") and d.has("b"):
			return Color(d["r"], d["g"], d["b"], d.get("a", 1.0))
	return v


func _list(params: Dictionary) -> Dictionary:
	var ctx := _player(params)
	if ctx.is_empty():
		return {"success": false, "error": "AnimationPlayer not found in open scene", "code": "NOT_FOUND"}
	var player: AnimationPlayer = ctx["player"]
	var libraries := []
	for lib_name in player.get_animation_library_list():
		var lib := player.get_animation_library(lib_name)
		var anims := []
		for a in lib.get_animation_list():
			anims.append(a)
		libraries.append({"name": lib_name, "animations": anims})
	return {
		"success": true,
		"animations": player.get_animation_list(),
		"libraries": libraries,
		"autoplay": player.autoplay,
		"current": player.current_animation,
	}


func _read(params: Dictionary) -> Dictionary:
	var ctx := _player(params)
	if ctx.is_empty():
		return {"success": false, "error": "AnimationPlayer not found in open scene", "code": "NOT_FOUND"}
	var player: AnimationPlayer = ctx["player"]
	var name := String(params.get("animation", ""))
	if not player.has_animation(name):
		return {"success": false, "error": "animation not found: %s" % name, "code": "NOT_FOUND"}
	var anim := player.get_animation(name)
	var tracks := []
	for i in anim.get_track_count():
		var t := {
			"index": i,
			"type": anim.track_get_type(i),
			"path": String(anim.track_get_path(i)),
			"enabled": anim.track_is_enabled(i),
			"keys": anim.track_get_key_count(i),
		}
		var keys := []
		for k in anim.track_get_key_count(i):
			var key := {"time": anim.track_get_key_time(i, k)}
			match anim.track_get_type(i):
				Animation.TrackType.TYPE_METHOD:
					key["method"] = anim.method_track_get_name(i, k)
					key["args"] = anim.method_track_get_params(i, k)
				Animation.TrackType.TYPE_VALUE:
					key["value"] = anim.track_get_key_value(i, k)
				Animation.TrackType.TYPE_POSITION_3D:
					key["value"] = anim.position_track_interpolate(i, key["time"])
				Animation.TrackType.TYPE_ROTATION_3D:
					key["value"] = anim.rotation_track_interpolate(i, key["time"])
				Animation.TrackType.TYPE_SCALE_3D:
					key["value"] = anim.scale_track_interpolate(i, key["time"])
				Animation.TrackType.TYPE_BEZIER:
					key["value"] = anim.bezier_track_interpolate(i, key["time"])
			keys.append(key)
		t["key_data"] = keys
		tracks.append(t)
	return {
		"success": true,
		"animation": name,
		"length": anim.length,
		"loop_mode": anim.loop_mode,
		"step": anim.step,
		"tracks": tracks,
	}


func _create(params: Dictionary) -> Dictionary:
	var ctx := _player(params)
	if ctx.is_empty():
		return {"success": false, "error": "AnimationPlayer not found in open scene", "code": "NOT_FOUND"}
	var player: AnimationPlayer = ctx["player"]
	var name := String(params.get("animation", ""))
	if name.is_empty():
		return {"success": false, "error": "empty animation name", "code": "INVALID_PARAMS"}
	var lib_name := String(params.get("library", ""))
	var lib: AnimationLibrary
	if player.get_animation_library_list().has(lib_name):
		lib = player.get_animation_library(lib_name)
	else:
		lib = AnimationLibrary.new()
		var err := player.add_animation_library(lib_name, lib)
		if err != OK:
			return {"success": false, "error": "add library failed (code %d)" % err, "code": "FAILED"}
	if lib.has_animation(name):
		return {"success": false, "error": "animation already exists", "code": "ALREADY_EXISTS"}
	var anim := Animation.new()
	anim.length = float(params.get("length", 1.0))
	if bool(params.get("loop", false)):
		anim.loop_mode = Animation.LoopMode.LOOP_LINEAR
	var err := lib.add_animation(name, anim)
	if err != OK:
		return {"success": false, "error": "add animation failed (code %d)" % err, "code": "FAILED"}
	_mark()
	return {"success": true, "animation": name, "library": lib_name}


func _add_track(params: Dictionary) -> Dictionary:
	var ctx := _player(params)
	if ctx.is_empty():
		return {"success": false, "error": "AnimationPlayer not found in open scene", "code": "NOT_FOUND"}
	var player: AnimationPlayer = ctx["player"]
	var name := String(params.get("animation", ""))
	if not player.has_animation(name):
		return {"success": false, "error": "animation not found: %s" % name, "code": "NOT_FOUND"}
	var anim := player.get_animation(name)
	var type := _track_type_from_string(String(params.get("track_type", "")))
	if type < 0:
		return {"success": false, "error": "unknown track_type", "code": "INVALID_PARAMS"}
	var path := String(params.get("node_path", ""))
	var property := String(params.get("property", ""))
	if property != "":
		path += ":" + property
	var index := anim.add_track(type)
	anim.track_set_path(index, NodePath(path))
	_mark()
	return {"success": true, "track_index": index, "track_path": path}


func _set_keyframe(params: Dictionary) -> Dictionary:
	var ctx := _player(params)
	if ctx.is_empty():
		return {"success": false, "error": "AnimationPlayer not found in open scene", "code": "NOT_FOUND"}
	var player: AnimationPlayer = ctx["player"]
	var name := String(params.get("animation", ""))
	if not player.has_animation(name):
		return {"success": false, "error": "animation not found: %s" % name, "code": "NOT_FOUND"}
	var anim := player.get_animation(name)
	var index := int(params.get("track_index", -1))
	if index < 0 or index >= anim.get_track_count():
		return {"success": false, "error": "track index out of range", "code": "INVALID_PARAMS"}
	var time := float(params.get("time", 0.0))
	var type := anim.track_get_type(index)
	match type:
		Animation.TrackType.TYPE_METHOD:
			var method := String(params.get("method", ""))
			var target := NodePath(anim.track_get_path(index)).get_concatenated_names()
			var node: Node = ctx["root"].get_node_or_null(target)
			if node == null or not node.has_method(method):
				return {"success": false, "error": "method %s not found on track node" % method, "code": "INVALID_METHOD"}
			var args: Array = []
			if typeof(params.get("args")) == TYPE_ARRAY:
				args = params["args"]
			anim.track_insert_key(index, time, Callable(node, method))
		Animation.TrackType.TYPE_POSITION_3D:
			anim.position_track_insert_key(index, time, _decode(params.get("value")))
		Animation.TrackType.TYPE_ROTATION_3D:
			anim.rotation_track_insert_key(index, time, _decode(params.get("value")))
		Animation.TrackType.TYPE_SCALE_3D:
			anim.scale_track_insert_key(index, time, _decode(params.get("value")))
		Animation.TrackType.TYPE_VALUE:
			anim.track_insert_key(index, time, _decode(params.get("value")))
		Animation.TrackType.TYPE_BEZIER:
			anim.bezier_track_insert_key(index, time, float(params.get("value", 0.0)))
		_:
			return {"success": false, "error": "unsupported track type for keyframes", "code": "UNSUPPORTED"}
	_mark()
	return {"success": true, "track_index": index, "time": time}


func _remove_track(params: Dictionary) -> Dictionary:
	var ctx := _player(params)
	if ctx.is_empty():
		return {"success": false, "error": "AnimationPlayer not found in open scene", "code": "NOT_FOUND"}
	var player: AnimationPlayer = ctx["player"]
	var name := String(params.get("animation", ""))
	if not player.has_animation(name):
		return {"success": false, "error": "animation not found: %s" % name, "code": "NOT_FOUND"}
	var anim := player.get_animation(name)
	var index := int(params.get("track_index", -1))
	if index < 0 or index >= anim.get_track_count():
		return {"success": false, "error": "track index out of range", "code": "INVALID_PARAMS"}
	anim.remove_track(index)
	_mark()
	return {"success": true}


func _remove_keyframe(params: Dictionary) -> Dictionary:
	var ctx := _player(params)
	if ctx.is_empty():
		return {"success": false, "error": "AnimationPlayer not found in open scene", "code": "NOT_FOUND"}
	var player: AnimationPlayer = ctx["player"]
	var name := String(params.get("animation", ""))
	if not player.has_animation(name):
		return {"success": false, "error": "animation not found: %s" % name, "code": "NOT_FOUND"}
	var anim := player.get_animation(name)
	var index := int(params.get("track_index", -1))
	if index < 0 or index >= anim.get_track_count():
		return {"success": false, "error": "track index out of range", "code": "INVALID_PARAMS"}
	var count := anim.track_get_key_count(index)
	if count == 0:
		return {"success": false, "error": "the track has no keyframes", "code": "INVALID_PARAMS"}
	var key_index := -1
	if params.has("key_index") and MCPDataUtil._is_num(params["key_index"]):
		key_index = int(params["key_index"])
		if key_index < 0 or key_index >= count:
			return {"success": false, "error": "key_index must be between 0 and %d (the track has %d keys)" % [count - 1, count], "code": "INVALID_PARAMS"}
	elif MCPDataUtil._is_num(params.get("time")):
		var wanted := float(params["time"])
		for k in count:
			if absf(anim.track_get_key_time(index, k) - wanted) <= 0.001:
				key_index = k
				break
		if key_index < 0:
			return {"success": false, "error": "the track has no keyframe at time %s (animation.read lists them)" % String(params["time"]), "code": "NOT_FOUND"}
	else:
		return {"success": false, "error": "pass key_index or time", "code": "INVALID_PARAMS"}
	var at := anim.track_get_key_time(index, key_index)
	anim.track_remove_key(index, key_index)
	_mark()
	return {"success": true, "track_index": index, "removed_time": at, "keys": anim.track_get_key_count(index)}


func _set_param(params: Dictionary) -> Dictionary:
	var ctx := _player(params)
	if ctx.is_empty():
		return {"success": false, "error": "AnimationPlayer not found in open scene", "code": "NOT_FOUND"}
	var player: AnimationPlayer = ctx["player"]
	var name := String(params.get("animation", ""))
	if not player.has_animation(name):
		return {"success": false, "error": "animation not found: %s" % name, "code": "NOT_FOUND"}
	var anim := player.get_animation(name)
	if params.has("length"):
		anim.length = float(params["length"])
	if params.has("loop_mode"):
		anim.loop_mode = int(params["loop_mode"])
	if params.has("step"):
		anim.step = float(params["step"])
	_mark()
	return {"success": true, "length": anim.length, "loop_mode": anim.loop_mode, "step": anim.step}


func _remove(params: Dictionary) -> Dictionary:
	var ctx := _player(params)
	if ctx.is_empty():
		return {"success": false, "error": "AnimationPlayer not found in open scene", "code": "NOT_FOUND"}
	var player: AnimationPlayer = ctx["player"]
	var name := String(params.get("animation", ""))
	if not player.has_animation(name):
		return {"success": false, "error": "animation not found: %s" % name, "code": "NOT_FOUND"}
	var lib := player.get_animation_library(String(name.get_slice("/", 0)) if name.contains("/") else "")
	lib.remove_animation(name)
	_mark()
	return {"success": true, "removed": name}
