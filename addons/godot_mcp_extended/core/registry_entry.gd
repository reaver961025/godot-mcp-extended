@tool
class_name MCPRegistryEntry
extends RefCounted
## Publishes this editor instance to the machine-wide registry the Go MCP
## server reads: <registry_dir>/projects.json plus a per-instance token file.


## Resolve the registry directory (env override > OS convention).
static func registry_dir() -> String:
	var dir := OS.get_environment("GODOT_MCP_REGISTRY_DIR")
	if not dir.is_empty():
		return dir
	match OS.get_name():
		"Windows":
			var app := OS.get_environment("APPDATA")
			if app.is_empty():
				app = OS.get_environment("USERPROFILE")
			if app.is_empty():
				return OS.get_user_data_dir().path_join("godot-mcp-extended")
			return app.replace("\\", "/").path_join("godot-mcp-extended")
		"macOS":
			var home := OS.get_environment("HOME")
			if home.is_empty():
				return "/tmp/godot-mcp-extended"
			return home.path_join("Library/Application Support/godot-mcp-extended")
		_:
			var xdg := OS.get_environment("XDG_DATA_HOME")
			if not xdg.is_empty():
				return xdg.path_join("godot-mcp-extended")
			var home2 := OS.get_environment("HOME")
			if home2.is_empty():
				return "/tmp/godot-mcp-extended"
			return home2.path_join(".local/share/godot-mcp-extended")


static func projects_path() -> String:
	return registry_dir().path_join("projects.json")


## Canonical project path used as matching key by the Go server.
static func project_key() -> String:
	var path := ProjectSettings.globalize_path("res://")
	if path.ends_with("/"):
		path = path.substr(0, path.length() - 1)
	if OS.get_name() == "Windows" or OS.get_name() == "macOS":
		path = path.to_lower()
	return path


## Entries read back from JSON carry floats (GDScript parses every number as
## float and a re-written entry would become "pid": 5833.0, which the Go
## server cannot parse), so normalize the numeric fields before writing.
static func _normalize(entries: Array) -> void:
	for e in entries:
		if typeof(e) != TYPE_DICTIONARY:
			continue
		for key in ["port", "pid", "started_at"]:
			e[key] = int(e.get(key, 0))


## Write (or refresh) the registry entry for this editor instance and the
## token file. Returns the absolute token path.
static func publish(port: int, token: String) -> String:
	var dir := registry_dir()
	DirAccess.make_dir_recursive_absolute(dir)
	var token_path := dir.path_join("token_%d.txt" % OS.get_process_id())
	var tf := FileAccess.open(token_path, FileAccess.WRITE)
	if tf != null:
		tf.store_string(token)

	var entry := {
		"project_path": project_key(),
		"port": port,
		"token_path": ProjectSettings.globalize_path(token_path),
		"pid": OS.get_process_id(),
		"started_at": int(Time.get_unix_time_from_system()),
		"godot_version": String(Engine.get_version_info().get("string", "")),
	}

	# Read-modify-write the shared projects.json, dropping stale entries for
	# this project (single-editor-per-project is the normal case).
	var entries := []
	var pf := FileAccess.open(projects_path(), FileAccess.READ)
	if pf != null:
		var parsed = JSON.parse_string(pf.get_as_text())
		if typeof(parsed) == TYPE_ARRAY:
			for e in parsed:
				if typeof(e) == TYPE_DICTIONARY and String(e.get("project_path", "")) != entry["project_path"]:
					entries.append(e)
	entries.append(entry)
	entries.sort_custom(func(a, b) -> bool: return int(a.get("started_at", 0)) < int(b.get("started_at", 0)))
	_normalize(entries)

	var out := FileAccess.open(projects_path(), FileAccess.WRITE)
	if out != null:
		out.store_string(JSON.stringify(entries, "\t"))
	return ProjectSettings.globalize_path(token_path)


## Remove this instance's entry from the registry (editor shutdown).
static func unpublish() -> void:
	var pid := OS.get_process_id()
	var pf := FileAccess.open(projects_path(), FileAccess.READ)
	if pf == null:
		return
	var parsed = JSON.parse_string(pf.get_as_text())
	if typeof(parsed) != TYPE_ARRAY:
		return
	var entries := []
	for e in parsed:
		if typeof(e) == TYPE_DICTIONARY and int(e.get("pid", -1)) != pid:
			entries.append(e)
	_normalize(entries)
	var out := FileAccess.open(projects_path(), FileAccess.WRITE)
	if out != null:
		out.store_string(JSON.stringify(entries, "\t"))
