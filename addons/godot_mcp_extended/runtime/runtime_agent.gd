extends Node
## In-game runtime agent for godot-mcp-extended.
##
## Installed as the GodotMCPRuntime autoload (runtime_agent.install editor
## tool). When the game runs, this node dials the MCP server's runtime hub
## (WebSocket, port band 6670-6689, pin with GODOT_MCP_RUNTIME_PORT), where
## it is authenticated with the same per-instance token the editor bridge
## publishes in the machine registry. It then serves JSON-RPC requests that
## let MCP clients inspect and drive the RUNNING game: tree, properties,
## method calls, signals, input injection, freeze/step, screenshot, eval.
##
## Discovery is read-only and harmless: without a running MCP server the
## agent retries quietly in the background and does nothing else. It never
## runs inside the editor (Engine.is_editor_hint guard).

enum State { IDLE, CONNECTING, AUTHING, READY }

const PORT_MIN := 6670
const PORT_MAX := 6689
const PORT_TIMEOUT_SEC := 2.0
const SWEEP_COOLDOWN_SEC := 10.0
const NEXT_PORT_DELAY_SEC := 0.15

var _state: int = State.IDLE
var _peer: WebSocketPeer
var _port_index := 0
var _port := 0
var _attempt_deadline_ms := 0
var _logged_connect := false
var _logged_fail := false
var _logged_auth_reject := false
var _registry_entries: Array = []
var _registry_at_ms := 0


func _ready() -> void:
	if Engine.is_editor_hint():
		set_process(false)
		return
	print("[godot-mcp-runtime] agent ready (pid %d)" % OS.get_process_id())
	# Keep serving while the game is frozen — otherwise freeze would cut the
	# control channel and unfreeze/step would be impossible.
	process_mode = Node.PROCESS_MODE_ALWAYS


func _process(delta: float) -> void:
	if Engine.is_editor_hint():
		return
	match _state:
		State.IDLE:
			_tick_connecting(delta)
		State.CONNECTING:
			_tick_connecting_poll()
		State.AUTHING:
			_tick_authing()
		State.READY:
			_tick_ready()


# ---- connection lifecycle ---------------------------------------------------


func _registry_dir() -> String:
	var env := OS.get_environment("GODOT_MCP_REGISTRY_DIR")
	if env != "":
		return env
	var xdg := OS.get_environment("XDG_DATA_HOME")
	if xdg != "":
		return xdg.path_join("godot-mcp-extended")
	var home := OS.get_environment("HOME")
	if home != "":
		return home.path_join(".local/share/godot-mcp-extended")
	var tmp := OS.get_environment("TEMP")
	if tmp != "":
		return tmp.path_join("godot-mcp-extended")
	return "/tmp/godot-mcp-extended"


func _registry_entry() -> Dictionary:
	# Cache for a second: the file is small but re-reads on every retry.
	var now := Time.get_ticks_msec()
	if _registry_at_ms > 0 and now - _registry_at_ms < 1000 and not _registry_entries.is_empty():
		return _find_entry()
	var path := _registry_dir().path_join("projects.json")
	_registry_at_ms = now
	_registry_entries = []
	if FileAccess.file_exists(path):
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
		if parsed is Array:
			_registry_entries = parsed
	return _find_entry()


func _find_entry() -> Dictionary:
	var project_path := ProjectSettings.globalize_path("res://").trim_suffix("/")
	for entry in _registry_entries:
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		var p := String(entry.get("project_path", "")).trim_suffix("/")
		if p == project_path:
			return entry
	return {}


func _ports() -> Array:
	var pinned := OS.get_environment("GODOT_MCP_RUNTIME_PORT")
	if pinned.is_valid_int():
		return [int(pinned)]
	var out := []
	for p in range(PORT_MIN, PORT_MAX + 1):
		out.append(p)
	return out


func _advance_port(delay_sec: float) -> void:
	_state = State.IDLE
	_port_index += 1
	var ports := _ports()
	if _port_index >= ports.size():
		_port_index = 0
		delay_sec = SWEEP_COOLDOWN_SEC
	_attempt_deadline_ms = Time.get_ticks_msec() + int(delay_sec * 1000.0)


func _tick_connecting(_delta: float) -> void:
	var now := Time.get_ticks_msec()
	if now < _attempt_deadline_ms:
		return
	_attempt_deadline_ms = now + int(PORT_TIMEOUT_SEC * 1000.0)

	var entry := _registry_entry()
	if entry.is_empty():
		if not _logged_fail:
			_logged_fail = true
			print("[godot-mcp-runtime] no editor instance for this project in the registry; runtime tools inactive (start the MCP server / editor first)")
		_attempt_deadline_ms = now + int(SWEEP_COOLDOWN_SEC * 1000.0)
		return

	_port = int(_ports()[_port_index])
	_peer = WebSocketPeer.new()
	_peer.set_outbound_buffer_size(16 * 1024 * 1024)  # screenshots travel here
	var err := _peer.connect_to_url("ws://127.0.0.1:%d" % _port)
	if err != OK:
		_advance_port(NEXT_PORT_DELAY_SEC)
		return
	_state = State.CONNECTING


func _tick_connecting_poll() -> void:
	_peer.poll()
	match _peer.get_ready_state():
		WebSocketPeer.STATE_OPEN:
			var token := String(_registry_entry().get("token_path", ""))
			if token == "" or not FileAccess.file_exists(token):
				_advance_port(SWEEP_COOLDOWN_SEC)
				return
			_send({
				"auth": FileAccess.get_file_as_string(token).strip_edges(),
				"version": Engine.get_version_info().get("string", ""),
				"project_path": ProjectSettings.globalize_path("res://").trim_suffix("/"),
				"pid": OS.get_process_id(),
			})
			_state = State.AUTHING
		WebSocketPeer.STATE_CLOSED:
			_advance_port(NEXT_PORT_DELAY_SEC)
		_:
			if Time.get_ticks_msec() >= _attempt_deadline_ms:
				_advance_port(NEXT_PORT_DELAY_SEC)


func _tick_authing() -> void:
	_peer.poll()
	if _peer.get_ready_state() == WebSocketPeer.STATE_CLOSED:
		if not _logged_auth_reject:
			_logged_auth_reject = true
			print("[godot-mcp-runtime] hub rejected the auth handshake (token/project mismatch); retrying")
		_advance_port(SWEEP_COOLDOWN_SEC)
		return
	while _peer.get_available_packet_count() > 0:
		var data = JSON.parse_string(_peer.get_packet().get_string_from_utf8())
		if data is Dictionary and data.get("authed", false) == true:
			_state = State.READY
			if not _logged_connect:
				_logged_connect = true
				print("[godot-mcp-runtime] attached to runtime hub port %d (pid %d)" % [_port, OS.get_process_id()])
			return
		# Auth rejected (stale token / other project): sweep again later.
		_advance_port(SWEEP_COOLDOWN_SEC)
		return


func _tick_ready() -> void:
	_peer.poll()
	if _peer.get_ready_state() != WebSocketPeer.STATE_OPEN:
		_logged_fail = false
		print("[godot-mcp-runtime] hub connection lost; reconnecting")
		_state = State.IDLE
		_attempt_deadline_ms = Time.get_ticks_msec() + int(SWEEP_COOLDOWN_SEC * 1000.0)
		return
	while _peer.get_available_packet_count() > 0:
		_handle_frame(_peer.get_packet())


func _exit_tree() -> void:
	if _peer != null and _peer.get_ready_state() != WebSocketPeer.STATE_CLOSED:
		_peer.close()


# ---- wire protocol ----------------------------------------------------------


func _send(payload: Dictionary) -> void:
	if _peer != null:
		_peer.send_text(JSON.stringify(payload))


func _handle_frame(packet: PackedByteArray) -> void:
	var msg = JSON.parse_string(packet.get_string_from_utf8())
	if typeof(msg) != TYPE_DICTIONARY or not msg.has("id") or not msg.has("method"):
		return
	var method := String(msg.get("method", ""))
	var params = msg.get("params", {})
	if typeof(params) != TYPE_DICTIONARY:
		params = {}
	var result: Dictionary
	var handler := _handlers().get(method)
	if handler == null:
		result = {"success": false, "error": "unknown method: %s" % method, "code": "NOT_FOUND"}
	else:
		# await passes plain return values through and supports the async
		# handlers (step) that suspend across frames.
		var ret = await handler.call(params)
		if typeof(ret) != TYPE_DICTIONARY:
			result = {"success": true}
		else:
			result = ret
	_send({"jsonrpc": "2.0", "id": msg.get("id"), "result": result})


func _handlers() -> Dictionary:
	return {
		"ping": _h_ping,
		"get_tree": _h_get_tree,
		"get_node": _h_get_node,
		"set_node": _h_set_node,
		"call_method": _h_call_method,
		"emit_signal": _h_emit_signal,
		"input": _h_input,
		"freeze": _h_freeze,
		"unfreeze": _h_unfreeze,
		"step": _h_step,
		"screenshot": _h_screenshot,
		"eval": _h_eval,
	}


# ---- helpers ----------------------------------------------------------------


func _scene_root() -> Node:
	return get_tree().current_scene


func _resolve(path: String) -> Node:
	var scene := _scene_root()
	if scene != null:
		var node := scene.get_node_or_null(NodePath(path))
		if node != null:
			return node
	return get_tree().root.get_node_or_null(NodePath(path))


func _enc_value(v) -> Variant:
	match typeof(v):
		TYPE_NIL:
			return null
		TYPE_VECTOR2, TYPE_VECTOR2I:
			return {"x": v.x, "y": v.y}
		TYPE_VECTOR3, TYPE_VECTOR3I:
			return {"x": v.x, "y": v.y, "z": v.z}
		TYPE_VECTOR4:
			return {"x": v.x, "y": v.y, "z": v.z, "w": v.w}
		TYPE_COLOR:
			return {"r": v.r, "g": v.g, "b": v.b, "a": v.a}
		TYPE_QUATERNION:
			return {"x": v.x, "y": v.y, "z": v.z, "w": v.w}
		TYPE_RECT2, TYPE_RECT2I:
			return {"x": v.position.x, "y": v.position.y, "w": v.size.x, "h": v.size.y}
		TYPE_NODE_PATH, TYPE_STRING_NAME:
			return String(v)
		TYPE_CALLABLE, TYPE_SIGNAL:
			return String(v)
		TYPE_OBJECT:
			var obj = v as Object
			if obj == null:
				return null
			var res := obj as Resource
			if res != null:
				return {"class": obj.get_class(), "path": res.resource_path}
			var nd := obj as Node
			if nd != null and nd.is_inside_tree():
				return {"class": obj.get_class(), "path": String(nd.get_path())}
			return {"class": obj.get_class()}
		TYPE_ARRAY:
			var arr := []
			for item in v:
				arr.append(_enc_value(item))
			return arr
		TYPE_DICTIONARY:
			var d := {}
			for k in v:
				d[String(k)] = _enc_value(v[k])
			return d
		_:
			return v


func _dec_value(v) -> Variant:
	match typeof(v):
		TYPE_DICTIONARY:
			var d: Dictionary = v
			if d.has("r") and d.has("g") and d.has("b"):
				return Color(d["r"], d["g"], d["b"], d.get("a", 1.0))
			if d.has("x") and d.has("y"):
				if d.has("w"):
					return Vector4(d["x"], d["y"], d["z"], d["w"])
				if d.has("z"):
					return Vector3(d["x"], d["y"], d["z"])
				return Vector2(d["x"], d["y"])
			return d
		TYPE_ARRAY:
			var arr := []
			for item in v:
				arr.append(_dec_value(item))
			return arr
		_:
			return v


func _is_simple_type(t: int) -> bool:
	return t in [TYPE_BOOL, TYPE_INT, TYPE_FLOAT, TYPE_STRING, TYPE_STRING_NAME,
		TYPE_NODE_PATH, TYPE_VECTOR2, TYPE_VECTOR2I, TYPE_VECTOR3, TYPE_VECTOR3I,
		TYPE_VECTOR4, TYPE_COLOR, TYPE_RECT2, TYPE_RECT2I, TYPE_QUATERNION]


func _summary(node: Node, depth: int, max_depth: int, budget: Array) -> Dictionary:
	var scene := _scene_root()
	var d := {"name": node.name, "class": node.get_class()}
	if scene != null:
		d["path"] = String(scene.get_path_to(node))
	if depth < max_depth:
		var children := []
		for child in node.get_children():
			budget[0] += 1
			if budget[0] > int(budget[1]):
				d["truncated"] = true
				break
			children.append(_summary(child, depth + 1, max_depth, budget))
		if not children.is_empty():
			d["children"] = children
	return d


# ---- tool handlers ----------------------------------------------------------


func _h_ping(_params: Dictionary) -> Dictionary:
	var scene := _scene_root()
	return {
		"success": true,
		"godot_version": Engine.get_version_info().get("string", ""),
		"pid": OS.get_process_id(),
		"project_path": ProjectSettings.globalize_path("res://").trim_suffix("/"),
		"current_scene": scene.scene_file_path if scene != null else "",
		"current_scene_name": String(scene.name) if scene != null else "",
		"paused": get_tree().paused,
		"fps": Engine.get_frames_per_second(),
	}


func _h_get_tree(params: Dictionary) -> Dictionary:
	var root := _scene_root()
	if params.has("from") and String(params["from"]) != "":
		root = _resolve(String(params["from"]))
		if root == null:
			return {"success": false, "error": "node not found: %s" % params["from"], "code": "NODE_NOT_FOUND"}
	if root == null:
		return {"success": false, "error": "no current scene", "code": "NO_SCENE"}
	var max_depth := int(params.get("max_depth", 12))
	var budget := [0, int(params.get("max_nodes", 2000))]
	return {"success": true, "tree": _summary(root, 0, max_depth, budget), "paused": get_tree().paused}


func _h_get_node(params: Dictionary) -> Dictionary:
	var node := _resolve(String(params.get("path", "")))
	if node == null:
		return {"success": false, "error": "node not found", "code": "NODE_NOT_FOUND"}
	var wanted = params.get("properties")
	var wanted_arr: Array = wanted if typeof(wanted) == TYPE_ARRAY else []
	var props := {}
	for p in node.get_property_list():
		var name := String(p.get("name", ""))
		if name.is_empty() or name.begins_with("_") or name.begins_with("metadata/"):
			continue
		if not wanted_arr.is_empty() and not wanted_arr.has(name):
			continue
		var v = node.get(name)
		if typeof(v) in _simple_types():
			props[name] = _enc_value(v)
	return {
		"success": true,
		"path": String(params.get("path", "")),
		"class": node.get_class(),
		"scene_file_path": node.scene_file_path,
		"properties": props,
	}


func _simple_types() -> Array:
	return [TYPE_BOOL, TYPE_INT, TYPE_FLOAT, TYPE_STRING, TYPE_STRING_NAME,
		TYPE_NODE_PATH, TYPE_VECTOR2, TYPE_VECTOR2I, TYPE_VECTOR3, TYPE_VECTOR3I,
		TYPE_VECTOR4, TYPE_COLOR, TYPE_RECT2, TYPE_RECT2I, TYPE_QUATERNION]


func _h_set_node(params: Dictionary) -> Dictionary:
	var node := _resolve(String(params.get("path", "")))
	if node == null:
		return {"success": false, "error": "node not found", "code": "NODE_NOT_FOUND"}
	var prop := String(params.get("property", ""))
	if prop.is_empty():
		return {"success": false, "error": "empty property", "code": "INVALID_PARAMS"}
	var value = _dec_value(params.get("value"))
	node.set(prop, value)
	return {"success": true, "property": prop, "value": _enc_value(node.get(prop))}


func _h_call_method(params: Dictionary) -> Dictionary:
	var node := _resolve(String(params.get("path", "")))
	if node == null:
		return {"success": false, "error": "node not found", "code": "NODE_NOT_FOUND"}
	var method := String(params.get("method", ""))
	if not node.has_method(method):
		return {"success": false, "error": "node has no method %s" % method, "code": "INVALID_METHOD"}
	var args := []
	if typeof(params.get("args")) == TYPE_ARRAY:
		for a in params["args"]:
			args.append(_dec_value(a))
	var ret = node.callv(method, args)
	return {"success": true, "method": method, "result": _enc_value(ret)}


func _h_emit_signal(params: Dictionary) -> Dictionary:
	var node := _resolve(String(params.get("path", "")))
	if node == null:
		return {"success": false, "error": "node not found", "code": "NODE_NOT_FOUND"}
	var sig := String(params.get("signal", ""))
	if not node.has_signal(sig):
		return {"success": false, "error": "unknown signal %s" % sig, "code": "UNKNOWN_SIGNAL"}
	var args := []
	if typeof(params.get("args")) == TYPE_ARRAY:
		for a in params["args"]:
			args.append(_dec_value(a))
	node.callv("emit_signal", [sig] + args)
	return {"success": true, "signal": sig, "args": args.size()}


func _h_input(params: Dictionary) -> Dictionary:
	var spec = params.get("event")
	if typeof(spec) != TYPE_DICTIONARY:
		return {"success": false, "error": "event must be an object", "code": "INVALID_PARAMS"}
	var ev = _build_event(spec)
	if ev is InputEvent:
		Input.parse_input_event(ev)
		return {"success": true, "event": _event_summary(ev)}
	if ev is Dictionary:
		return {"success": true, "event": ev}
	if ev is String:
		return {"success": false, "error": ev, "code": "INVALID_PARAMS"}
	return {"success": false, "error": "invalid event spec", "code": "INVALID_PARAMS"}


func _build_event(spec: Dictionary) -> Variant:
	var type := String(spec.get("type", ""))
	var ev: InputEvent
	match type:
		"key":
			var code := OS.find_keycode_from_string(String(spec.get("key", "")))
			if code == 0:
				return "unknown key: %s" % spec.get("key", "")
			var k := InputEventKey.new()
			k.keycode = code
			k.physical_keycode = code
			k.pressed = bool(spec.get("pressed", true))
			ev = k
		"mouse_button":
			var m := InputEventMouseButton.new()
			m.button_index = int(spec.get("button_index", MOUSE_BUTTON_LEFT))
			m.pressed = bool(spec.get("pressed", true))
			var pos = _dec_value(spec.get("position", {"x": 0, "y": 0}))
			m.position = pos
			m.global_position = pos
			m.double_click = bool(spec.get("double_click", false))
			ev = m
		"mouse_motion":
			var mm := InputEventMouseMotion.new()
			mm.position = _dec_value(spec.get("position", {"x": 0, "y": 0}))
			mm.relative = _dec_value(spec.get("relative", {"x": 0, "y": 0}))
			ev = mm
		"action":
			var action := String(spec.get("action", ""))
			if action.is_empty():
				return "empty action"
			if bool(spec.get("pressed", true)):
				Input.action_press(action, float(spec.get("strength", 1.0)))
			else:
				Input.action_release(action)
			return {"action": action, "pressed": bool(spec.get("pressed", true))}
		_:
			return "unknown event type: %s (key | mouse_button | mouse_motion | action)" % type
	if ev is InputEventWithModifiers:
		ev.ctrl_pressed = bool(spec.get("ctrl", false))
		ev.alt_pressed = bool(spec.get("alt", false))
		ev.shift_pressed = bool(spec.get("shift", false))
		ev.meta_pressed = bool(spec.get("meta", false))
	return ev


func _event_summary(ev: InputEvent) -> Dictionary:
	var out := {"class": ev.get_class(), "as_text": ev.as_text()}
	if ev is InputEventKey:
		out["key"] = OS.get_keycode_string(ev.keycode)
		out["pressed"] = ev.pressed
	elif ev is InputEventMouseButton:
		out["button_index"] = ev.button_index
		out["pressed"] = ev.pressed
	elif ev is InputEventAction:
		out["action"] = ev.action
		out["pressed"] = ev.pressed
	return out


func _h_freeze(_params: Dictionary) -> Dictionary:
	get_tree().paused = true
	return {"success": true, "paused": true,
		"note": "Nodes with PROCESS_MODE_ALWAYS (UI, this agent) keep running"}


func _h_unfreeze(_params: Dictionary) -> Dictionary:
	get_tree().paused = false
	return {"success": true, "paused": false}


func _h_step(_params: Dictionary) -> Dictionary:
	if not get_tree().paused:
		return {"success": false, "error": "game is not frozen (call runtime_freeze first)", "code": "NOT_PAUSED"}
	get_tree().paused = false
	await get_tree().process_frame
	await get_tree().process_frame
	get_tree().paused = true
	return {"success": true, "stepped_frames": 2, "paused": true}


func _h_screenshot(params: Dictionary) -> Dictionary:
	var vp := get_viewport()
	if vp == null:
		return {"success": false, "error": "no viewport", "code": "NO_VIEWPORT"}
	var img := vp.get_texture().get_image()
	if img == null or img.is_empty():
		return {"success": false,
			"error": "no rendered frame available (headless run or dummy renderer)",
			"code": "NO_FRAMEBUFFER"}
	var out := {
		"success": true,
		"width": img.get_width(),
		"height": img.get_height(),
	}
	var path := String(params.get("output_path", ""))
	if path != "":
		var err := img.save_png(path)
		if err == OK:
			out["saved"] = path
		else:
			out["save_error"] = "save_png failed (code %d)" % err
	var buf := img.save_png_to_buffer()
	out["base64"] = Marshalls.raw_to_base64(buf)
	return out


func _h_eval(params: Dictionary) -> Dictionary:
	var code := String(params.get("code", "")).strip_edges()
	if code.is_empty():
		return {"success": false, "error": "empty code", "code": "INVALID_PARAMS"}
	var src := "extends Node\n\nfunc _run():\n"
	for line in code.split("\n"):
		src += "\t" + line + "\n"
	var script := GDScript.new()
	script.source_code = src
	var err := script.reload()
	if err != OK:
		return {"success": false, "error": "snippet compile failed (code %d)" % err, "code": "COMPILE_FAILED"}
	var node: Node = script.new()
	var scene := _scene_root()
	if scene != null:
		scene.add_child(node)
	else:
		add_child(node)
	var ret = node.call("_run")
	node.queue_free()
	return {"success": true, "result": _enc_value(ret)}
