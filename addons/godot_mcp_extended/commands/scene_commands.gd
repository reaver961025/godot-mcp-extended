@tool
extends RefCounted
## Scene commands: open/save/create scenes and dump the scene tree.


var server: Node = null


func register(registry: MCPToolRegistry, server_ref: Node) -> void:
	server = server_ref
	registry.add("scene.get_tree", _get_tree,
		MCPToolOptions.new() \
			.with_description("Return the node tree of the currently open scene (name, class, children).") \
			.mark_read_only())
	registry.add("scene.open", _open_scene,
		MCPToolOptions.new() \
			.with_description("Open a scene in the editor as the active tab.") \
			.with_schema({
				"type": "object",
				"properties": {"path": {"type": "string", "description": "Scene path, res://..."}},
				"required": ["path"],
			}))
	registry.add("scene.close", _close_scene,
		MCPToolOptions.new() \
			.with_description("Close the current scene tab (or the given open scene). Unsaved changes are saved first when save=true (default); save=false discards them.") \
			.with_schema({
				"type": "object",
				"properties": {
					"path": {"type": "string", "description": "Open scene to close (default: the active one)"},
					"save": {"type": "boolean", "default": true},
				},
			}))
	registry.add("scene.save", _save_scene,
		MCPToolOptions.new() \
			.with_description("Save the currently open scene.") \
			.mark_idempotent())
	registry.add("scene.create", _create_scene,
		MCPToolOptions.new() \
			.with_description("Create a new scene with a root node of the given type.") \
			.with_schema({
				"type": "object",
				"properties": {
					"path": {"type": "string"},
					"root_type": {"type": "string", "default": "Node2D"},
					"root_name": {"type": "string", "default": "Root"},
				},
				"required": ["path"],
			}))
	registry.add("scene.run", _run_scene,
		MCPToolOptions.new() \
			.with_description("Play the current scene (or the given scene) in the editor.") \
			.with_schema({
				"type": "object",
				"properties": {"path": {"type": "string", "description": "Optional scene to play"}},
			}))
	registry.add("scene.stop", _stop_scene,
		MCPToolOptions.new() \
			.with_description("Stop the running game.") \
			.mark_idempotent())
	registry.add("scene.list", _list_scenes,
		MCPToolOptions.new() \
			.with_description("List all scenes (.tscn) in the project, which is the main scene and which are open.") \
			.mark_read_only() \
			.with_schema({
				"type": "object",
				"properties": {"dir": {"type": "string", "default": "res://"}},
			}))
	registry.add("scene.instantiate", _instantiate_scene,
		MCPToolOptions.new() \
			.with_description("Instantiate a PackedScene into the currently open scene.") \
			.with_schema({
				"type": "object",
				"properties": {
					"scene_path": {"type": "string"},
					"parent": {"type": "string", "default": "."},
					"name": {"type": "string", "description": "Node name (default: scene file stem)"},
				},
				"required": ["scene_path"],
			}))
	registry.add("scene.set_main_scene", _set_main_scene,
		MCPToolOptions.new() \
			.with_description("Set the project main scene (application/run/main_scene).") \
			.with_schema({
				"type": "object",
				"properties": {"path": {"type": "string"}},
				"required": ["path"],
			}))
	registry.add("scene.get_changes", _get_changes,
		MCPToolOptions.new() \
			.with_description("Report open scenes, unsaved changes and the playing state.") \
			.mark_read_only())


func _get_tree(_params: Dictionary) -> Dictionary:
	var scene := EditorInterface.get_edited_scene_root()
	if scene == null:
		return {"success": false, "error": "no open scene", "code": "NO_SCENE"}
	return {"success": true, "tree": _node_summary(scene)}


func _node_summary(node: Node) -> Dictionary:
	var d := {"name": node.name, "class": node.get_class(), "path": String(node.get_path())}
	var children := []
	for child in node.get_children():
		children.append(_node_summary(child))
	if not children.is_empty():
		d["children"] = children
	return d


func _open_scene(params: Dictionary) -> Dictionary:
	var path := String(params.get("path", ""))
	if not ResourceLoader.exists(path):
		return {"success": false, "error": "scene not found: %s" % path, "code": "NOT_FOUND"}
	EditorInterface.open_scene_from_path(path)
	return {"success": true, "path": path}


func _close_scene(params: Dictionary) -> Dictionary:
	var path := String(params.get("path", ""))
	var current_root := EditorInterface.get_edited_scene_root()
	var current := current_root.scene_file_path if current_root != null else ""
	if path == "":
		path = current
	if path == "":
		return {"success": false, "error": "no scene is open", "code": "NO_SCENE"}
	if not EditorInterface.get_open_scenes().has(path):
		return {"success": false, "error": "scene is not open: %s (scene.get_changes lists the open ones)" % path, "code": "NOT_FOUND"}
	var saved := false
	# close_scene() discards pending changes, so save them first when asked.
	if bool(params.get("save", true)) and EditorInterface.get_unsaved_scenes().has(path):
		if path != current:
			EditorInterface.open_scene_from_path(path)  # focus the tab before saving
		EditorInterface.save_scene()
		saved = true
	if path != current:
		EditorInterface.open_scene_from_path(path)  # close_scene() works on the active tab only
	EditorInterface.close_scene()
	return {"success": true, "closed": path, "saved": saved}


func _save_scene(_params: Dictionary) -> Dictionary:
	var scene := EditorInterface.get_edited_scene_root()
	if scene == null:
		return {"success": false, "error": "no open scene", "code": "NO_SCENE"}
	EditorInterface.save_scene()
	return {"success": true, "path": scene.scene_file_path}


func _create_scene(params: Dictionary) -> Dictionary:
	var path := String(params.get("path", ""))
	if path.is_empty() or not path.begins_with("res://"):
		return {"success": false, "error": "invalid path", "code": "INVALID_PATH"}
	var root_type := String(params.get("root_type", "Node2D"))
	var root_name := String(params.get("root_name", "Root"))
	var root := ClassDB.instantiate(root_type)
	if root == null:
		return {"success": false, "error": "unknown node type %s" % root_type, "code": "UNKNOWN_CLASS"}
	root.name = root_name
	var scene := PackedScene.new()
	var err := scene.pack(root)
	if err != OK:
		return {"success": false, "error": "pack failed: %s" % err, "code": "PACK_FAILED"}
	err = ResourceSaver.save(scene, path)
	if err != OK:
		return {"success": false, "error": "save failed (code %d)" % err, "code": "SAVE_FAILED"}
	return {"success": true, "path": path}


func _run_scene(params: Dictionary) -> Dictionary:
	if params.has("path") and String(params["path"]) != "":
		EditorInterface.play_custom_scene(String(params["path"]))
	else:
		EditorInterface.play_main_scene()
	return {"success": true, "playing": true}


func _stop_scene(_params: Dictionary) -> Dictionary:
	EditorInterface.stop_playing_scene()
	return {"success": true, "playing": false}


func _list_scenes(params: Dictionary) -> Dictionary:
	var dir := String(params.get("dir", "res://"))
	var main := String(ProjectSettings.get_setting("application/run/main_scene", ""))
	var open := {}
	for p in EditorInterface.get_open_scenes():
		open[p] = true
	var scenes := []
	_walk_scenes(dir, open, main, scenes, 500)
	return {"success": true, "main_scene": main, "scenes": scenes}


func _walk_scenes(dir: String, open: Dictionary, main: String, out: Array, limit: int) -> void:
	if out.size() >= limit:
		return
	var d := DirAccess.open(dir)
	if d == null:
		return
	d.list_dir_begin()
	var entry := d.get_next()
	while entry != "":
		if entry.begins_with("."):
			entry = d.get_next()
			continue
		var full := dir.path_join(entry)
		if d.current_is_dir():
			_walk_scenes(full, open, main, out, limit)
		elif entry.ends_with(".tscn"):
			out.append({
				"path": full,
				"main": full == main or "res://" + entry == main,
				"open": open.has(full),
			})
			if out.size() >= limit:
				return
		entry = d.get_next()


func _instantiate_scene(params: Dictionary) -> Dictionary:
	var root := EditorInterface.get_edited_scene_root()
	if root == null:
		return {"success": false, "error": "no open scene", "code": "NO_SCENE"}
	var scene_path := String(params.get("scene_path", ""))
	if not ResourceLoader.exists(scene_path):
		return {"success": false, "error": "scene not found: %s" % scene_path, "code": "NOT_FOUND"}
	var packed := load(scene_path) as PackedScene
	if packed == null or not packed.can_instantiate():
		return {"success": false, "error": "not an instantiable scene: %s" % scene_path, "code": "INVALID_SCENE"}
	var parent := root
	if params.has("parent") and String(params["parent"]) != ".":
		parent = root.get_node_or_null(NodePath(String(params["parent"])))
		if parent == null:
			return {"success": false, "error": "parent not found", "code": "PARENT_NOT_FOUND"}
	var node := packed.instantiate()
	var base := String(params.get("name", (scene_path.get_file().get_basename())))
	node.name = base
	var i := 2
	while parent.has_node(NodePath(String(node.name))):
		node.name = "%s%d" % [base, i]
		i += 1
	var do_cb := func() -> void:
		parent.add_child(node)
		_set_owner(node, root)
	var undo_cb := func() -> void:
		if is_instance_valid(node) and node.get_parent() == parent:
			parent.remove_child(node)
	MCPSceneUtil.undoable(server, "MCP scene.instantiate %s" % node.name, root, do_cb, undo_cb)
	EditorInterface.mark_scene_as_unsaved()
	return {"success": true, "path": String(root.get_path_to(node))}


func _set_owner(node: Node, owner: Node) -> void:
	node.owner = owner
	for child in node.get_children():
		_set_owner(child, owner)


func _set_main_scene(params: Dictionary) -> Dictionary:
	var path := String(params.get("path", ""))
	if not FileAccess.file_exists(path):
		return {"success": false, "error": "scene not found: %s" % path, "code": "NOT_FOUND"}
	ProjectSettings.set_setting("application/run/main_scene", path)
	ProjectSettings.save_custom(ProjectSettings.globalize_path("res://project.godot"))
	return {"success": true, "main_scene": path}


func _get_changes(_params: Dictionary) -> Dictionary:
	return {
		"success": true,
		"open_scenes": EditorInterface.get_open_scenes(),
		"unsaved_scenes": EditorInterface.get_unsaved_scenes(),
		"playing": EditorInterface.is_playing_scene(),
		"playing_scene": EditorInterface.get_playing_scene(),
	}
