@tool
extends RefCounted
## Script commands: read, write and validate GDScript files through the
## editor filesystem.


func register(registry: MCPToolRegistry, _server: Node) -> void:
	registry.add("script.read", _read,
		MCPToolOptions.new() \
			.with_description("Read a GDScript file with line numbers (paged).") \
			.mark_read_only() \
			.with_schema({
				"type": "object",
				"properties": {
					"path": {"type": "string"},
					"line_start": {"type": "integer", "default": 1},
					"line_count": {"type": "integer", "default": 400},
				},
				"required": ["path"],
			}))
	registry.add("script.write", _write,
		MCPToolOptions.new() \
			.with_description("Write a GDScript file (create or overwrite).") \
			.with_schema({
				"type": "object",
				"properties": {"path": {"type": "string"}, "content": {"type": "string"}},
				"required": ["path", "content"],
			}))
	registry.add("script.check", _check,
		MCPToolOptions.new() \
			.with_description("Validate a GDScript file: parse it and report errors with line numbers.") \
			.mark_read_only() \
			.with_schema({
				"type": "object",
				"properties": {"path": {"type": "string"}},
				"required": ["path"],
			}))
	registry.add("script.list", _list,
		MCPToolOptions.new() \
			.with_description("List GDScript files under a directory.") \
			.mark_read_only() \
			.with_schema({
				"type": "object",
				"properties": {"dir": {"type": "string", "default": "res://"}},
			}))
	registry.add("script.run_snippet", _run_snippet,
		MCPToolOptions.new() \
			.with_description("Execute a short GDScript expression in the editor context. The expression is evaluated with an `EditorInterface` binding; use it for quick queries, not heavy work.") \
			.with_schema({
				"type": "object",
				"properties": {"code": {"type": "string"}},
				"required": ["code"],
			}))


func _read(params: Dictionary) -> Dictionary:
	var path := _res(params.get("path", ""))
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {"success": false, "error": "cannot open %s" % path, "code": "READ_FAILED"}
	var lines := f.get_as_text().split("\n")
	f.close()
	var start := maxi(1, int(params.get("line_start", 1)))
	var count := maxi(1, int(params.get("line_count", 400)))
	var end := mini(lines.size(), start - 1 + count)
	var out := ""
	for i in range(start - 1, end):
		out += "%d\t%s\n" % [i + 1, lines[i]]
	return {"success": true, "content": out, "total_lines": lines.size()}


func _write(params: Dictionary) -> Dictionary:
	var path := _res(params.get("path", ""))
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return {"success": false, "error": "cannot write %s" % path, "code": "WRITE_FAILED"}
	f.store_string(String(params.get("content", "")))
	f.close()
	EditorInterface.get_resource_filesystem().scan()
	return {"success": true, "path": path}


func _check(params: Dictionary) -> Dictionary:
	var path := _res(params.get("path", ""))
	if not FileAccess.file_exists(path):
		return {"success": false, "error": "file not found", "code": "NOT_FOUND"}
	var script := GDScript.new()
	script.source_code = FileAccess.get_file_as_string(path)
	var err := script.reload()
	if err != OK:
		return {"success": false, "error": "parse/compile error in %s" % path, "code": "COMPILATION_FAILED"}
	return {"success": true, "valid": true, "path": path}


func _list(params: Dictionary) -> Dictionary:
	var dir_path := _res(params.get("dir", "res://"))
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return {"success": false, "error": "cannot open dir", "code": "NOT_FOUND"}
	var files := []
	_list_gd_recursive(dir_path, files, 0)
	return {"success": true, "files": files}


func _list_gd_recursive(path: String, out: Array, depth: int) -> void:
	if depth > 8:
		return
	var dir := DirAccess.open(path)
	if dir == null:
		return
	dir.list_dir_begin()
	var name := dir.get_next()
	while name != "":
		if name.begins_with("."):
			name = dir.get_next()
			continue
		var full := path.path_join(name)
		if dir.current_is_dir():
			_list_gd_recursive(full, out, depth + 1)
		elif name.ends_with(".gd"):
			out.append(full)
		name = dir.get_next()


func _run_snippet(params: Dictionary) -> Dictionary:
	var code := String(params.get("code", ""))
	var expr := Expression.new()
	# Bind the singletons snippets realistically need: the expression
	# sandbox cannot resolve global classes (Engine, ProjectSettings…)
	# by itself — unbound names fail with "Invalid named index".
	var err := expr.parse(code, ["EditorInterface", "Engine", "ProjectSettings", "ResourceLoader"])
	if err != OK:
		return {"success": false, "error": "parse error: %s" % expr.get_error_text(), "code": "PARSE_ERROR"}
	# base_instance must be a live object: with null, method calls on
	# constructed objects inside the expression fail with "self can't be
	# used because instance is null" under Godot 4.7's expression sandbox.
	var result = expr.execute([EditorInterface, Engine, ProjectSettings, ResourceLoader], self, false)
	if expr.has_execute_failed():
		return {"success": false, "error": expr.get_error_text(), "code": "EXECUTE_FAILED"}
	return {"success": true, "value": str(result)}


func _res(p) -> String:
	var s := String(p)
	if s.is_empty() or s.begins_with("res://") or s.begins_with("user://"):
		return s
	return "res://" + s
