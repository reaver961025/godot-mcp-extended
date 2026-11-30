@tool
class_name MCPLogsSuite
extends MCPExtension
## Log tools: the game-run logs Godot writes to user://logs/ (the editor
## and the played game share that directory for a project).
## All tools live in the "logs" on-demand group.


const GROUP := "logs"
const GROUP_DESC := "Game log tools: user://logs read, tail and clear"
const GROUP_KW := ["logs", "log", "output", "console", "print", "errors", "tail", "user", "debug"]


func register(registry: MCPToolRegistry, _server: Node) -> void:
	var g := func(desc: String) -> MCPToolOptions:
		return MCPToolOptions.new().with_description(desc).with_group(GROUP, GROUP_DESC, GROUP_KW)

	registry.add("logs.list", _list, g.call("List log files under user://logs/ (one godot.log per game run, plus backups).").mark_read_only()
		.with_schema({"type": "object", "properties": {}}))
	registry.add("logs.read", _read, g.call("Read a log file (default user://logs/godot.log, the latest run): full text or the last N lines.")
		.mark_read_only()
		.with_schema({"type": "object", "properties": {
			"path": {"type": "string", "description": "user://logs/ relative name"},
			"tail": {"type": "integer", "description": "Return only the last N lines (0 = all)"},
			"filter": {"type": "string", "description": "Only lines containing this substring"}}}))
	registry.add("logs.clear", _clear, g.call("Delete every file under user://logs/. Destructive.")
		.mark_destructive())
	registry.add("logs.user_dir", _user_dir, g.call("Locate the project's user:// data directory (where logs live).").mark_read_only()
		.with_schema({"type": "object", "properties": {}}))


const LOGS_DIR := "user://logs"


func _list(_params: Dictionary) -> Dictionary:
	var d := DirAccess.open(LOGS_DIR)
	if d == null:
		return MCPDataUtil.ok({"logs": [], "count": 0,
			"note": "no logs yet (they appear after the first game run)"})
	var out: Array = []
	d.list_dir_begin()
	var entry := d.get_next()
	while entry != "":
		if not entry.begins_with("."):
			out.append({"name": entry, "size": FileAccess.open(LOGS_DIR + "/" + entry, FileAccess.READ).get_length() if FileAccess.file_exists(LOGS_DIR + "/" + entry) else 0})
		entry = d.get_next()
	out.sort_custom(func(a, b): return String(a["name"]) > String(b["name"]))
	return MCPDataUtil.ok({"dir": ProjectSettings.globalize_path(LOGS_DIR), "logs": out, "count": out.size()})


func _read(params: Dictionary) -> Dictionary:
	var path := String(params.get("path", "godot.log"))
	if not path.begins_with("user://") and not path.begins_with("/"):
		path = LOGS_DIR + "/" + path
	if not FileAccess.file_exists(path):
		return MCPDataUtil.err("NOT_FOUND", "log not found: %s (is it a fresh project?)" % path)
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return MCPDataUtil.err("READ_FAILED", "cannot read: %s" % path)
	var lines := Array(f.get_as_text().split("\n"))
	f.close()
	var filter := String(params.get("filter", ""))
	if filter != "":
		lines = lines.filter(func(l): return String(l).contains(filter))
	var tail := int(params.get("tail", 0))
	var total := lines.size()
	if tail > 0 and lines.size() > tail:
		lines = lines.slice(lines.size() - tail)
	return MCPDataUtil.ok({"path": path, "lines": lines, "line_count": lines.size(),
		"total_lines": total})


func _clear(_params: Dictionary) -> Dictionary:
	var d := DirAccess.open(LOGS_DIR)
	if d == null:
		return MCPDataUtil.ok({"deleted": [], "note": "no logs directory"})
	var deleted: Array = []
	d.list_dir_begin()
	var entry := d.get_next()
	while entry != "":
		if not entry.begins_with("."):
			var e := d.remove(entry)
			if e == OK:
				deleted.append(entry)
		entry = d.get_next()
	return MCPDataUtil.ok({"deleted": deleted, "count": deleted.size()})


func _user_dir(_params: Dictionary) -> Dictionary:
	return MCPDataUtil.ok({"user_dir": ProjectSettings.globalize_path("user://"),
		"logs_dir": ProjectSettings.globalize_path(LOGS_DIR)})
