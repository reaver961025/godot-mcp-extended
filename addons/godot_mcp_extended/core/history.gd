@tool
class_name MCPHistory
extends Node
## File-level undo/redo journal for every mutating MCP tool call.
##
## For each mutating call the journal snapshots the candidate files (res://
## paths present in the call params, the open scene, project.godot and the
## extension config) BEFORE the call runs, snapshots them again after, and
## records an entry only when bytes actually changed. undo() restores the
## before-bytes, redo() re-applies the after-bytes; open scenes are reloaded
## so the editor view matches the disk.
##
## The journal persists under res://.godot-mcp/ so it survives editor
## restarts. Node-tree edits made with the undo manager also land in Godot's
## own Ctrl+Z history (see scene_util.undoable); this journal covers every
## disk write regardless.

const DIR := "res://.godot-mcp"
const INDEX_FILE := DIR + "/history.json"
const SNAPSHOT_DIR := DIR + "/history"
const MAX_ENTRIES := 100
const MAX_TOTAL_BYTES := 48 * 1024 * 1024
const TRACKED_EXTENSIONS := [
	".tscn", ".tres", ".gd", ".gdshader", ".cfg", ".import", ".dtl",
	".dch", ".json", ".cs", ".res", ".escn", ".md", ".txt", ".godot",
]

var _entries: Array = []      # journal entries, oldest first
var _index := -1              # position of the last applied entry (redo cursor)
var _step_id := 0
var _active_steps: Dictionary = {}  # id -> {method, desc, before: {path: bytes|""}}
var _bus: Node


func _ready() -> void:
	_load()


func set_bus(bus: Node) -> void:
	_bus = bus


# ---- step lifecycle -------------------------------------------------------

## Begin tracking a mutating call: snapshot every candidate file.
func begin_step(method: String, desc: String, params: Dictionary) -> int:
	_step_id += 1
	var step := {
		"method": method,
		"desc": desc,
		"before": _snapshot(_candidate_paths(method, params)),
	}
	_active_steps[str(_step_id)] = step
	return _step_id


## Finish tracking: snapshot again and record the entry when files changed.
func finish_step(step_id: int) -> void:
	var key := str(step_id)
	if not _active_steps.has(key):
		return
	var step: Dictionary = _active_steps[key]
	_active_steps.erase(key)
	var after := _snapshot(step["before"].keys())
	var changed := []
	for path in step["before"].keys():
		var before: Variant = step["before"][path]
		var post: Variant = after[path]
		if not _same_bytes(before, post):
			changed.append(path)
	if changed.is_empty():
		return  # in-memory-only edit; the undo manager covers those

	# Truncate any redo tail: a new edit invalidates the redo cursor.
	while _entries.size() - 1 > _index:
		_drop_entry_files(_entries.pop_back())

	var id := "step_%d_%d" % [Time.get_ticks_msec(), step_id]
	var files := []
	for path in changed:
		var before: Variant = step["before"][path]
		var post: Variant = after[path]
		files.append({
			"path": path,
			"before_existed": before != null,
			"after_existed": post != null,
			"before_file": _store_blob(id, "before", path, before),
			"after_file": _store_blob(id, "after", path, post),
		})
	var entry := {
		"id": id,
		"ts": Time.get_datetime_string_from_system(true),
		"method": step["method"],
		"desc": step["desc"],
		"files": files,
	}
	_entries.append(entry)
	_index = _entries.size() - 1
	_trim()
	_save()
	if _bus != null:
		_bus.log("[history] %s — %d file(s) changed" % [step["method"], changed.size()])
		_bus.notify_history_changed()


func abandon_step(step_id: int) -> void:
	_active_steps.erase(str(step_id))


# ---- candidate paths ------------------------------------------------------

func _candidate_paths(method: String, params: Dictionary) -> Array:
	var paths := {}
	_collect_res_paths(params, paths)
	# The open scene and project.godot are the usual victims.
	var root := EditorInterface.get_edited_scene_root() if Engine.is_editor_hint() else null
	if root != null and root.scene_file_path != "":
		paths[root.scene_file_path] = true
	paths["res://project.godot"] = true
	paths[MCPExtension.DISABLED_CONFIG] = true
	# Scene saves after node edits: track all open scenes.
	if Engine.is_editor_hint():
		for open in EditorInterface.get_open_scenes():
			paths[open] = true
	return paths.keys()


func _collect_res_paths(node: Variant, out: Dictionary) -> void:
	match typeof(node):
		TYPE_STRING:
			var s := String(node)
			if s.begins_with("res://") and s.find("/") >= 0:
				var ext := s.get_extension().to_lower()
				if ext != "" and TRACKED_EXTENSIONS.has("." + ext):
					out[s] = true
		TYPE_DICTIONARY:
			for v in (node as Dictionary).values():
				_collect_res_paths(v, out)
		TYPE_ARRAY:
			for v in (node as Array):
				_collect_res_paths(v, out)


# ---- snapshots ------------------------------------------------------------

func _snapshot(paths: Array) -> Dictionary:
	var out := {}
	for p in paths:
		# Keep tracking even when the file does not exist yet (a step that
		# creates a file records before=null, after=bytes).
		if FileAccess.file_exists(p):
			out[p] = FileAccess.get_file_as_bytes(p)
		else:
			out[p] = null
	return out


func _same_bytes(a: Variant, b: Variant) -> bool:
	if a == null or b == null:
		return a == null and b == null
	return (a as PackedByteArray) == (b as PackedByteArray)


func _store_blob(entry_id: String, side: String, path: String, bytes: Variant) -> String:
	if bytes == null:
		return ""  # file did not exist on this side
	var dir := "%s/%s/%s" % [SNAPSHOT_DIR, entry_id, side]
	DirAccess.make_dir_recursive_absolute(dir)
	var safe := path.trim_prefix("res://").replace("/", "__")
	var target := "%s/%s" % [dir, safe]
	var f := FileAccess.open(target, FileAccess.WRITE)
	if f == null:
		return ""
	f.store_32(bytes.size())
	f.store_buffer(bytes)
	f.close()
	return target


func _file_size(relative: String) -> int:
	var f := FileAccess.open(relative, FileAccess.READ)
	if f == null:
		return 0
	var size := int(f.get_length())
	f.close()
	return size


func _load_blob(relative: String) -> Variant:
	if relative == "" or not FileAccess.file_exists(relative):
		return null
	var f := FileAccess.open(relative, FileAccess.READ)
	if f == null:
		return null
	var size := f.get_32()
	var bytes := f.get_buffer(size)
	f.close()
	return bytes


# ---- undo / redo ----------------------------------------------------------

func undo() -> Dictionary:
	if _index < 0:
		return {"success": false, "error": "nothing to undo", "code": "EMPTY"}
	var entry: Dictionary = _entries[_index]
	var restored := _apply_side(entry, "before")
	_index -= 1
	_save()
	_reload_affected(restored)
	if _bus != null:
		_bus.log("[history] undo %s" % String(entry.get("method", "?")))
		_bus.notify_history_changed()
	return {"success": true, "undone": entry["id"], "method": entry.get("method", ""), "files": restored}


func redo() -> Dictionary:
	if _index >= _entries.size() - 1:
		return {"success": false, "error": "nothing to redo", "code": "EMPTY"}
	var entry: Dictionary = _entries[_index + 1]
	var restored := _apply_side(entry, "after")
	_index += 1
	_save()
	_reload_affected(restored)
	if _bus != null:
		_bus.log("[history] redo %s" % String(entry.get("method", "?")))
		_bus.notify_history_changed()
	return {"success": true, "redone": entry["id"], "method": entry.get("method", ""), "files": restored}


func _apply_side(entry: Dictionary, side: String) -> Array:
	var restored := []
	for f in entry.get("files", []):
		var blob: Variant = _load_blob(String(f.get(side + "_file", "")))
		var existed := bool(f.get(side + "_existed", false))
		var path := String(f["path"])
		if not existed:
			# This side has no file: delete whatever exists now.
			if FileAccess.file_exists(path):
				DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
				restored.append(path)
			continue
		if blob == null:
			continue
		DirAccess.make_dir_recursive_absolute(path.get_base_dir())
		var writer := FileAccess.open(path, FileAccess.WRITE)
		if writer != null:
			writer.store_buffer(blob)
			writer.close()
			restored.append(path)
	return restored


## Reload open scenes and scripts so the editor reflects the restored files.
func _reload_affected(restored: Array) -> void:
	if not Engine.is_editor_hint() or restored.is_empty():
		return
	var open_scenes := {}
	for s in EditorInterface.get_open_scenes():
		open_scenes[s] = true
	var reload_scene := false
	for path in restored:
		if open_scenes.has(path):
			reload_scene = true
	if reload_scene:
		var current := EditorInterface.get_edited_scene_root()
		var current_path := current.scene_file_path if current != null else ""
		for path in restored:
			if open_scenes.has(path):
				EditorInterface.reload_scene_from_path(path)
				EditorInterface.open_scene_from_path(path)
		if current_path != "" and open_scenes.has(current_path):
			EditorInterface.open_scene_from_path(current_path)
	# Script caches: the reload storm guard in the loader uses
	# CACHE_MODE_REPLACE on the next extension pass, which flushes them.


# ---- listing / persistence ------------------------------------------------

func list_steps() -> Array:
	var out := []
	for i in _entries.size():
		var e: Dictionary = _entries[i]
		out.append({
			"index": i,
			"id": e["id"],
			"ts": e.get("ts", ""),
			"method": e.get("method", ""),
			"desc": e.get("desc", ""),
			"files": (e.get("files", []) as Array).map(func(f): return f["path"]),
			"undone": i > _index,
			"redoable": i == _index + 1,
		})
	return out


func clear() -> void:
	for e in _entries:
		_drop_entry_files(e)
	_entries.clear()
	_index = -1
	_save()


func _drop_entry_files(entry: Dictionary) -> void:
	var dir := "%s/%s" % [SNAPSHOT_DIR, String(entry.get("id", ""))]
	if DirAccess.dir_exists_absolute(dir):
		OS.move_to_trash(ProjectSettings.globalize_path(dir))


func _trim() -> void:
	while _entries.size() > MAX_ENTRIES:
		_drop_entry_files(_entries[0])
		_entries.pop_front()
		_index = mini(_index, _entries.size() - 1)
	var total := 0
	for e in _entries:
		for f in e.get("files", []):
			for side in ["before_file", "after_file"]:
				var rel := String(f.get(side, ""))
				if rel != "" and FileAccess.file_exists(rel):
					total += _file_size(rel)
	while total > MAX_TOTAL_BYTES and _entries.size() > 1:
		var e: Dictionary = _entries[0]
		for f in e.get("files", []):
			for side in ["before_file", "after_file"]:
				var rel := String(f.get(side, ""))
				if rel != "" and FileAccess.file_exists(rel):
					total -= _file_size(rel)
		_drop_entry_files(e)
		_entries.pop_front()
		_index = mini(_index, _entries.size() - 1)


func _save() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)
	var payload := {"index": _index, "entries": _entries}
	var f := FileAccess.open(INDEX_FILE, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(payload))
		f.close()


func _load() -> void:
	if not FileAccess.file_exists(INDEX_FILE):
		return
	var text := FileAccess.get_file_as_string(INDEX_FILE)
	var parsed = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		return
	_entries = parsed.get("entries", [])
	_index = int(parsed.get("index", -1))
	# Entries whose snapshot blobs vanished (project moved) are unusable.
	var kept := []
	for e in _entries:
		var usable := false
		for f in e.get("files", []):
			if FileAccess.file_exists(String(f.get("before_file", ""))) or FileAccess.file_exists(String(f.get("after_file", ""))):
				usable = true
				break
		if usable:
			kept.append(e)
	_entries = kept
	_index = mini(_index, _entries.size() - 1)
