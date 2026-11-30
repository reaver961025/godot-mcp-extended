@tool
class_name MCPUIDSuite
extends MCPExtension
## UID tools: Godot 4.4+ resource UIDs. Reads are text-safe (sidecar files
## and .tscn/.tres headers) so they never register anything; only
## uid.update mutates the ResourceUID registry. "uid" on-demand group.


const GROUP := "uid"
const GROUP_DESC := "Resource UID tools: lookup, missing UID detection and refresh"
const GROUP_KW := ["uid", "unique", "id", "resource", "uid_file", "sidecar", "missing"]


func register(registry: MCPToolRegistry, _server: Node) -> void:
	var g := func(desc: String) -> MCPToolOptions:
		return MCPToolOptions.new().with_description(desc).with_group(GROUP, GROUP_DESC, GROUP_KW)

	registry.add("uid.get", _uid_get, g.call("Get the uid:// string of a res:// file (.uid sidecar or .tscn/.tres header; empty when it has none). Never registers.").mark_read_only()
		.with_schema({"type": "object", "properties": {"path": {"type": "string"}}, "required": ["path"]}))
	registry.add("uid.lookup", _uid_lookup, g.call("Resolve a numeric UID to its res:// path (empty when unknown).").mark_read_only()
		.with_schema({"type": "object", "properties": {"uid": {"type": "integer"}}, "required": ["uid"]}))
	registry.add("uid.list_missing", _list_missing, g.call("List res:// assets that have no UID yet (no sidecar, no header uid).").mark_read_only()
		.with_schema({"type": "object", "properties": {"limit": {"type": "integer", "default": 100}}}))
	registry.add("uid.update", _update, g.call("Register assets without UID in ResourceUID (sidecars are written by the editor on save/scan). Idempotent.")
		.with_schema({"type": "object", "properties": {}}))


## Extract the uid:// string of a file WITHOUT registering anything:
## .uid sidecar first, then the header of .tscn/.tres text resources.
func _extract_uid(path: String) -> String:
	var sidecar := path + ".uid"
	if FileAccess.file_exists(sidecar):
		var f := FileAccess.open(sidecar, FileAccess.READ)
		if f != null:
			var text := f.get_as_text().strip_edges()
			f.close()
			if text.begins_with("uid://"):
				return text
	if path.ends_with(".tscn") or path.ends_with(".tres"):
		var f := FileAccess.open(path, FileAccess.READ)
		if f != null:
			f.seek(0)
			var header := f.get_line()
			var rest := ""
			while not f.eof_reached() and header.length() < 600:
				rest = f.get_line()
				if rest.is_empty():
					break
				header += "\n" + rest
			f.close()
			var idx := header.find("uid=\"uid://")
			if idx >= 0:
				var end := header.find("\"", idx + 6)
				if end > idx:
					return header.substr(idx + 6, end - idx - 6)
	return ""


func _uids_supported() -> bool:
	return Engine.get_version_info().get("minor", 0) >= 4


func _uid_get(params: Dictionary) -> Dictionary:
	var path := String(params.get("path", ""))
	if not FileAccess.file_exists(path):
		return MCPDataUtil.err("NOT_FOUND", "file not found: %s" % path)
	if not _uids_supported():
		return MCPDataUtil.ok({"path": path, "uid": "", "has_uid": false,
			"note": "this Godot version predates UIDs (4.4+)"})
	var uid := _extract_uid(path)
	return MCPDataUtil.ok({"path": path, "uid": uid, "has_uid": not uid.is_empty()})


func _uid_lookup(params: Dictionary) -> Dictionary:
	var id := int(params.get("uid", 0))
	if id <= 0:
		return MCPDataUtil.err("INVALID_PARAMS", "uid must be a positive integer")
	if not _uids_supported():
		return MCPDataUtil.ok({"uid": id, "path": "",
			"note": "this Godot version predates UIDs (4.4+)"})
	var path := ResourceUID.get_id_path(id)
	return MCPDataUtil.ok({"uid": id, "uid_text": ResourceUID.id_to_text(id), "path": path})


func _walk_assets() -> Array:
	var files: Array = []
	MCPDataUtil.walk_files("res://", [".tscn", ".tres", ".gd", ".gdshader", ".gdshaderinc"], files, 2000)
	return files


func _list_missing(params: Dictionary) -> Dictionary:
	if not _uids_supported():
		return MCPDataUtil.ok({"missing": [], "count": 0,
			"note": "this Godot version predates UIDs (4.4+)"})
	var missing: Array = []
	for f in _walk_assets():
		if _extract_uid(f).is_empty():
			missing.append(f)
			if missing.size() >= int(params.get("limit", 100)):
				break
	return MCPDataUtil.ok({"missing": missing, "count": missing.size()})


func _update(_params: Dictionary) -> Dictionary:
	if not _uids_supported():
		return MCPDataUtil.err("UNSUPPORTED", "this Godot version predates UIDs (4.4+)")
	var added: Array = []
	for f in _walk_assets():
		if _extract_uid(f).is_empty():
			var id := ResourceUID.create_id_for_path(f)
			added.append({"path": f, "uid": id, "uid_text": ResourceUID.id_to_text(id)})
	return MCPDataUtil.ok({"added": added, "count": added.size(),
		"note": "the editor writes .uid sidecars when the filesystem refreshes" if not added.is_empty() else "nothing to add"})
