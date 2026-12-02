@tool
class_name MCPDialogicSuite
extends MCPExtension
## MCP tools for Dialogic 2. Timelines (.dtl) and characters (.dch) are
## text resources, so most tools edit files directly; variables live in
## project settings. All tools live in the "dialogic" on-demand group.


const GROUP := "dialogic"


func register(registry: MCPToolRegistry, _server: Node) -> void:
	var g := func(desc: String) -> MCPToolOptions:
		return MCPToolOptions.new().with_description(desc).with_group(GROUP,
			"Dialogic 2 dialogue tools (timelines, characters, variables, styles, glossary)",
			["dialogue", "dialog", "conversation", "vn", "visual novel", "cutscene"])

	registry.add("dialogic.list_timelines", _list_timelines, g.call("List Dialogic timelines (.dtl files).").mark_read_only()
		.with_schema({"type": "object", "properties": {"dir": {"type": "string", "default": "res://"}}}))
	registry.add("dialogic.read_timeline", _read_timeline, g.call("Read a timeline (.dtl) text with line numbers.").mark_read_only()
		.with_schema({"type": "object", "properties": {"path": {"type": "string"}}, "required": ["path"]}))
	registry.add("dialogic.write_timeline", _write_timeline, g.call("Write a timeline (.dtl). One event per line; join/leave/text events, choices indented with tabs.")
		.with_schema({"type": "object", "properties": {"path": {"type": "string"}, "content": {"type": "string"}}, "required": ["path", "content"]}))
	registry.add("dialogic.list_characters", _list_characters, g.call("List Dialogic characters (.dch files).").mark_read_only()
		.with_schema({"type": "object", "properties": {"dir": {"type": "string", "default": "res://"}}}))
	registry.add("dialogic.read_character", _read_character, g.call("Read a character (.dch): display name, color, portraits, description.").mark_read_only()
		.with_schema({"type": "object", "properties": {"path": {"type": "string"}}, "required": ["path"]}))
	registry.add("dialogic.create_character", _create_character, g.call("Create a character (.dch) with display name, color and optional portrait image.")
		.with_schema({"type": "object", "properties": {
			"path": {"type": "string"}, "display_name": {"type": "string"},
			"color": {"type": "string"}, "portrait_image": {"type": "string"}},
			"required": ["path", "display_name"]}))
	registry.add("dialogic.get_variables", _get_variables, g.call("Read the Dialogic variables dictionary defined in project settings.").mark_read_only())
	registry.add("dialogic.set_variable", _set_variable, g.call("Set a default Dialogic variable (a dotted path creates nested dictionaries).")
		.with_schema({"type": "object", "properties": {"name": {"type": "string"}, "value": {}}, "required": ["name", "value"]}))
	registry.add("dialogic.list_styles", _list_styles, g.call("List Dialogic styles (.tres files with a dialogic_style script).").mark_read_only())
	registry.add("dialogic.list_glossary", _list_glossary, g.call("List glossary files and their entries (name, title, text).").mark_read_only())
	registry.add("dialogic.add_glossary_entry", _add_glossary, g.call("Add an entry to a glossary (.tres).")
		.with_schema({"type": "object", "properties": {
			"path": {"type": "string"}, "key": {"type": "string"},
			"name": {"type": "string"}, "text": {"type": "string"}},
			"required": ["path", "key", "name", "text"]}))


# ---- helpers ------------------------------------------------------------

func _has_dialogic() -> bool:
	# plugin.cfg is a plain config file, not a loadable resource —
	# ResourceLoader.exists() answers false for it even when Dialogic is
	# installed, so every guarded tool reported "not installed".
	return FileAccess.file_exists("res://addons/dialogic/plugin.cfg")


func _fail_no_dialogic() -> Dictionary:
	return {"success": false, "error": "Dialogic 2 is not installed in this project", "code": "UNSUPPORTED"}


func _res(p) -> String:
	var s := String(p)
	if s.is_empty() or s.begins_with("res://"):
		return s
	return "res://" + s


func _scan_ext(dir_path: String, ext: String, out: Array, depth: int = 0) -> void:
	if depth > 8:
		return
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return
	dir.list_dir_begin()
	var name := dir.get_next()
	while name != "":
		if not name.begins_with("."):
			var full := dir_path.path_join(name)
			if dir.current_is_dir():
				_scan_ext(full, ext, out, depth + 1)
			elif name.ends_with(ext):
				out.append(full)
		name = dir.get_next()


# ---- handlers -----------------------------------------------------------

func _list_timelines(params: Dictionary) -> Dictionary:
	if not _has_dialogic():
		return _fail_no_dialogic()
	var files: Array = []
	_scan_ext(_res(params.get("dir", "res://")), ".dtl", files)
	return {"success": true, "timelines": files}


func _read_timeline(params: Dictionary) -> Dictionary:
	var path := _res(params["path"])
	if not FileAccess.file_exists(path):
		return {"success": false, "error": "timeline not found", "code": "NOT_FOUND"}
	var f := FileAccess.open(path, FileAccess.READ)
	var lines := f.get_as_text().split("\n")
	f.close()
	var out := ""
	for i in lines.size():
		out += "%d\t%s\n" % [i + 1, lines[i]]
	return {"success": true, "content": out, "lines": lines.size()}


func _write_timeline(params: Dictionary) -> Dictionary:
	var path := _res(params["path"])
	if not path.ends_with(".dtl"):
		return {"success": false, "error": "timeline path must end with .dtl", "code": "INVALID_PATH"}
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return {"success": false, "error": "cannot write file", "code": "WRITE_FAILED"}
	f.store_string(String(params["content"]))
	f.close()
	EditorInterface.get_resource_filesystem().scan()
	return {"success": true, "path": path}


func _list_characters(params: Dictionary) -> Dictionary:
	if not _has_dialogic():
		return _fail_no_dialogic()
	var files: Array = []
	_scan_ext(_res(params.get("dir", "res://")), ".dch", files)
	return {"success": true, "characters": files}


func _read_character(params: Dictionary) -> Dictionary:
	var path := _res(params["path"])
	if not ResourceLoader.exists(path):
		return {"success": false, "error": "character not found", "code": "NOT_FOUND"}
	var char := ResourceLoader.load(path)
	if char == null:
		return {"success": false, "error": "failed to load character", "code": "LOAD_FAILED"}
	return {
		"success": true,
		"display_name": char.display_name,
		"nicknames": char.nicknames,
		"color": char.color.to_html(false),
		"description": char.description,
		"default_portrait": char.default_portrait,
		"portraits": char.portraits.keys(),
	}


func _create_character(params: Dictionary) -> Dictionary:
	var path := _res(params["path"])
	if not path.ends_with(".dch"):
		return {"success": false, "error": "character path must end with .dch", "code": "INVALID_PATH"}
	if not _has_dialogic():
		return _fail_no_dialogic()
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var char_script := load("res://addons/dialogic/Resources/character.gd")
	if char_script == null:
		return _fail_no_dialogic()
	var char = char_script.new()
	char.display_name = String(params["display_name"])
	if params.has("color"):
		char.color = Color(String(params["color"]))
	if params.has("portrait_image") and String(params["portrait_image"]) != "":
		char.add_portrait("Default", _res(params["portrait_image"]))
		char.default_portrait = "Default"
	var err := ResourceSaver.save(char, path)
	if err != OK:
		return {"success": false, "error": "save failed (code %d)" % err, "code": "SAVE_FAILED"}
	EditorInterface.get_resource_filesystem().scan()
	return {"success": true, "path": path}


func _get_variables(_params: Dictionary) -> Dictionary:
	if not _has_dialogic():
		return _fail_no_dialogic()
	var vars_setting = ProjectSettings.get_setting("dialogic/variables", {})
	return {"success": true, "variables": vars_setting}


func _set_variable(params: Dictionary) -> Dictionary:
	if not _has_dialogic():
		return _fail_no_dialogic()
	var name := String(params["name"])
	if name.is_empty():
		return {"success": false, "error": "variable name required", "code": "INVALID_PARAMS"}
	var current = ProjectSettings.get_setting("dialogic/variables", {})
	if typeof(current) != TYPE_DICTIONARY:
		current = {}
	var parts := name.split(".")
	var cursor: Dictionary = current
	for i in parts.size() - 1:
		var key := parts[i]
		if typeof(cursor.get(key)) != TYPE_DICTIONARY:
			cursor[key] = {}
		cursor = cursor[key]
	cursor[parts[parts.size() - 1]] = params["value"]
	ProjectSettings.set_setting("dialogic/variables", current)
	ProjectSettings.save_custom(ProjectSettings.globalize_path("res://project.godot"))
	return {"success": true, "name": name}


func _list_styles(_params: Dictionary) -> Dictionary:
	if not _has_dialogic():
		return _fail_no_dialogic()
	var files: Array = []
	_scan_ext("res://", ".tres", files)
	var styles := []
	for f in files:
		var res = ResourceLoader.load(f, "", ResourceLoader.CACHE_MODE_REUSE)
		if res == null:
			continue
		var script = res.get_script()
		if script == null:
			continue
		if String(script.resource_path).contains("dialogic_style"):
			styles.append(f)
	return {"success": true, "styles": styles}


func _list_glossary(_params: Dictionary) -> Dictionary:
	if not _has_dialogic():
		return _fail_no_dialogic()
	var glossary_files: Array = ProjectSettings.get_setting("dialogic/glossary/glossary_files", [])
	var out := []
	for f in glossary_files:
		var path := String(f)
		if path.begins_with("uid://"):
			var uid: int = ResourceUID.text_to_id(path)
			if uid != -1:
				path = ResourceUID.get_id_path(uid)
		if path.is_empty():
			continue
		var res = ResourceLoader.load(path)
		if res == null:
			continue
		var entries := []
		for key in res.entries.keys():
			var e: Dictionary = res.entries[key]
			entries.append({"key": key, "name": e.get("name", key), "text": e.get("text", "")})
		out.append({"path": path, "entries": entries})
	return {"success": true, "glossaries": out}


func _add_glossary(params: Dictionary) -> Dictionary:
	var path := _res(params["path"])
	var res = ResourceLoader.load(path)
	if res == null:
		return {"success": false, "error": "glossary not found", "code": "NOT_FOUND"}
	var entry := {
		"name": String(params["name"]),
		"text": String(params.get("text", "")),
	}
	var added: bool = res.try_add_entry(entry)
	if added:
		var err := ResourceSaver.save(res, path)
		if err != OK:
			return {"success": false, "error": "save failed (code %d)" % err, "code": "SAVE_FAILED"}
	return {"success": added, "key": params["key"]}
