@tool
extends RefCounted
## Node commands: create/remove nodes, get/set properties, call methods on
## nodes of the open scene.


func register(registry: MCPToolRegistry, _server: Node) -> void:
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


func _scene_root() -> Node:
	return EditorInterface.get_edited_scene_root()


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
	parent.add_child(node)
	node.owner = root
	if typeof(params.get("properties")) == TYPE_DICTIONARY:
		for prop in params["properties"]:
			node.set(prop, _decode_value(params["properties"][prop]))
	EditorInterface.mark_scene_as_unsaved()
	return {"success": true, "path": String(node.get_path())}


func _delete(params: Dictionary) -> Dictionary:
	var node := _find(String(params.get("path", "")))
	if node == null or node == _scene_root():
		return {"success": false, "error": "node not found (or is root)", "code": "NODE_NOT_FOUND"}
	node.get_parent().remove_child(node)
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
	node.set(String(params.get("property", "")), _decode_value(params.get("value")))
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
	node.set_script(load(script_path))
	EditorInterface.mark_scene_as_unsaved()
	return {"success": true}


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
