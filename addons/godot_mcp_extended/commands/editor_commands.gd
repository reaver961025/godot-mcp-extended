@tool
extends RefCounted
## Editor commands: project settings, autoloads, filesystem refresh,
## screenshots, plugin management, class introspection.


func register(registry: MCPToolRegistry, _server: Node) -> void:
	registry.add("editor.get_info", _get_info,
		MCPToolOptions.new() \
			.with_description("Godot version, project path, playing state, open scene.") \
			.mark_read_only())
	registry.add("editor.refresh_filesystem", _refresh_fs,
		MCPToolOptions.new() \
			.with_description("Trigger a filesystem rescan (after adding files externally).") \
			.mark_idempotent())
	# Project settings and autoloads are project configuration, not editor
	# state: they live under project.* since 1.5.0. The editor.* names keep
	# answering (hidden from the catalog) so old prompts do not break.
	registry.add("project.get_setting", _get_setting,
		MCPToolOptions.new() \
			.with_description("Read a project setting (ProjectSettings).") \
			.mark_read_only() \
			.with_schema({
				"type": "object",
				"properties": {"key": {"type": "string"}},
				"required": ["key"],
			}))
	registry.add("project.set_setting", _set_setting,
		MCPToolOptions.new() \
			.with_description("Write a project setting and save project.godot. String values are parsed with str_to_var, so pass e.g. `Vector2(10, 5)` or `\"hello\"` for typed values.") \
			.with_schema({
				"type": "object",
				"properties": {"key": {"type": "string"}, "value": {}},
				"required": ["key", "value"],
			}))
	registry.add("project.list_autoloads", _list_autoloads,
		MCPToolOptions.new() \
			.with_description("List autoload singletons.") \
			.mark_read_only())
	registry.add("project.add_autoload", _add_autoload,
		MCPToolOptions.new() \
			.with_description("Register an autoload singleton.") \
			.with_schema({
				"type": "object",
				"properties": {"name": {"type": "string"}, "path": {"type": "string"}},
				"required": ["name", "path"],
			}))
	registry.add("project.remove_autoload", _remove_autoload,
		MCPToolOptions.new() \
			.with_description("Remove an autoload singleton.") \
			.mark_destructive() \
			.with_schema({
				"type": "object",
				"properties": {"name": {"type": "string"}},
				"required": ["name"],
			}))
	registry.add("editor.screenshot", _screenshot,
		MCPToolOptions.new() \
			.with_description("Capture the editor viewport as PNG (base64). view: \"2d\" or \"3d\" (default: \"2d\") — picks the main screen before capturing.") \
			.mark_read_only() \
			.with_schema({
				"type": "object",
				"properties": {
					"view": {"type": "string", "enum": ["2d", "3d"], "default": "2d", "description": "Main screen to capture"},
					"output_path": {"type": "string", "description": "Optional res:// path to also save the PNG"},
				},
			}))
	registry.add("editor.get_class_info", _class_info,
		MCPToolOptions.new() \
			.with_description("ClassDB introspection: methods, properties, signals of a class.") \
			.mark_read_only() \
			.with_schema({
				"type": "object",
				"properties": {"class_name": {"type": "string"}},
				"required": ["class_name"],
			}))
	registry.add("editor.undo", _undo,
		MCPToolOptions.new() \
			.with_description("Undo the last action tracked by the editor undo history (editor UI actions; direct MCP scene edits bypass it)."))
	registry.add("editor.redo", _redo,
		MCPToolOptions.new() \
			.with_description("Redo the last undone editor action."))
	registry.add("editor.save_all", _save_all,
		MCPToolOptions.new() \
			.with_description("Save all currently open scenes.") \
			.mark_idempotent())
	registry.add("editor.get_selection", _get_selection,
		MCPToolOptions.new() \
			.with_description("Get the currently selected nodes in the editor.") \
			.mark_read_only())
	registry.add("editor.set_selection", _set_selection,
		MCPToolOptions.new() \
			.with_description("Select nodes in the editor (replaces the current selection).") \
			.with_schema({
				"type": "object",
				"properties": {
					"nodes": {
						"type": "array",
						"items": {"type": "string"},
						"description": "NodePaths from the scene root of the nodes to select",
					},
				},
				"required": ["nodes"],
			}))
	registry.add("editor.reload_scene", _reload_scene,
		MCPToolOptions.new() \
			.with_description("Reload the currently open scene from disk, discarding unsaved changes.") \
			.mark_destructive())

	# Pre-1.5.0 names for the tools moved to project.*; hidden from the
	# catalog but still dispatched, so existing prompts keep working.
	registry.add_alias("editor.get_setting", "project.get_setting")
	registry.add_alias("editor.set_setting", "project.set_setting")
	registry.add_alias("editor.list_autoloads", "project.list_autoloads")
	registry.add_alias("editor.add_autoload", "project.add_autoload")
	registry.add_alias("editor.remove_autoload", "project.remove_autoload")


func _undo(_params: Dictionary) -> Dictionary:
	var manager := EditorInterface.get_editor_undo_redo()
	var root := EditorInterface.get_edited_scene_root()
	var history_id := manager.get_object_history_id(root) if root != null else 0
	var ur := manager.get_history_undo_redo(history_id)
	if not ur.has_undo():
		return {"success": false, "error": "nothing to undo", "code": "NOTHING_TO_UNDO"}
	ur.undo()
	return {"success": true, "can_undo": ur.has_undo(), "can_redo": ur.has_redo()}


func _redo(_params: Dictionary) -> Dictionary:
	var manager := EditorInterface.get_editor_undo_redo()
	var root := EditorInterface.get_edited_scene_root()
	var history_id := manager.get_object_history_id(root) if root != null else 0
	var ur := manager.get_history_undo_redo(history_id)
	if not ur.has_redo():
		return {"success": false, "error": "nothing to redo", "code": "NOTHING_TO_REDO"}
	ur.redo()
	return {"success": true, "can_undo": ur.has_undo(), "can_redo": ur.has_redo()}


func _save_all(_params: Dictionary) -> Dictionary:
	var open := EditorInterface.get_open_scenes()
	EditorInterface.save_all_scenes()
	return {"success": true, "saved": open}


func _get_selection(_params: Dictionary) -> Dictionary:
	var root := EditorInterface.get_edited_scene_root()
	if root == null:
		return {"success": false, "error": "no open scene", "code": "NO_SCENE"}
	var paths := []
	for node in EditorInterface.get_selection().get_selected_nodes():
		paths.append(String(node.get_path()))
	return {"success": true, "selected": paths}


func _set_selection(params: Dictionary) -> Dictionary:
	var root := EditorInterface.get_edited_scene_root()
	if root == null:
		return {"success": false, "error": "no open scene", "code": "NO_SCENE"}
	var wanted := params.get("nodes", [])
	if wanted is String:
		wanted = [wanted]
	if wanted is not Array:
		return {"success": false, "error": "nodes must be an array of NodePaths", "code": "INVALID_PARAMS"}
	var selection := EditorInterface.get_selection()
	selection.clear()
	var selected := []
	for path in wanted:
		var node := root.get_node_or_null(NodePath(String(path)))
		if node == null:
			return {"success": false, "error": "node not found: %s" % path, "code": "NODE_NOT_FOUND"}
		selection.add_node(node)
		selected.append(String(node.get_path()))
	return {"success": true, "selected": selected}


func _reload_scene(_params: Dictionary) -> Dictionary:
	var root := EditorInterface.get_edited_scene_root()
	if root == null or root.scene_file_path.is_empty():
		return {"success": false, "error": "no open scene", "code": "NO_SCENE"}
	var path := root.scene_file_path  # the root is freed by the reload
	EditorInterface.reload_scene_from_path(path)
	return {"success": true, "reloaded": path}


func _get_info(_params: Dictionary) -> Dictionary:
	var root := EditorInterface.get_edited_scene_root()
	return {
		"success": true,
		"godot_version": Engine.get_version_info().get("string", ""),
		"project_path": ProjectSettings.globalize_path("res://"),
		"playing": EditorInterface.is_playing_scene(),
		"open_scene": root.scene_file_path if root != null else "",
	}


func _refresh_fs(_params: Dictionary) -> Dictionary:
	EditorInterface.get_resource_filesystem().scan()
	return {"success": true}


func _get_setting(params: Dictionary) -> Dictionary:
	var key := String(params.get("key", ""))
	if not ProjectSettings.has_setting(key):
		return {"success": false, "error": "setting not found: %s" % key, "code": "NOT_FOUND"}
	return {"success": true, "value": var_to_str(ProjectSettings.get_setting(key))}


func _set_setting(params: Dictionary) -> Dictionary:
	var key := String(params.get("key", ""))
	if key.is_empty():
		return {"success": false, "error": "empty key", "code": "INVALID_PARAMS"}
	var value = params.get("value")
	if typeof(value) == TYPE_STRING:
		value = str_to_var(value)
	ProjectSettings.set_setting(key, value)
	var err := ProjectSettings.save_custom(ProjectSettings.globalize_path("res://project.godot"))
	return {"success": err == OK, "key": key}


func _list_autoloads(_params: Dictionary) -> Dictionary:
	var autoloads := []
	for key in ProjectSettings.get_property_list():
		var name := String(key.get("name", ""))
		if name.begins_with("autoload/"):
			autoloads.append({
				"name": name.trim_prefix("autoload/"),
				"path": String(ProjectSettings.get_setting(name)),
			})
	return {"success": true, "autoloads": autoloads}


func _add_autoload(params: Dictionary) -> Dictionary:
	var name := String(params.get("name", ""))
	var path := String(params.get("path", ""))
	if name.is_empty() or path.is_empty():
		return {"success": false, "error": "name and path required", "code": "INVALID_PARAMS"}
	ProjectSettings.set_setting("autoload/" + name, path)
	ProjectSettings.save_custom(ProjectSettings.globalize_path("res://project.godot"))
	return {"success": true, "note": "restart the editor for the autoload to become active"}


func _remove_autoload(params: Dictionary) -> Dictionary:
	var name := String(params.get("name", ""))
	if not ProjectSettings.has_setting("autoload/" + name):
		return {"success": false, "error": "autoload not found", "code": "NOT_FOUND"}
	ProjectSettings.set_setting("autoload/" + name, null)
	ProjectSettings.save_custom(ProjectSettings.globalize_path("res://project.godot"))
	return {"success": true}


func _screenshot(params: Dictionary) -> Dictionary:
	# The 2D and 3D screens have separate viewports; capture the one asked
	# for. The editor only renders the active main screen, so switch to it
	# first (this is what the tilemap screenshot workflow always needed).
	var view := String(params.get("view", "2d")).to_lower()
	if view != "2d" and view != "3d":
		return {"success": false, "error": "view must be \"2d\" or \"3d\"", "code": "INVALID_PARAMS"}
	EditorInterface.set_main_screen_editor(view)
	var vp := EditorInterface.get_editor_main_screen().get_viewport()
	if vp == null:
		return {"success": false, "error": "viewport unavailable", "code": "EDITOR_VIEWPORT_UNAVAILABLE"}
	var img := vp.get_texture().get_image()
	if img == null:
		return {"success": false, "error": "no image", "code": "FAILED"}
	var b64 := Marshalls.raw_to_base64(img.save_png_to_buffer())
	var out := {"success": true, "image_base64": b64, "mime_type": "image/png", "view": view}
	if params.has("output_path"):
		var path := String(params["output_path"])
		img.save_png(path)
		out["saved_to"] = path
	return out


func _class_info(params: Dictionary) -> Dictionary:
	var cls := String(params.get("class_name", ""))
	if not ClassDB.class_exists(cls):
		return {"success": false, "error": "unknown class %s" % cls, "code": "UNKNOWN_CLASS"}
	var methods := []
	for m in ClassDB.class_get_method_list(cls, true):
		methods.append(String(m.get("name", "")))
	var props := []
	for p in ClassDB.class_get_property_list(cls, true):
		var n := String(p.get("name", ""))
		if not n.begins_with("_"):
			props.append(n)
	var signals := []
	for s in ClassDB.class_get_signal_list(cls, true):
		signals.append(String(s.get("name", "")))
	return {
		"success": true,
		"class": cls,
		"inherits": ClassDB.get_parent_class(cls),
		"methods": methods,
		"properties": props,
		"signals": signals,
	}
