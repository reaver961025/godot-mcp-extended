@tool
class_name MCPQuestWeaverSuite
extends MCPExtension
## MCP tools for Nexus Quest Weaver. Quest blueprints (.quest) are binary
## resources (store_var), so every operation goes through the addon's own
## resource classes inside the editor: load, edit node graph, save.
## All tools live in the "quest_weaver" on-demand group.


const GROUP := "quest_weaver"


func register(registry: MCPToolRegistry, _server: Node) -> void:
	var g := func(desc: String) -> MCPToolOptions:
		return MCPToolOptions.new().with_description(desc).with_group(GROUP,
			"Nexus Quest Weaver tools (quest blueprints, objectives, rewards, runtime state)",
			["quest", "objective", "mission", "task", "rpg"])

	registry.add("quest.list", _list, g.call("List quest blueprints (.quest files) with their quest ids and titles.").mark_read_only()
		.with_schema({"type": "object", "properties": {"dir": {"type": "string", "default": "res://quests"}}}))
	registry.add("quest.read", _read, g.call("Read a quest blueprint: context node (id, title, description, rewards, type), graph nodes and connections.").mark_read_only()
		.with_schema({"type": "object", "properties": {"path": {"type": "string"}}, "required": ["path"]}))
	registry.add("quest.create", _create, g.call("Create a new quest blueprint with a context node (MAIN or SIDE quest type) and a Start node.")
		.with_schema({"type": "object", "properties": {
			"path": {"type": "string"}, "quest_id": {"type": "string"},
			"title": {"type": "string"}, "description": {"type": "string"},
			"main": {"type": "boolean", "default": false}},
			"required": ["path", "quest_id", "title"]}))
	registry.add("quest.set_info", _set_info, g.call("Update a quest's id, title or description.")
		.with_schema({"type": "object", "properties": {
			"path": {"type": "string"}, "title": {"type": "string"},
			"description": {"type": "string"}, "quest_id": {"type": "string"}},
			"required": ["path"]}))
	registry.add("quest.add_task", _add_task, g.call("Add a Task node with objectives. Objective trigger: MANUAL=0, ITEM_COLLECT=1, LOCATION_ENTER=2, INTERACT=3, KILL=4.")
		.with_schema({"type": "object", "properties": {
			"path": {"type": "string"}, "task_id": {"type": "string"}, "description": {"type": "string"},
			"objectives": {"type": "array", "description": "[{id, trigger_type, requirements, trigger_params}]"}},
			"required": ["path", "task_id"]}))
	registry.add("quest.add_node", _add_node, g.call("Add a flow node: branch, random, parallel, synchronize, event_listener, set_variable, jump, anchor, comment.")
		.with_schema({"type": "object", "properties": {
			"path": {"type": "string"}, "node_type": {"type": "string"}, "node_id": {"type": "string"},
			"properties": {"type": "object"}},
			"required": ["path", "node_type", "node_id"]}))
	registry.add("quest.connect", _connect, g.call("Connect two nodes (from output port to input port).")
		.with_schema({"type": "object", "properties": {
			"path": {"type": "string"}, "from": {"type": "string"}, "from_port": {"type": "integer", "default": 0},
			"to": {"type": "string"}, "to_port": {"type": "integer", "default": 0}},
			"required": ["path", "from", "to"]}))
	registry.add("quest.remove_node", _remove_node, g.call("Remove a node (and its connections) from the graph.").mark_destructive()
		.with_schema({"type": "object", "properties": {"path": {"type": "string"}, "node_id": {"type": "string"}}, "required": ["path", "node_id"]}))
	registry.add("quest.set_rewards", _set_rewards, g.call("Set the quest's rewards array (list of {label, amount} or free-form dictionaries).")
		.with_schema({"type": "object", "properties": {"path": {"type": "string"}, "rewards": {"type": "array"}}, "required": ["path", "rewards"]}))
	registry.add("quest.save", _save, g.call("Save a quest blueprint after edits (also rescans so the editor graph updates).")
		.with_schema({"type": "object", "properties": {"path": {"type": "string"}}, "required": ["path"]}))
	registry.add("quest.get_state", _get_state, g.call("Read live quest state (requires the game running with a QuestController): available/active/completed/failed quests.")
		.mark_read_only())


# ---- helpers ------------------------------------------------------------

func _has_qw() -> bool:
	return ResourceLoader.exists("res://addons/quest_weaver/plugin.cfg")


func _fail_no_qw() -> Dictionary:
	return {"success": false, "error": "Nexus Quest Weaver is not installed in this project", "code": "UNSUPPORTED"}


func _res(p) -> String:
	var s := String(p)
	if s.is_empty() or s.begins_with("res://"):
		return s
	return "res://" + s


func _scan_quests(dir_path: String, out: Array, depth: int = 0) -> void:
	if depth > 8:
		return
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return
	dir.list_dir_begin()
	var name := dir.get_next()
	while name != "":
		if not name.begins_with("."):
			var full := dir_path.path_join(name)
			if dir.current_is_dir():
				_scan_quests(full, out, depth + 1)
			elif name.ends_with(".quest"):
				out.append(full)
		name = dir.get_next()


func _load_graph(path: String):
	if not _has_qw():
		return null
	if not ResourceLoader.exists(path):
		return null
	return ResourceLoader.load(path, "Resource")


func _qw_script(rel: String):
	return load("res://addons/quest_weaver/" + rel)


func _context_of(graph) -> Node:
	for node_id in graph.nodes.keys():
		var node = graph.nodes[node_id]
		if String(node.get_script().resource_path).contains("quest_context_node"):
			return node
	return null


func _node_brief(node) -> Dictionary:
	var d := {"id": node.id, "type": node.get_script().get_global_name()}
	var text = node.get("quest_title") if node.get("quest_title") != null else node.get("description")
	if text != null and String(text) != "":
		d["text"] = String(text)
	return d


# ---- handlers -----------------------------------------------------------

func _list(params: Dictionary) -> Dictionary:
	if not _has_qw():
		return _fail_no_qw()
	var files: Array = []
	var dir := _res(params.get("dir", "res://quests"))
	_scan_quests(dir, files)
	var quests := []
	for f in files:
		var graph = _load_graph(f)
		if graph == null:
			continue
		var ctx := _context_of(graph)
		quests.append({
			"path": f,
			"quest_id": ctx.quest_id if ctx != null else "",
			"title": ctx.quest_title if ctx != null else f.get_file(),
		})
	return {"success": true, "quests": quests}


func _read(params: Dictionary) -> Dictionary:
	var graph = _load_graph(_res(params["path"]))
	if graph == null:
		return {"success": false, "error": "quest blueprint not found (or Quest Weaver missing)", "code": "NOT_FOUND"}
	var ctx := _context_of(graph)
	var nodes := []
	for node_id in graph.nodes.keys():
		nodes.append(_node_brief(graph.nodes[node_id]))
	return {
		"success": true,
		"context": {
			"quest_id": ctx.quest_id if ctx != null else "",
			"title": ctx.quest_title if ctx != null else "",
			"description": ctx.quest_description if ctx != null else "",
			"rewards": ctx.rewards if ctx != null else [],
			"type": "MAIN" if ctx != null and int(ctx.quest_type) == 0 else "SIDE",
		},
		"nodes": nodes,
		"connections": graph.connections,
	}


func _create(params: Dictionary) -> Dictionary:
	if not _has_qw():
		return _fail_no_qw()
	var path := _res(params["path"])
	if not path.ends_with(".quest"):
		return {"success": false, "error": "path must end with .quest", "code": "INVALID_PATH"}
	var graph = _qw_script("core/quest_graph_resource.gd").new()
	var ctx = _qw_script("nodes/logic/quest_context_node/quest_context_node_resource.gd").new()
	ctx.id = "context"
	ctx.quest_id = String(params["quest_id"])
	ctx.quest_title = String(params["title"])
	ctx.quest_description = String(params.get("description", ""))
	# QuestType: 0 = MAIN, 1 = SIDE.
	if params.get("main", false):
		ctx.quest_type = 0
	else:
		ctx.quest_type = 1
	var start = _qw_script("nodes/flow/start_node/start_node_resource.gd").new()
	start.id = "start"
	graph.add_node(ctx)
	graph.add_node(start)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var err := ResourceSaver.save(graph, path)
	if err != OK:
		return {"success": false, "error": "save failed (code %d)" % err, "code": "SAVE_FAILED"}
	EditorInterface.get_resource_filesystem().scan()
	return {"success": true, "path": path}


func _set_info(params: Dictionary) -> Dictionary:
	var graph = _load_graph(_res(params["path"]))
	if graph == null:
		return {"success": false, "error": "quest not found", "code": "NOT_FOUND"}
	var ctx := _context_of(graph)
	if ctx == null:
		return {"success": false, "error": "quest has no context node", "code": "INVALID_STATE"}
	if params.has("title"):
		ctx.quest_title = String(params["title"])
	if params.has("description"):
		ctx.quest_description = String(params["description"])
	if params.has("quest_id"):
		ctx.quest_id = String(params["quest_id"])
	return {"success": true}


func _add_task(params: Dictionary) -> Dictionary:
	if not _has_qw():
		return _fail_no_qw()
	var graph = _load_graph(_res(params["path"]))
	if graph == null:
		return {"success": false, "error": "quest not found", "code": "NOT_FOUND"}
	var task = _qw_script("nodes/action/task_node/task_node_resource.gd").new()
	task.id = String(params["task_id"])
	if params.has("description"):
		task.description = String(params["description"])
	var objective_script = _qw_script("editor/conditions/objective_resource.gd")
	if typeof(params.get("objectives")) == TYPE_ARRAY:
		for o in params["objectives"]:
			var obj = objective_script.new()
			obj.id = String(o.get("id", ""))
			obj.trigger_type = int(o.get("trigger_type", 0))
			if typeof(o.get("requirements")) == TYPE_DICTIONARY:
				obj.requirements = o["requirements"]
			if typeof(o.get("trigger_params")) == TYPE_DICTIONARY:
				obj.trigger_params = o["trigger_params"]
			task.objectives.append(obj)
	graph.add_node(task)
	return {"success": true, "node": task.id}


func _add_node(params: Dictionary) -> Dictionary:
	if not _has_qw():
		return _fail_no_qw()
	var graph = _load_graph(_res(params["path"]))
	if graph == null:
		return {"success": false, "error": "quest not found", "code": "NOT_FOUND"}
	var type_map := {
		"branch": "nodes/flow/branch_node/branch_node_resource.gd",
		"random": "nodes/flow/random_node/random_node_resource.gd",
		"parallel": "nodes/flow/parallel_node/parallel_node_resource.gd",
		"synchronize": "nodes/flow/synchronize_node/synchronize_node_resource.gd",
		"event_listener": "nodes/event/event_listener_node/event_listener_node_resource.gd",
		"set_variable": "nodes/action/set_variable_node/set_variable_node_resource.gd",
		"jump": "nodes/flow/jump_node/jump_node_resource.gd",
		"anchor": "nodes/flow/anchor_node/anchor_node_resource.gd",
		"comment": "nodes/utility/comment_node/comment_node_resource.gd",
	}
	var rel: String = type_map.get(String(params["node_type"]), "")
	if rel.is_empty():
		return {"success": false, "error": "unknown node type %s (known: %s)" % [params["node_type"], ", ".join(type_map.keys())], "code": "INVALID_PARAMS"}
	var script = _qw_script(rel)
	if script == null:
		return {"success": false, "error": "node script missing: %s" % rel, "code": "NOT_FOUND"}
	var node = script.new()
	node.id = String(params["node_id"])
	if typeof(params.get("properties")) == TYPE_DICTIONARY:
		for key in params["properties"]:
			var has_prop := false
			for p in node.get_property_list():
				if String(p.get("name", "")) == String(key):
					has_prop = true
					break
			if has_prop:
				node.set(String(key), params["properties"][key])
	graph.add_node(node)
	return {"success": true, "node": node.id}


func _connect(params: Dictionary) -> Dictionary:
	var graph = _load_graph(_res(params["path"]))
	if graph == null:
		return {"success": false, "error": "quest not found", "code": "NOT_FOUND"}
	var from := String(params["from"])
	var to := String(params["to"])
	if not graph.nodes.has(from) or not graph.nodes.has(to):
		return {"success": false, "error": "node not found", "code": "NODE_NOT_FOUND"}
	graph.add_connection(from, int(params.get("from_port", 0)), to, int(params.get("to_port", 0)))
	return {"success": true}


func _remove_node(params: Dictionary) -> Dictionary:
	var graph = _load_graph(_res(params["path"]))
	if graph == null:
		return {"success": false, "error": "quest not found", "code": "NOT_FOUND"}
	if not graph.nodes.has(String(params["node_id"])):
		return {"success": false, "error": "node not found", "code": "NODE_NOT_FOUND"}
	graph.remove_node(String(params["node_id"]))
	return {"success": true}


func _set_rewards(params: Dictionary) -> Dictionary:
	var graph = _load_graph(_res(params["path"]))
	if graph == null:
		return {"success": false, "error": "quest not found", "code": "NOT_FOUND"}
	var ctx := _context_of(graph)
	if ctx == null:
		return {"success": false, "error": "quest has no context node", "code": "INVALID_STATE"}
	ctx.rewards = params["rewards"]
	return {"success": true}


func _save(params: Dictionary) -> Dictionary:
	var path := _res(params["path"])
	var graph = _load_graph(path)
	if graph == null:
		return {"success": false, "error": "quest not found", "code": "NOT_FOUND"}
	var err := ResourceSaver.save(graph, path)
	if err != OK:
		return {"success": false, "error": "save failed (code %d)" % err, "code": "SAVE_FAILED"}
	EditorInterface.get_resource_filesystem().scan()
	return {"success": true, "path": path}


func _get_state(_params: Dictionary) -> Dictionary:
	if not _has_qw():
		return _fail_no_qw()
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return {"success": false, "error": "no scene tree", "code": "INVALID_STATE"}
	var global = tree.root.get_node_or_null(NodePath("QuestWeaverGlobal"))
	if global == null:
		return {"success": false, "error": "game not running (QuestWeaverGlobal autoload absent)", "code": "GAME_NOT_RUNNING"}
	return {
		"success": true,
		"available": global.get_available_quests(),
		"active": global.get_active_quests(),
		"completed": global.get_completed_quests(),
		"failed": global.get_failed_quests(),
	}
