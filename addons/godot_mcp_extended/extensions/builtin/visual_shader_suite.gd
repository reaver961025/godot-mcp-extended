@tool
class_name MCPVisualShaderSuite
extends MCPExtension
## VisualShader graph tools: inspect and edit graph nodes and connections
## with the real VisualShader API. All tools live in the "shader_graph" group.


const GROUP := "shader_graph"
const GROUP_DESC := "VisualShader graph tools: nodes, connections and input defaults"
const GROUP_KW := ["visualshader", "shader", "graph", "node", "connect", "vshader", "visual"]

## Shader mode ids (Shader.Mode): 0 spatial, 1 canvas_item, 2 particles, 3 sky, 4 fog.
const MODE_NAMES := {0: "spatial", 1: "canvas_item", 2: "particles", 3: "sky", 4: "fog"}


func register(registry: MCPToolRegistry, _server: Node) -> void:
	var g := func(desc: String) -> MCPToolOptions:
		return MCPToolOptions.new().with_description(desc).with_group(GROUP, GROUP_DESC, GROUP_KW)

	registry.add("vshader.list", _list, g.call("List VisualShader resources (.tres) with their mode.").mark_read_only()
		.with_schema({"type": "object", "properties": {"dir": {"type": "string", "default": "res://"}}}))
	registry.add("vshader.read", _read, g.call("Read a VisualShader graph: mode, node ids with positions and every connection. Node classes appear in the raw .tres (resources.read).").mark_read_only()
		.with_schema({"type": "object", "properties": {"path": {"type": "string"}}, "required": ["path"]}))
	registry.add("vshader.node_types", _node_types, g.call("Catalog of VisualShaderNode classes usable with vshader.node_add.").mark_read_only()
		.with_schema({"type": "object", "properties": {"filter": {"type": "string", "description": "Case-insensitive substring (e.g. texture, color)."}}}))
	registry.add("vshader.node_add", _node_add, g.call("Add a VisualShaderNode class (e.g. VisualShaderNodeTexture2D) at a graph position and save.")
		.with_schema({"type": "object", "properties": {
			"path": {"type": "string"}, "class_name": {"type": "string"},
			"x": {"type": "number", "default": 0.0}, "y": {"type": "number", "default": 0.0},
			"id": {"type": "integer", "description": "Optional explicit id."}},
			"required": ["path", "class_name"]}))
	registry.add("vshader.node_remove", _node_remove, g.call("Remove a node (and its connections) from a VisualShader and save.")
		.with_schema({"type": "object", "properties": {
			"path": {"type": "string"}, "id": {"type": "integer"}},
			"required": ["path", "id"]}))
	registry.add("vshader.connect", _connect, g.call("Connect two nodes' ports (from_node/from_port -> to_node/to_port) and save.")
		.with_schema({"type": "object", "properties": {
			"path": {"type": "string"}, "from_node": {"type": "integer"}, "from_port": {"type": "integer"},
			"to_node": {"type": "integer"}, "to_port": {"type": "integer"}},
			"required": ["path", "from_node", "from_port", "to_node", "to_port"]}))
	registry.add("vshader.disconnect", _disconnect, g.call("Disconnect two nodes' ports and save.")
		.with_schema({"type": "object", "properties": {
			"path": {"type": "string"}, "from_node": {"type": "integer"}, "from_port": {"type": "integer"},
			"to_node": {"type": "integer"}, "to_port": {"type": "integer"}},
			"required": ["path", "from_node", "from_port", "to_node", "to_port"]}))
	registry.add("vshader.set_node_param", _set_node_param, g.call("Set a property on a graph node (e.g. `constant` on color/vec constants, `function` on func nodes) and save.")
		.with_schema({"type": "object", "properties": {
			"path": {"type": "string"}, "id": {"type": "integer"}, "property": {"type": "string"}, "value": {}},
			"required": ["path", "id", "property", "value"]}))


func _load_vs(path: String):
	var res = MCPDataUtil.load_resource(path)
	if not (res is VisualShader):
		return null
	return res


func _list(params: Dictionary) -> Dictionary:
	var files: Array = []
	MCPDataUtil.walk_files(String(params.get("dir", "res://")), [".tres"], files, 200)
	var out: Array = []
	for p in files:
		var vs = _load_vs(p)
		if vs != null:
			out.append({"path": p, "mode": MODE_NAMES.get(vs.get_mode(), "unknown")})
	return MCPDataUtil.ok({"visual_shaders": out, "count": out.size()})


func _read(params: Dictionary) -> Dictionary:
	var path := String(params.get("path", ""))
	var vs = _load_vs(path)
	if vs == null:
		return MCPDataUtil.err("NOT_FOUND", "VisualShader not found: %s" % path)
	var nodes := []
	for id in vs.get_node_list():
		var entry := {"id": id, "position": MCPDataUtil.encode(vs.get_node_position(id))}
		var node = vs.get_node(id)
		if node != null:
			entry["class"] = node.get_class()
		nodes.append(entry)
	var connections := []
	for c in vs.get_node_connections():
		connections.append({
			"from_node": c.get("from_node", 0), "from_port": c.get("from_port", 0),
			"to_node": c.get("to_node", 0), "to_port": c.get("to_port", 0)})
	return MCPDataUtil.ok({"path": path, "mode": MODE_NAMES.get(vs.get_mode(), "unknown"), "nodes": nodes,
		"connections": connections, "graph_offset": MCPDataUtil.encode(vs.get_graph_offset())})


func _node_types(params: Dictionary) -> Dictionary:
	var filter := String(params.get("filter", "")).to_lower()
	var types: Array = []
	for cls in ClassDB.get_class_list():
		if not String(cls).begins_with("VisualShaderNode"):
			continue
		if filter != "" and not String(cls).to_lower().contains(filter):
			continue
		if ClassDB.can_instantiate(cls):
			types.append(String(cls))
	types.sort()
	return MCPDataUtil.ok({"types": types, "count": types.size()})


func _node_add(params: Dictionary) -> Dictionary:
	var path := String(params.get("path", ""))
	var vs = _load_vs(path)
	if vs == null:
		return MCPDataUtil.err("NOT_FOUND", "VisualShader not found: %s" % path)
	var cls := String(params.get("class_name", ""))
	if not ClassDB.class_exists(cls) or not ClassDB.is_parent_class(cls, "VisualShaderNode"):
		return MCPDataUtil.err("UNKNOWN_CLASS", "not a VisualShaderNode class: %s" % cls)
	var id: int = vs.add_node(cls, Vector2(float(params.get("x", 0.0)), float(params.get("y", 0.0))),
		int(params.get("id", -1)))
	var e := ResourceSaver.save(vs, path)
	if e != OK:
		return MCPDataUtil.err("SAVE_FAILED", "save failed (code %d)" % e)
	return MCPDataUtil.ok({"path": path, "id": id, "class": cls})


func _node_remove(params: Dictionary) -> Dictionary:
	var path := String(params.get("path", ""))
	var vs = _load_vs(path)
	if vs == null:
		return MCPDataUtil.err("NOT_FOUND", "VisualShader not found: %s" % path)
	var id := int(params.get("id", -1))
	if not id in vs.get_node_list():
		return MCPDataUtil.err("NOT_FOUND", "node id not in graph: %d" % id)
	vs.remove_node(id)
	var e := ResourceSaver.save(vs, path)
	if e != OK:
		return MCPDataUtil.err("SAVE_FAILED", "save failed (code %d)" % e)
	return MCPDataUtil.ok({"path": path, "removed": id})


func _connect(params: Dictionary) -> Dictionary:
	var path := String(params.get("path", ""))
	var vs = _load_vs(path)
	if vs == null:
		return MCPDataUtil.err("NOT_FOUND", "VisualShader not found: %s" % path)
	var e: int = vs.connect_nodes(int(params.get("from_node", 0)), int(params.get("from_port", 0)),
		int(params.get("to_node", 0)), int(params.get("to_port", 0)))
	if e != OK:
		return MCPDataUtil.err("CONNECT_FAILED", "connect_nodes failed (code %d); check the node ids and ports" % e)
	e = ResourceSaver.save(vs, path)
	if e != OK:
		return MCPDataUtil.err("SAVE_FAILED", "save failed (code %d)" % e)
	return MCPDataUtil.ok({"path": path, "connection": {
		"from": [int(params.get("from_node", 0)), int(params.get("from_port", 0))],
		"to": [int(params.get("to_node", 0)), int(params.get("to_port", 0))]}})


func _disconnect(params: Dictionary) -> Dictionary:
	var path := String(params.get("path", ""))
	var vs = _load_vs(path)
	if vs == null:
		return MCPDataUtil.err("NOT_FOUND", "VisualShader not found: %s" % path)
	var target := {
		"from_node": int(params.get("from_node", 0)), "from_port": int(params.get("from_port", 0)),
		"to_node": int(params.get("to_node", 0)), "to_port": int(params.get("to_port", 0))}
	var found := false
	for c in vs.get_node_connections():
		if c.get("from_node", -1) == target["from_node"] and c.get("from_port", -1) == target["from_port"] \
				and c.get("to_node", -1) == target["to_node"] and c.get("to_port", -1) == target["to_port"]:
			found = true
			break
	if not found:
		return MCPDataUtil.err("NOT_FOUND", "no such connection in the graph")
	vs.disconnect_nodes(target["from_node"], target["from_port"], target["to_node"], target["to_port"])
	var e := ResourceSaver.save(vs, path)
	if e != OK:
		return MCPDataUtil.err("SAVE_FAILED", "save failed (code %d)" % e)
	return MCPDataUtil.ok({"path": path, "disconnected": target})


func _set_node_param(params: Dictionary) -> Dictionary:
	var path := String(params.get("path", ""))
	var vs = _load_vs(path)
	if vs == null:
		return MCPDataUtil.err("NOT_FOUND", "VisualShader not found: %s" % path)
	var id := int(params.get("id", 0))
	if not id in vs.get_node_list():
		return MCPDataUtil.err("NOT_FOUND", "node id not in graph: %d" % id)
	var node = vs.get_node(id)
	if node == null:
		return MCPDataUtil.err("NOT_FOUND", "node not found: %d" % id)
	var prop := String(params.get("property", ""))
	var value = MCPDataUtil.decode(params.get("value"))
	node.set(prop, value)
	var e := ResourceSaver.save(vs, path)
	if e != OK:
		return MCPDataUtil.err("SAVE_FAILED", "save failed (code %d)" % e)
	return MCPDataUtil.ok({"path": path, "id": id, "property": prop,
		"value": MCPDataUtil.encode(node.get(prop))})
