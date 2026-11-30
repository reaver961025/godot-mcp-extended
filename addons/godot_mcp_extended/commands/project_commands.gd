@tool
extends RefCounted
## Project commands: input map, export presets, missing-resource scan.


func register(registry: MCPToolRegistry, _server: Node) -> void:
	registry.add("project.get_input_map", _get_input_map,
		MCPToolOptions.new() \
			.with_description("List the project input map: actions, deadzones and bound events.") \
			.mark_read_only())
	registry.add("project.add_input_action", _add_input_action,
		MCPToolOptions.new() \
			.with_description("Add an input action (or bind an extra event to an existing one) and save project.godot. Event type: key | mouse | joypad_button | joypad_motion.") \
			.with_schema({
				"type": "object",
				"properties": {
					"action": {"type": "string"},
					"event": {
						"type": "object",
						"properties": {
							"type": {"type": "string", "description": "key | mouse | joypad_button | joypad_motion"},
							"key": {"type": "string", "description": "Key name, e.g. X, KP_ENTER, ESCAPE (for type=key)"},
							"button_index": {"type": "integer", "description": "mouse or joypad button index"},
							"axis": {"type": "integer", "description": "joypad axis (for type=joypad_motion)"},
							"axis_value": {"type": "number", "description": "joypad axis threshold, e.g. -1.0 / 1.0"},
							"ctrl": {"type": "boolean"}, "alt": {"type": "boolean"},
							"shift": {"type": "boolean"}, "meta": {"type": "boolean"},
						},
						"required": ["type"],
					},
				},
				"required": ["action", "event"],
			}))
	registry.add("project.remove_input_action", _remove_input_action,
		MCPToolOptions.new() \
			.with_description("Remove an input action from the project input map.") \
			.mark_destructive() \
			.with_schema({
				"type": "object",
				"properties": {"action": {"type": "string"}},
				"required": ["action"],
			}))
	registry.add("project.read_export_presets", _read_export_presets,
		MCPToolOptions.new() \
			.with_description("Read export_presets.cfg: preset names, platforms and their options.") \
			.mark_read_only())
	registry.add("project.find_missing_resources", _find_missing_resources,
		MCPToolOptions.new() \
			.with_description("Scan .tscn/.tres/.gd text for res:// references that point to missing files.") \
			.mark_read_only() \
			.with_schema({
				"type": "object",
				"properties": {"dir": {"type": "string", "default": "res://"}},
			}))


func _save_project() -> void:
	ProjectSettings.save_custom(ProjectSettings.globalize_path("res://project.godot"))


func _get_input_map(_params: Dictionary) -> Dictionary:
	var actions := {}
	for p in ProjectSettings.get_property_list():
		var key := String(p.get("name", ""))
		if not key.begins_with("input/"):
			continue
		var action := key.trim_prefix("input/")
		var value: Dictionary = ProjectSettings.get_setting(key)
		var events := []
		for e in value.get("events", []):
			events.append(_event_summary(e))
		actions[action] = {
			"deadzone": value.get("deadzone", 0.5),
			"events": events,
		}
	return {"success": true, "actions": actions}


func _event_summary(e) -> Dictionary:
	if e == null:
		return {}
	var out := {"class": e.get_class(), "as_text": e.as_text()}
	if e is InputEventKey:
		out["key"] = OS.get_keycode_string(e.keycode)
		out["physical"] = OS.get_keycode_string(e.physical_keycode)
		out["ctrl"] = e.ctrl_pressed
		out["alt"] = e.alt_pressed
		out["shift"] = e.shift_pressed
		out["meta"] = e.meta_pressed
	elif e is InputEventMouseButton:
		out["button_index"] = e.button_index
	elif e is InputEventJoypadButton:
		out["button_index"] = e.button_index
	elif e is InputEventJoypadMotion:
		out["axis"] = e.axis
		out["axis_value"] = e.axis_value
	return out


func _add_input_action(params: Dictionary) -> Dictionary:
	var action := String(params.get("action", "")).strip_edges()
	if action.is_empty():
		return {"success": false, "error": "empty action", "code": "INVALID_PARAMS"}
	var spec = params.get("event")
	if typeof(spec) != TYPE_DICTIONARY:
		return {"success": false, "error": "event must be an object", "code": "INVALID_PARAMS"}
	var event: InputEvent = _build_event(spec)
	if event == null:
		return {"success": false, "error": "invalid event spec", "code": "INVALID_PARAMS"}

	var key := "input/" + action
	var data: Dictionary
	if ProjectSettings.has_setting(key):
		data = ProjectSettings.get_setting(key)
	else:
		data = {"deadzone": 0.5, "events": []}
	var events: Array = data.get("events", [])
	events.append(event)
	data["events"] = events
	ProjectSettings.set_setting(key, data)
	_save_project()

	# Keep the running editor session consistent too.
	if not InputMap.has_action(action):
		InputMap.add_action(action, float(data.get("deadzone", 0.5)))
	InputMap.action_add_event(action, event)
	return {"success": true, "action": action, "event": _event_summary(event)}


func _build_event(spec: Dictionary) -> InputEvent:
	var type := String(spec.get("type", ""))
	var event: InputEvent
	match type:
		"key":
			var key := String(spec.get("key", ""))
			var code := OS.find_keycode_from_string(key)
			if code == 0:
				return null
			var k := InputEventKey.new()
			k.keycode = code
			k.physical_keycode = code
			event = k
		"mouse":
			var m := InputEventMouseButton.new()
			m.button_index = int(spec.get("button_index", MOUSE_BUTTON_LEFT))
			event = m
		"joypad_button":
			var jb := InputEventJoypadButton.new()
			jb.button_index = int(spec.get("button_index", 0))
			event = jb
		"joypad_motion":
			var jm := InputEventJoypadMotion.new()
			jm.axis = int(spec.get("axis", 0))
			jm.axis_value = float(spec.get("axis_value", 1.0))
			event = jm
		_:
			return null
	if event is InputEventWithModifiers:
		event.ctrl_pressed = bool(spec.get("ctrl", false))
		event.alt_pressed = bool(spec.get("alt", false))
		event.shift_pressed = bool(spec.get("shift", false))
		event.meta_pressed = bool(spec.get("meta", false))
	return event


func _remove_input_action(params: Dictionary) -> Dictionary:
	var action := String(params.get("action", ""))
	var key := "input/" + action
	if not ProjectSettings.has_setting(key):
		return {"success": false, "error": "action not found: %s" % action, "code": "NOT_FOUND"}
	ProjectSettings.set_setting(key, null)
	_save_project()
	if InputMap.has_action(action):
		InputMap.erase_action(action)
	return {"success": true, "removed": action}


func _read_export_presets(_params: Dictionary) -> Dictionary:
	var path := "res://export_presets.cfg"
	if not FileAccess.file_exists(path):
		return {"success": false,
			"error": "no export_presets.cfg in this project",
			"code": "NOT_FOUND",
			"hint": "create presets in Project > Export"}
	var cfg := ConfigFile.new()
	var err := cfg.load(path)
	if err != OK:
		return {"success": false, "error": "cannot parse export_presets.cfg (code %d)" % err, "code": "PARSE_FAILED"}
	var presets := []
	for section in cfg.get_sections():
		presets.append({
			"name": cfg.get_value(section, "name", ""),
			"platform": cfg.get_value(section, "platform", ""),
			"export_path": cfg.get_value(section, "export_path", ""),
			"option_count": cfg.get_section_keys(section).size(),
		})
	return {"success": true, "presets": presets}


func _find_missing_resources(params: Dictionary) -> Dictionary:
	var dir := String(params.get("dir", "res://"))
	var re := RegEx.new()
	if re.compile("res://[A-Za-z0-9_\\-./]+") != OK:
		return {"success": false, "error": "regex compile failed", "code": "FAILED"}
	var missing := {}
	var scanned := _scan_missing(dir, re, missing, "res://addons/godot_mcp_extended/")
	var list := []
	for p in missing:
		list.append({"path": p, "referenced_from": missing[p]})
	return {"success": true, "scanned_files": scanned, "missing": list}


func _scan_missing(dir: String, re: RegEx, missing: Dictionary, skip_dir: String) -> int:
	if dir == skip_dir or dir.begins_with(skip_dir):
		return 0
	var d := DirAccess.open(dir)
	if d == null:
		return 0
	var scanned := 0
	d.list_dir_begin()
	var entry := d.get_next()
	while entry != "":
		if entry.begins_with(".") or entry == ".godot":
			entry = d.get_next()
			continue
		var full := dir.path_join(entry)
		if d.current_is_dir():
			scanned += _scan_missing(full, re, missing, skip_dir)
		elif entry.ends_with(".tscn") or entry.ends_with(".tres") or entry.ends_with(".gd"):
			scanned += 1
			var f := FileAccess.open(full, FileAccess.READ)
			if f != null:
				var text := f.get_as_text()
				for m in re.search_all(text):
					var ref := m.get_string().rstrip(".")
					if ref.begins_with("res://.godot") or ref == "res://":
						continue
					# References to directory roots (e.g. res://scripts) are
					# loaded at runtime with file names appended: skip them.
					if ref.ends_with("/"):
						continue
					if not FileAccess.file_exists(ref) and not ResourceLoader.exists(ref):
						if not missing.has(ref):
							missing[ref] = full
		entry = d.get_next()
	return scanned
