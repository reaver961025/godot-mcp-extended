@tool
class_name MCPTranslationSuite
extends MCPExtension
## Translation tools: CSV translation tables, .po files and project
## registration. All tools live in the "translation" on-demand group.


const GROUP := "translation"
const GROUP_DESC := "Translation tools: CSV tables, PO files and locale registration"
const GROUP_KW := ["translation", "locale", "csv", "po", "i18n", "gettext", "localization", "language"]

const SETTING := "internationalization/locale/translations"


func register(registry: MCPToolRegistry, _server: Node) -> void:
	var g := func(desc: String) -> MCPToolOptions:
		return MCPToolOptions.new().with_description(desc).with_group(GROUP, GROUP_DESC, GROUP_KW)

	registry.add("translation.list", _list, g.call("List translation files (.csv, .po) plus the project's registered translations (project.godot).").mark_read_only()
		.with_schema({"type": "object", "properties": {"dir": {"type": "string", "default": "res://"}}}))
	registry.add("translation.read", _read, g.call("Read a CSV translation table: keys with every locale column.").mark_read_only()
		.with_schema({"type": "object", "properties": {"path": {"type": "string"}}, "required": ["path"]}))
	registry.add("translation.create", _create, g.call("Create a CSV translation table with headers [key, locale1, locale2, ...].")
		.with_schema({"type": "object", "properties": {
			"path": {"type": "string"}, "locales": {"type": "array", "items": {"type": "string"}}},
			"required": ["path", "locales"]}))
	registry.add("translation.add_key", _add_key, g.call("Add a row (key + translations per locale) to a CSV table.")
		.with_schema({"type": "object", "properties": {
			"path": {"type": "string"}, "key": {"type": "string"},
			"values": {"type": "object", "description": "{locale: text}"}},
			"required": ["path", "key"]}))
	registry.add("translation.remove_key", _remove_key, g.call("Remove a row (key and its translations) from a CSV table.").mark_destructive()
		.with_schema({"type": "object", "properties": {
			"path": {"type": "string"}, "key": {"type": "string"}},
			"required": ["path", "key"]}))
	registry.add("translation.write", _write, g.call("Write a full CSV table (replaces rows): rows is [{\"key\":..,\"values\":{locale: text}}].")
		.with_schema({"type": "object", "properties": {
			"path": {"type": "string"}, "rows": {"type": "array", "items": {"type": "object"}}},
			"required": ["path", "rows"]}))
	registry.add("translation.create_po", _create_po, g.call("Create a .po (gettext) file from a CSV table: msgid = key, msgstr per locale.")
		.with_schema({"type": "object", "properties": {
			"path": {"type": "string"}, "csv": {"type": "string"}, "locale": {"type": "string"}},
			"required": ["path", "csv", "locale"]}))
	registry.add("translation.register", _register, g.call("Register a translation file in project.godot (internationalization/locale/translations).")
		.with_schema({"type": "object", "properties": {"path": {"type": "string"}}, "required": ["path"]}))
	registry.add("translation.unregister", _unregister, g.call("Remove a translation file from project.godot's registered list.")
		.with_schema({"type": "object", "properties": {"path": {"type": "string"}}, "required": ["path"]}))


func _read_csv(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var lines := []
	while not f.eof_reached():
		var line := f.get_line()
		if not line.is_empty():
			lines.append(line)
	f.close()
	if lines.is_empty():
		return {"headers": [], "rows": {}}
	var headers := _split_csv(lines[0])
	var rows := {}
	for i in range(1, lines.size()):
		var cells := _split_csv(lines[i])
		if cells.is_empty():
			continue
		var row := {}
		for c in range(1, headers.size()):
			row[headers[c]] = cells[c] if c < cells.size() else ""
		rows[cells[0]] = row
	return {"headers": headers, "rows": rows}


func _split_csv(line: String) -> Array:
	var out: Array = []
	var cur := ""
	var in_quotes := false
	var i := 0
	while i < line.length():
		var ch := line[i]
		if in_quotes:
			if ch == "\"" and i + 1 < line.length() and line[i + 1] == "\"":
				cur += "\""
				i += 1
			elif ch == "\"":
				in_quotes = false
			else:
				cur += ch
		else:
			if ch == "\"":
				in_quotes = true
			elif ch == ",":
				out.append(cur)
				cur = ""
			else:
				cur += ch
		i += 1
	out.append(cur)
	return out


func _csv_cell(s: String) -> String:
	return "\"" + s.replace("\"", "\"\"") + "\""


func _write_csv(path: String, headers: Array, rows: Array) -> int:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return FAILED
	f.store_line(",".join(headers.map(func(h): return _csv_cell(String(h)))))
	for row in rows:
		var cells := [String(row.get("key", ""))]
		var values: Dictionary = row.get("values", {})
		for i in range(1, headers.size()):
			cells.append(String(values.get(headers[i], "")))
		f.store_line(",".join(cells.map(func(c): return _csv_cell(c))))
	f.close()
	return OK


func _list(params: Dictionary) -> Dictionary:
	var files: Array = []
	MCPDataUtil.walk_files(String(params.get("dir", "res://")), [".csv", ".po"], files, 200)
	var registered: Array = []
	if ProjectSettings.has_setting(SETTING):
		registered = ProjectSettings.get_setting(SETTING)
	return MCPDataUtil.ok({"files": files, "registered": registered})


func _read(params: Dictionary) -> Dictionary:
	var path := String(params.get("path", ""))
	if not FileAccess.file_exists(path):
		return MCPDataUtil.err("NOT_FOUND", "translation table not found: %s" % path)
	var csv := _read_csv(path)
	return MCPDataUtil.ok({"path": path, "locales": csv.get("headers", []).slice(1),
		"keys": csv.get("rows", {}).keys(), "rows": csv.get("rows", {}), "count": csv.get("rows", {}).size()})


func _create(params: Dictionary) -> Dictionary:
	var path := String(params.get("path", ""))
	if not path.ends_with(".csv"):
		return MCPDataUtil.err("INVALID_PATH", "path must be .csv")
	if FileAccess.file_exists(path):
		return MCPDataUtil.err("ALREADY_EXISTS", "file already exists: %s" % path)
	var locales: Array = params.get("locales", [])
	for l in locales:
		if not String(l).is_valid_identifier():
			return MCPDataUtil.err("INVALID_PARAMS", "locale is not valid: %s" % l)
	var e := _write_csv(path, ["key"] + locales, [])
	if e != OK:
		return MCPDataUtil.err("WRITE_FAILED", "cannot write: %s" % path)
	return MCPDataUtil.ok({"path": path, "locales": locales})


func _add_key(params: Dictionary) -> Dictionary:
	var path := String(params.get("path", ""))
	if not FileAccess.file_exists(path):
		return MCPDataUtil.err("NOT_FOUND", "translation table not found: %s" % path)
	var csv := _read_csv(path)
	var headers: Array = csv.get("headers", [])
	if headers.is_empty():
		return MCPDataUtil.err("INVALID_RESOURCE", "CSV table has no header row")
	var key := String(params.get("key", ""))
	if key.is_empty():
		return MCPDataUtil.err("INVALID_PARAMS", "key is empty")
	var rows: Dictionary = csv.get("rows", {})
	if rows.has(key):
		return MCPDataUtil.err("ALREADY_EXISTS", "key already present: %s" % key)
	var values: Dictionary = params.get("values", {})
	var new_row := {}
	for l in headers.slice(1):
		new_row[l] = String(values.get(l, ""))
	var out_rows := []
	for k in rows:
		out_rows.append({"key": k, "values": rows[k]})
	out_rows.append({"key": key, "values": new_row})
	var e := _write_csv(path, headers, out_rows)
	if e != OK:
		return MCPDataUtil.err("WRITE_FAILED", "cannot write: %s" % path)
	return MCPDataUtil.ok({"path": path, "key": key, "values": new_row})


func _write(params: Dictionary) -> Dictionary:
	var path := String(params.get("path", ""))
	if not FileAccess.file_exists(path):
		return MCPDataUtil.err("NOT_FOUND", "translation table not found: %s" % path)
	var csv := _read_csv(path)
	var headers: Array = csv.get("headers", [])
	if headers.is_empty():
		return MCPDataUtil.err("INVALID_RESOURCE", "CSV table has no header row")
	var e := _write_csv(path, headers, params.get("rows", []))
	if e != OK:
		return MCPDataUtil.err("WRITE_FAILED", "cannot write: %s" % path)
	return MCPDataUtil.ok({"path": path, "rows": params.get("rows", []).size()})


func _remove_key(params: Dictionary) -> Dictionary:
	var path := String(params.get("path", ""))
	if not FileAccess.file_exists(path):
		return MCPDataUtil.err("NOT_FOUND", "translation table not found: %s" % path)
	var key := String(params.get("key", ""))
	if key.is_empty():
		return MCPDataUtil.err("INVALID_PARAMS", "key is empty")
	var csv := _read_csv(path)
	var headers: Array = csv.get("headers", [])
	if headers.is_empty():
		return MCPDataUtil.err("INVALID_RESOURCE", "CSV table has no header row")
	var rows: Dictionary = csv.get("rows", {})
	if not rows.has(key):
		return MCPDataUtil.err("NOT_FOUND", "key not present: %s (translation.read lists them)" % key)
	var removed: Dictionary = rows[key]
	rows.erase(key)
	var out_rows := []
	for k in rows:
		out_rows.append({"key": k, "values": rows[k]})
	var e := _write_csv(path, headers, out_rows)
	if e != OK:
		return MCPDataUtil.err("WRITE_FAILED", "cannot write: %s" % path)
	return MCPDataUtil.ok({"path": path, "removed": key, "values": removed, "rows": out_rows.size()})


func _create_po(params: Dictionary) -> Dictionary:
	var path := String(params.get("path", ""))
	if not path.ends_with(".po"):
		return MCPDataUtil.err("INVALID_PATH", "path must be .po")
	if FileAccess.file_exists(path):
		return MCPDataUtil.err("ALREADY_EXISTS", "file already exists: %s" % path)
	var locale := String(params.get("locale", ""))
	var csv := _read_csv(String(params.get("csv", "")))
	var rows: Dictionary = csv.get("rows", {})
	if not rows.is_empty() and not locale in csv.get("headers", []):
		return MCPDataUtil.err("INVALID_PARAMS", "locale column not in the CSV: %s" % locale)
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return MCPDataUtil.err("WRITE_FAILED", "cannot write: %s" % path)
	f.store_line("# Godot translation for locale %s" % locale)
	f.store_line("msgid \"\"")
	f.store_line("msgstr \"\"")
	f.store_line("\"Language: %s\\n\"" % locale)
	f.store_line("")
	for key in rows:
		var msgstr := String(rows[key].get(locale, ""))
		f.store_line("msgid \"%s\"" % key)
		f.store_line("msgstr \"%s\"" % msgstr)
		f.store_line("")
	f.close()
	return MCPDataUtil.ok({"path": path, "locale": locale, "entries": rows.size()})


func _registered_list() -> Array:
	return ProjectSettings.get_setting(SETTING) if ProjectSettings.has_setting(SETTING) else []


func _register(params: Dictionary) -> Dictionary:
	var path := String(params.get("path", ""))
	if not FileAccess.file_exists(path):
		return MCPDataUtil.err("NOT_FOUND", "translation file not found: %s" % path)
	var current := _registered_list()
	if not current is Array:
		current = []
	if current.has(path):
		return MCPDataUtil.ok({"path": path, "note": "already registered"})
	current.append(path)
	ProjectSettings.set_setting(SETTING, PackedStringArray(current))
	var e := ProjectSettings.save_custom(ProjectSettings.globalize_path("res://project.godot"))
	if e != OK:
		return MCPDataUtil.err("SAVE_FAILED", "cannot save project.godot (code %d)" % e)
	return MCPDataUtil.ok({"path": path, "registered": current})


func _unregister(params: Dictionary) -> Dictionary:
	var path := String(params.get("path", ""))
	var current := _registered_list()
	if not current is Array or not current.has(path):
		return MCPDataUtil.ok({"path": path, "note": "was not registered"})
	current.erase(path)
	ProjectSettings.set_setting(SETTING, PackedStringArray(current))
	var e := ProjectSettings.save_custom(ProjectSettings.globalize_path("res://project.godot"))
	if e != OK:
		return MCPDataUtil.err("SAVE_FAILED", "cannot save project.godot (code %d)" % e)
	return MCPDataUtil.ok({"path": path, "registered": current})
