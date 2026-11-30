@tool
extends RefCounted
## Scene commands: open/save/create scenes and dump the scene tree.


func register(registry: MCPToolRegistry, _server: Node) -> void:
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
	return {"success": err == OK, "path": path}


func _run_scene(params: Dictionary) -> Dictionary:
	if params.has("path") and String(params["path"]) != "":
		EditorInterface.play_custom_scene(String(params["path"]))
	else:
		EditorInterface.play_main_scene()
	return {"success": true, "playing": true}


func _stop_scene(_params: Dictionary) -> Dictionary:
	EditorInterface.stop_playing_scene()
	return {"success": true, "playing": false}
