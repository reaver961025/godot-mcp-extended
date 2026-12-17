@tool
extends RefCounted
## Node commands: create/remove nodes, get/set properties, call methods on
## nodes of the open scene.


var server: Node = null


func register(registry: MCPToolRegistry, server_ref: Node) -> void:
	server = server_ref
	registry.add("node.create", _create,
		MCPToolOptions.new() \
			.with_description("Add a node to the open scene under a parent (default root).") \
			.with_schema({
				"type": "object",
				"properties": {
					"name": {"type": "string"},
					"type": {"type": "string", "description": "Godot class, e.g. Sprite2D"},
					"parent": {"type": "string", "default": "."},
					"properties": {"type": "object", "description": "Property values set after creation"},
				},
				"required": ["name", "type"],
			}))
	registry.add("node.delete", _delete,
		MCPToolOptions.new() \
			.with_description("Remove a node from the open scene by path.") \
			.mark_destructive() \
			.with_schema({
				"type": "object",
				"properties": {"path": {"type": "string", "description": "NodePath from scene root"}},
				"required": ["path"],
			}))
	registry.add("node.get_property", _get_property,
		MCPToolOptions.new() \
			.with_description("Read a property of a node in the open scene.") \
			.mark_read_only() \
			.with_schema({
				"type": "object",
				"properties": {"path": {"type": "string"}, "property": {"type": "string"}},
				"required": ["path", "property"],
			}))
	registry.add("node.set_property", _set_property,
		MCPToolOptions.new() \
			.with_description("Write a property of a node in the open scene.") \
			.with_schema({
				"type": "object",
				"properties": {"path": {"type": "string"}, "property": {"type": "string"}, "value": {}},
				"required": ["path", "property", "value"],
			}))
	registry.add("node.list_properties", _list_properties,
		MCPToolOptions.new() \
			.with_description("List property names (and current values where serializable) of a node.") \
			.mark_read_only() \
			.with_schema({
				"type": "object",
				"properties": {"path": {"type": "string"}},
				"required": ["path"],
			}))
	registry.add("node.call_method", _call_method,
		MCPToolOptions.new() \
			.with_description("Call a method on a node with JSON arguments.") \
			.with_schema({
				"type": "object",
				"properties": {
					"path": {"type": "string"},
					"method": {"type": "string"},
					"args": {"type": "array", "default": []},
				},
				"required": ["path", "method"],
			}))
	registry.add("node.set_script", _set_script,
		MCPToolOptions.new() \
			.with_description("Attach a script to a node.") \
			.with_schema({
				"type": "object",
				"properties": {"path": {"type": "string"}, "script_path": {"type": "string"}},
				"required": ["path", "script_path"],
			}))
	registry.add("node.duplicate", _duplicate,
		MCPToolOptions.new() \
			.with_description("Duplicate a node (with children, scripts and signals) under the same or another parent.") \
			.with_schema({
				"type": "object",
				"properties": {
					"path": {"type": "string"},
					"new_name": {"type": "string", "description": "Name for the copy (default: original + suffix)"},
					"parent": {"type": "string", "description": "New parent NodePath (default: same parent)"},
				},
				"required": ["path"],
			}))
	registry.add("node.rename", _rename,
		MCPToolOptions.new() \
			.with_description("Rename a node (invalid characters are sanitized, sibling collisions get a numeric suffix).") \
			.with_schema({
				"type": "object",
				"properties": {"path": {"type": "string"}, "new_name": {"type": "string"}},
				"required": ["path", "new_name"],
			}))
	registry.add("node.reparent", _reparent,
		MCPToolOptions.new() \
			.with_description("Move a node to a new parent, optionally keeping its global transform.") \
			.with_schema({
				"type": "object",
				"properties": {
					"path": {"type": "string"},
					"new_parent": {"type": "string"},
					"keep_global_transform": {"type": "boolean", "default": true},
				},
				"required": ["path", "new_parent"],
			}))
	registry.add("node.move_child", _move_child,
		MCPToolOptions.new() \
			.with_description("Reorder a node among its siblings (sibling index).") \
			.with_schema({
				"type": "object",
				"properties": {"path": {"type": "string"}, "index": {"type": "integer"}},
				"required": ["path", "index"],
			}))
	registry.add("node.list_signals", _list_signals,
		MCPToolOptions.new() \
			.with_description("List the signals of a node and their current connections.") \
			.mark_read_only() \
			.with_schema({
				"type": "object",
				"properties": {"path": {"type": "string"}},
				"required": ["path"],
			}))
	registry.add("node.connect_signal", _connect_signal,
		MCPToolOptions.new() \
			.with_description("Connect a node's signal to a method of another node (saved with the scene).") \
			.with_schema({
				"type": "object",
				"properties": {
					"path": {"type": "string"},
					"signal": {"type": "string"},
					"target": {"type": "string", "description": "NodePath of the target node"},
					"method": {"type": "string"},
					"deferred": {"type": "boolean", "default": false},
				},
				"required": ["path", "signal", "target", "method"],
			}))
	registry.add("node.disconnect_signal", _disconnect_signal,
		MCPToolOptions.new() \
			.with_description("Disconnect a signal connection between two nodes.") \
			.with_schema({
				"type": "object",
				"properties": {
					"path": {"type": "string"},
					"signal": {"type": "string"},
					"target": {"type": "string"},
					"method": {"type": "string"},
				},
				"required": ["path", "signal", "target", "method"],
			}))


func _scene_root() -> Node:
	return EditorInterface.get_edited_scene_root()


func _rel(node: Node) -> String:
	## NodePath relativo a la raíz de la escena abierta (formato de los params).
	var root := _scene_root()
	return String(root.get_path_to(node)) if root != null else String(node.get_path())


func _find(path: String) -> Node:
	var root := _scene_root()
	if root == null:
		return null
	if path == "." or path == "" or path == root.name:
		return root
	return root.get_node_or_null(NodePath(path))


func _create(params: Dictionary) -> Dictionary:
	var root := _scene_root()
	if root == null:
		return {"success": false, "error": "no open scene", "code": "NO_SCENE"}
	var parent := _find(String(params.get("parent", ".")))
	if parent == null:
		return {"success": false, "error": "parent not found", "code": "PARENT_NOT_FOUND"}
	var node_type := String(params.get("type", ""))
	if not ClassDB.class_exists(node_type):
		return {"success": false, "error": "unknown class %s" % node_type, "code": "UNKNOWN_CLASS"}
	var node: Node = ClassDB.instantiate(node_type)
	node.name = String(params.get("name", node_type))
	var do_cb := func() -> void:
		parent.add_child(node)
		node.owner = root
		if typeof(params.get("properties")) == TYPE_DICTIONARY:
			for prop in params["properties"]:
				node.set(prop, _decode_value(params["properties"][prop]))
	var undo_cb := func() -> void:
		if is_instance_valid(node) and node.get_parent() == parent:
			parent.remove_child(node)
	MCPSceneUtil.undoable(server, "MCP node.create %s" % node.name, root, do_cb, undo_cb)
	EditorInterface.mark_scene_as_unsaved()
	return {"success": true, "path": _rel(node)}


func _delete(params: Dictionary) -> Dictionary:
	var node := _find(String(params.get("path", "")))
	if node == null or node == _scene_root():
		return {"success": false, "error": "node not found (or is root)", "code": "NODE_NOT_FOUND"}
	var parent := node.get_parent()
	var old_index := node.get_index()
	var do_cb := func() -> void:
		if is_instance_valid(node) and node.get_parent() == parent:
			parent.remove_child(node)
			node.process_mode = Node.PROCESS_MODE_DISABLED
	var undo_cb := func() -> void:
		if is_instance_valid(node):
			parent.add_child(node)
			parent.move_child(node, old_index)
			node.process_mode = Node.PROCESS_MODE_INHERIT
	MCPSceneUtil.undoable(server, "MCP node.delete %s" % node.name, _scene_root(), do_cb, undo_cb)
	if server == null:
		# No undo manager (headless/test): free like before.
		node.queue_free()
	EditorInterface.mark_scene_as_unsaved()
	return {"success": true}


func _get_property(params: Dictionary) -> Dictionary:
	var node := _find(String(params.get("path", "")))
	if node == null:
		return {"success": false, "error": "node not found", "code": "NODE_NOT_FOUND"}
	return {"success": true, "value": _encode_value(node.get(String(params.get("property", ""))))}


func _set_property(params: Dictionary) -> Dictionary:
	var node := _find(String(params.get("path", "")))
	if node == null:
		return {"success": false, "error": "node not found", "code": "NODE_NOT_FOUND"}
	var prop := String(params.get("property", ""))
	var old_value = node.get(prop)
	var new_value = _decode_value(params.get("value"))
	var do_cb := func() -> void:
		if is_instance_valid(node):
			node.set(prop, new_value)
	var undo_cb := func() -> void:
		if is_instance_valid(node):
			node.set(prop, old_value)
	MCPSceneUtil.undoable(server, "MCP node.set_property %s.%s" % [node.name, prop], _scene_root(), do_cb, undo_cb)
	EditorInterface.mark_scene_as_unsaved()
	return {"success": true}


func _list_properties(params: Dictionary) -> Dictionary:
	var node := _find(String(params.get("path", "")))
	if node == null:
		return {"success": false, "error": "node not found", "code": "NODE_NOT_FOUND"}
	var out := {}
	for p in node.get_property_list():
		var name := String(p.get("name", ""))
		if name.is_empty() or name.begins_with("_") or name.begins_with("metadata/"):
			continue
		var v = node.get(name)
		match typeof(v):
			TYPE_VECTOR2, TYPE_VECTOR2I, TYPE_VECTOR3, TYPE_VECTOR3I, TYPE_COLOR, TYPE_RECT2, TYPE_BOOL, TYPE_INT, TYPE_FLOAT, TYPE_STRING, TYPE_STRING_NAME, TYPE_NODE_PATH:
				out[name] = _encode_value(v)
	return {"success": true, "properties": out}


func _call_method(params: Dictionary) -> Dictionary:
	var node := _find(String(params.get("path", "")))
	if node == null:
		return {"success": false, "error": "node not found", "code": "NODE_NOT_FOUND"}
	var method := String(params.get("method", ""))
	if not node.has_method(method):
		return {"success": false, "error": "node has no method %s" % method, "code": "INVALID_METHOD"}
	var args: Array = []
	if typeof(params.get("args")) == TYPE_ARRAY:
		for a in params["args"]:
			args.append(_decode_value(a))
	var result = node.callv(method, args)
	return {"success": true, "value": _encode_value(result)}


func _set_script(params: Dictionary) -> Dictionary:
	var node := _find(String(params.get("path", "")))
	if node == null:
		return {"success": false, "error": "node not found", "code": "NODE_NOT_FOUND"}
	var script_path := String(params.get("script_path", ""))
	if not ResourceLoader.exists(script_path):
		return {"success": false, "error": "script not found", "code": "NOT_FOUND"}
	var old_script: Script = node.get_script()
	var new_script: Script = load(script_path)
	var do_cb := func() -> void:
		if is_instance_valid(node):
			node.set_script(new_script)
	var undo_cb := func() -> void:
		if is_instance_valid(node):
			node.set_script(old_script)
	MCPSceneUtil.undoable(server, "MCP node.set_script %s" % node.name, _scene_root(), do_cb, undo_cb)
	EditorInterface.mark_scene_as_unsaved()
	return {"success": true}


func _duplicate(params: Dictionary) -> Dictionary:
	var root := _scene_root()
	var node := _find(String(params.get("path", "")))
	if root == null:
		return {"success": false, "error": "no open scene", "code": "NO_SCENE"}
	if node == null:
		return {"success": false, "error": "node not found", "code": "NODE_NOT_FOUND"}
	if node == root:
		return {"success": false, "error": "cannot duplicate the scene root", "code": "INVALID_PARAMS"}
	var parent := node.get_parent()
	if params.has("parent"):
		parent = _find(String(params["parent"]))
		if parent == null:
			return {"success": false, "error": "parent not found", "code": "PARENT_NOT_FOUND"}
	var dup := node.duplicate()
	var base := String(params.get("new_name", "%s_copy" % node.name))
	dup.name = _unique_child_name(parent, base)
	var do_cb := func() -> void:
		parent.add_child(dup)
		_set_owner_recursive(dup, root)
	var undo_cb := func() -> void:
		if is_instance_valid(dup) and dup.get_parent() == parent:
			parent.remove_child(dup)
	MCPSceneUtil.undoable(server, "MCP node.duplicate %s" % dup.name, root, do_cb, undo_cb)
	EditorInterface.mark_scene_as_unsaved()
	return {"success": true, "path": _rel(dup)}


func _rename(params: Dictionary) -> Dictionary:
	var node := _find(String(params.get("path", "")))
	if node == null:
		return {"success": false, "error": "node not found", "code": "NODE_NOT_FOUND"}
	var parent := node.get_parent()
	var new_name := _unique_child_name(parent, String(params.get("new_name", "")))
	if new_name.is_empty():
		return {"success": false, "error": "empty new_name", "code": "INVALID_PARAMS"}
	var old_name := String(node.name)
	var do_cb := func() -> void:
		if is_instance_valid(node):
			node.name = new_name
	var undo_cb := func() -> void:
		if is_instance_valid(node):
			node.name = old_name
	MCPSceneUtil.undoable(server, "MCP node.rename %s" % old_name, _scene_root(), do_cb, undo_cb)
	EditorInterface.mark_scene_as_unsaved()
	return {"success": true, "path": _rel(node), "name": new_name}


func _reparent(params: Dictionary) -> Dictionary:
	var root := _scene_root()
	var node := _find(String(params.get("path", "")))
	if root == null:
		return {"success": false, "error": "no open scene", "code": "NO_SCENE"}
	if node == null or node == root:
		return {"success": false, "error": "node not found (or is root)", "code": "NODE_NOT_FOUND"}
	var new_parent := _find(String(params.get("new_parent", "")))
	if new_parent == null:
		return {"success": false, "error": "new parent not found", "code": "PARENT_NOT_FOUND"}
	if new_parent == node or new_parent.is_ancestor_of(node):
		return {"success": false, "error": "cannot re-parent a node under itself", "code": "INVALID_PARAMS"}
	var keep := bool(params.get("keep_global_transform", true))
	var t2: Transform2D
	var t3: Transform3D
	var n2 := node as Node2D
	var n3 := node as Node3D
	if keep and n2 != null:
		t2 = n2.global_transform
	elif keep and n3 != null:
		t3 = n3.global_transform
	var old_parent := node.get_parent()
	var old_index := node.get_index()
	var do_cb := func() -> void:
		if not is_instance_valid(node):
			return
		old_parent.remove_child(node)
		new_parent.add_child(node)
		if keep and n2 != null:
			n2.global_transform = t2
		elif keep and n3 != null:
			n3.global_transform = t3
		_set_owner_recursive(node, root)
	var undo_cb := func() -> void:
		if not is_instance_valid(node):
			return
		new_parent.remove_child(node)
		old_parent.add_child(node)
		old_parent.move_child(node, old_index)
		_set_owner_recursive(node, root)
	MCPSceneUtil.undoable(server, "MCP node.reparent %s" % node.name, root, do_cb, undo_cb)
	EditorInterface.mark_scene_as_unsaved()
	return {"success": true, "path": _rel(node)}


func _move_child(params: Dictionary) -> Dictionary:
	var node := _find(String(params.get("path", "")))
	if node == null:
		return {"success": false, "error": "node not found", "code": "NODE_NOT_FOUND"}
	var parent := node.get_parent()
	var index := int(params.get("index", 0))
	if index < 0 or index >= parent.get_child_count():
		return {"success": false, "error": "index out of range", "code": "INVALID_PARAMS"}
	var old_index := node.get_index()
	var do_cb := func() -> void:
		if is_instance_valid(node) and node.get_parent() == parent:
			parent.move_child(node, index)
	var undo_cb := func() -> void:
		if is_instance_valid(node) and node.get_parent() == parent:
			parent.move_child(node, old_index)
	MCPSceneUtil.undoable(server, "MCP node.move_child %s" % node.name, _scene_root(), do_cb, undo_cb)
	EditorInterface.mark_scene_as_unsaved()
	return {"success": true, "index": index}


func _list_signals(params: Dictionary) -> Dictionary:
	var node := _find(String(params.get("path", "")))
	if node == null:
		return {"success": false, "error": "node not found", "code": "NODE_NOT_FOUND"}
	var signals := []
	for s in node.get_signal_list():
		var sig := {"name": s.get("name", ""), "args": []}
		for a in s.get("args", []):
			sig["args"].append(a.get("name", ""))
		signals.append(sig)
	var connections := []
	var root := _scene_root()
	for s in node.get_signal_list():
		var sig_name := String(s.get("name", ""))
		for c in node.get_signal_connection_list(sig_name):
			var callable: Callable = c.get("callable")
			var target_obj := callable.get_object() as Node
			# Only connections inside the edited scene are meaningful here;
			# editor-internal wiring (docks, SceneTreeEditor) is noise.
			if target_obj == null or (root != null and not root.is_ancestor_of(target_obj)):
				continue
			connections.append({
				"signal": sig_name,
				"target": root.get_path_to(target_obj) if root != null else String(target_obj.get_path()),
				"method": callable.get_method(),
			})
	return {"success": true, "signals": signals, "connections": connections}


func _connect_signal(params: Dictionary) -> Dictionary:
	var node := _find(String(params.get("path", "")))
	var target := _find(String(params.get("target", "")))
	if node == null:
		return {"success": false, "error": "node not found", "code": "NODE_NOT_FOUND"}
	if target == null:
		return {"success": false, "error": "target node not found", "code": "NODE_NOT_FOUND"}
	var sig := String(params.get("signal", ""))
	var method := String(params.get("method", ""))
	if not node.has_signal(sig):
		return {"success": false, "error": "unknown signal %s" % sig, "code": "UNKNOWN_SIGNAL"}
	var callable := Callable(target, method)
	if node.is_connected(sig, callable):
		return {"success": false, "error": "already connected", "code": "CONNECT_EXISTS"}
	var flags := ConnectFlags.CONNECT_PERSIST
	if bool(params.get("deferred", false)):
		flags |= ConnectFlags.CONNECT_DEFERRED
	var err := node.connect(sig, callable, flags)
	if err != OK:
		return {"success": false, "error": "connect failed (code %d)" % err, "code": "CONNECT_FAILED"}
	var do_cb := func() -> void:
		if is_instance_valid(node) and is_instance_valid(target) and not node.is_connected(sig, callable):
			node.connect(sig, callable, flags)
	var undo_cb := func() -> void:
		if is_instance_valid(node) and node.is_connected(sig, callable):
			node.disconnect(sig, callable)
	MCPSceneUtil.undoable(server, "MCP node.connect_signal %s.%s" % [node.name, sig], _scene_root(), do_cb, undo_cb)
	EditorInterface.mark_scene_as_unsaved()
	return {"success": true, "signal": sig, "target": String(params.get("target", "")), "method": method}


func _disconnect_signal(params: Dictionary) -> Dictionary:
	var node := _find(String(params.get("path", "")))
	var target := _find(String(params.get("target", "")))
	if node == null or target == null:
		return {"success": false, "error": "node not found", "code": "NODE_NOT_FOUND"}
	var sig := String(params.get("signal", ""))
	var callable := Callable(target, String(params.get("method", "")))
	if not node.is_connected(sig, callable):
		return {"success": false, "error": "not connected", "code": "NOT_CONNECTED"}
	var do_cb := func() -> void:
		if is_instance_valid(node) and node.is_connected(sig, callable):
			node.disconnect(sig, callable)
	var undo_cb := func() -> void:
		if is_instance_valid(node) and is_instance_valid(target) and not node.is_connected(sig, callable):
			node.connect(sig, callable, ConnectFlags.CONNECT_PERSIST)
	MCPSceneUtil.undoable(server, "MCP node.disconnect_signal %s.%s" % [node.name, sig], _scene_root(), do_cb, undo_cb)
	EditorInterface.mark_scene_as_unsaved()
	return {"success": true}


func _unique_child_name(parent: Node, base: String) -> String:
	var name := base.strip_edges()
	for c in [".", "/", ":", "@", "%"]:
		name = name.replace(c, "_")
	if name.is_empty():
		name = "Node"
	if not parent.has_node(name):
		return name
	var i := 2
	while parent.has_node("%s%d" % [name, i]):
		i += 1
	return "%s%d" % [name, i]


func _set_owner_recursive(node: Node, owner: Node) -> void:
	node.owner = owner
	for child in node.get_children():
		_set_owner_recursive(child, owner)


# ---- value codec: JSON <-> Godot variants -------------------------------

func _decode_value(v):
	match typeof(v):
		TYPE_DICTIONARY:
			var d: Dictionary = v
			if d.has("x") and d.has("y"):
				if d.has("z"):
					if d.has("w"):
						return Vector4(d["x"], d["y"], d["z"], d["w"])
					return Vector3(d["x"], d["y"], d["z"])
				return Vector2(d["x"], d["y"])
			if d.has("r") and d.has("g") and d.has("b"):
				return Color(d["r"], d["g"], d["b"], d.get("a", 1.0))
			var out := {}
			for k in d:
				out[k] = _decode_value(d[k])
			return out
		TYPE_ARRAY:
			var arr: Array = []
			for item in v:
				arr.append(_decode_value(item))
			return arr
		_:
			return v


func _encode_value(v):
	match typeof(v):
		TYPE_VECTOR2:
			return {"x": v.x, "y": v.y}
		TYPE_VECTOR2I:
			return {"x": v.x, "y": v.y}
		TYPE_VECTOR3:
			return {"x": v.x, "y": v.y, "z": v.z}
		TYPE_VECTOR3I:
			return {"x": v.x, "y": v.y, "z": v.z}
		TYPE_COLOR:
			return {"r": v.r, "g": v.g, "b": v.b, "a": v.a}
		TYPE_RECT2:
			return {"x": v.position.x, "y": v.position.y, "w": v.size.x, "h": v.size.y}
		TYPE_OBJECT:
			var res := v as Resource
			if res != null:
				return {"resource": res.resource_path, "class": res.get_class()}
			return null
		TYPE_ARRAY:
			var arr: Array = []
			for item in v:
				arr.append(_encode_value(item))
			return arr
		TYPE_DICTIONARY:
			var d := {}
			for k in v:
				d[k] = _encode_value(v[k])
			return d
		_:
			return v
