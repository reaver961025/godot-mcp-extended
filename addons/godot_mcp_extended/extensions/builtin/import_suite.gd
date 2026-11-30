@tool
class_name MCPImportSuite
extends MCPExtension
## Import tools: read and edit the .import sidecar files Godot generates
## for imported assets. All tools live in the "import" on-demand group.


const GROUP := "import"
const GROUP_DESC := "Import tools: .import sidecar files and importer options"
const GROUP_KW := ["import", "importer", "options", "texture", "sidecar", "reimport", "flags"]


func register(registry: MCPToolRegistry, _server: Node) -> void:
	var g := func(desc: String) -> MCPToolOptions:
		return MCPToolOptions.new().with_description(desc).with_group(GROUP, GROUP_DESC, GROUP_KW)

	registry.add("import.list", _list, g.call("List .import files (or one asset's) with their importer type.").mark_read_only()
		.with_schema({"type": "object", "properties": {
			"asset": {"type": "string", "description": "List just this asset (path without .import)."}}}))
	registry.add("import.read", _read, g.call("Read an .import file: importer, source file, and all option values.").mark_read_only()
		.with_schema({"type": "object", "properties": {"path": {"type": "string"}}, "required": ["path"]}))
	registry.add("import.write", _write, g.call("Set importer options in an .import file (e.g. compress/mode, mipmaps/generate). The editor applies them on next reimport.")
		.with_schema({"type": "object", "properties": {
			"path": {"type": "string"}, "options": {"type": "object", "description": "{key: value} inside [params]"}},
			"required": ["path", "options"]}))


func _import_path(params: Dictionary) -> String:
	var path := String(params.get("path", ""))
	if path.is_empty():
		path = String(params.get("asset", ""))
	if path.is_empty():
		return ""
	if not path.ends_with(".import") and FileAccess.file_exists(path + ".import"):
		path = path + ".import"
	return path


func _list(params: Dictionary) -> Dictionary:
	var asset := String(params.get("asset", ""))
	var files: Array = []
	if asset != "":
		var p := asset if asset.ends_with(".import") else asset + ".import"
		files = [p] if FileAccess.file_exists(p) else []
	else:
		MCPDataUtil.walk_files("res://", [".import"], files, 300)
	var out: Array = []
	for f in files:
		var parsed := _parse(f)
		if parsed.is_empty():
			continue
		out.append({"path": f,
			"importer": parsed.get("_importer", ""),
			"source": parsed.get("source_file", "")})
	return MCPDataUtil.ok({"imports": out, "count": out.size()})


## Parse [remap] and [params] sections into one dict; _importer/source_file
## live in [remap].
func _parse(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var out := {}
	var section := ""
	while not f.eof_reached():
		var line := f.get_line().strip_edges()
		if line.is_empty() or line.begins_with(";"):
			continue
		if line.begins_with("[") and line.ends_with("]"):
			section = line.substr(1, line.length() - 2)
			continue
		var eq := line.find("=")
		if eq < 0:
			continue
		var key := line.substr(0, eq).strip_edges()
		var val := line.substr(eq + 1).strip_edges()
		if section == "remap":
			out[key] = val
		elif section == "params":
			out["params/" + key] = val
	f.close()
	return out


func _read(params: Dictionary) -> Dictionary:
	var path := _import_path(params)
	if path.is_empty() or not FileAccess.file_exists(path):
		return MCPDataUtil.err("NOT_FOUND", ".import file not found")
	var parsed := _parse(path)
	if parsed.is_empty():
		return MCPDataUtil.err("PARSE_FAILED", "cannot parse: %s" % path)
	var params_dict := {}
	for key in parsed:
		if String(key).begins_with("params/"):
			params_dict[String(key).trim_prefix("params/")] = parsed[key]
	return MCPDataUtil.ok({"path": path, "importer": parsed.get("_importer", ""),
		"source_file": parsed.get("source_file", ""), "dest_files": parsed.get("dest_files", ""),
		"params": params_dict})


func _write(params: Dictionary) -> Dictionary:
	var path := _import_path(params)
	if path.is_empty() or not FileAccess.file_exists(path):
		return MCPDataUtil.err("NOT_FOUND", ".import file not found")
	var options: Dictionary = params.get("options", {})
	if options.is_empty():
		return MCPDataUtil.err("INVALID_PARAMS", "options is empty")
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return MCPDataUtil.err("READ_FAILED", "cannot read: %s" % path)
	var lines := f.get_as_text().split("\n")
	f.close()

	# Replace or append each option inside the [params] section.
	var section_idx := -1
	for i in range(lines.size()):
		if lines[i].strip_edges() == "[params]":
			section_idx = i
			break
	if section_idx < 0:
		lines.append("")
		lines.append("[params]")
		section_idx = lines.size() - 1
	var applied: Array = []
	for key in options:
		var line := "%s=%s" % [key, str(options[key])]
		var found := false
		for i in range(section_idx + 1, lines.size()):
			var l := lines[i].strip_edges()
			if l.begins_with("[") and l.ends_with("]"):
				break  # next section
			if l.begins_with(key + "="):
				lines[i] = line
				found = true
				break
		if not found:
			lines.insert(section_idx + 1, line)
		applied.append(key)
	var f2 := FileAccess.open(path, FileAccess.WRITE)
	if f2 == null:
		return MCPDataUtil.err("WRITE_FAILED", "cannot write: %s" % path)
	f2.store_string("\n".join(lines))
	f2.close()
	return MCPDataUtil.ok({"path": path, "applied": applied,
		"note": "the editor applies these on the next reimport"})
