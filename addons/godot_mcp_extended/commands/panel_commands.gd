@tool
extends RefCounted
## Panel/runtime support commands. panel.elicit shows a question in the
## editor MCP panel and returns the human's answer (ask_user's editor
## target); panel.runtime_control plays/stops/pauses the game from agent
## flows; panel.server_info reports the local bridge state.
## Group "panel": on demand, so the eager catalog stays small.


func register(registry: MCPToolRegistry, server: Node) -> void:
	_server = server
	registry.add("panel.elicit", _elicit,
		MCPToolOptions.new()
			.with_description("Internal: route an ask_user question to the editor MCP panel and wait for the human's answer (used by ask_user target=editor).")
			.with_schema({
				"type": "object",
				"properties": {
					"message": {"type": "string"},
					"kind": {"type": "string", "enum": ["confirm", "text", "choice"], "default": "confirm"},
					"choices": {"type": "array", "items": {"type": "string"}},
					"default": {},
					"title": {"type": "string"},
				},
				"required": ["message"],
			}))
	registry.add("panel.runtime_control", _runtime_control,
		MCPToolOptions.new()
			.with_description("Start or stop the game from the editor (same buttons the panel exposes). action: run | run_scene | stop. For pause/step of a RUNNING game use runtime_freeze/runtime_step from the runtime group.")
			.with_schema({
				"type": "object",
				"properties": {
					"action": {"type": "string", "enum": ["run", "run_scene", "stop"]},
					"path": {"type": "string", "description": "Scene to play for run_scene."},
				},
				"required": ["action"],
			}))
	registry.add("panel.server_info", _server_info,
		MCPToolOptions.new()
			.with_description("Report the editor-side bridge state: port, uptime, extension suites, journal size and Godot version.")
			.mark_read_only())


var _server: Node = null


func _bus() -> Node:
	return MCPPanelBus.instance()


func _elicit(params: Dictionary) -> Dictionary:
	var bus := _bus()
	if bus == null:
		return {"success": false, "error": "panel bus not available (panel disabled)", "code": "NO_PANEL"}
	var payload := {
		"message": String(params.get("message", "")),
		"kind": String(params.get("kind", "confirm")),
	}
	if params.has("choices"):
		payload["choices"] = params["choices"]
	if params.has("default"):
		payload["default"] = params["default"]
	if params.has("title"):
		payload["title"] = params["title"]
	var answer: Dictionary = await bus.call("elicit", payload)
	return {"success": true, "action": answer.get("action", "cancel"), "content": answer.get("content", {})}


func _runtime_control(params: Dictionary) -> Dictionary:
	var action := String(params.get("action", ""))
	match action:
		"run":
			EditorInterface.play_main_scene()
		"run_scene":
			var path := String(params.get("path", ""))
			if path.is_empty() or not ResourceLoader.exists(path):
				return {"success": false, "error": "scene not found", "code": "NOT_FOUND"}
			EditorInterface.play_custom_scene(path)
		"stop":
			EditorInterface.stop_playing_scene()
		_:
			return {"success": false, "error": "unknown action %s" % action, "code": "INVALID_PARAMS"}
	return {"success": true, "action": action, "playing": EditorInterface.is_playing_scene()}


func _server_info(_params: Dictionary) -> Dictionary:
	var info := {
		"success": true,
		"godot_version": Engine.get_version_info().get("string", ""),
		"playing": EditorInterface.is_playing_scene(),
		"open_scenes": EditorInterface.get_open_scenes(),
	}
	var bus := _bus()
	if bus != null:
		var activity: Array = bus.get("activity")
		info["recent_calls"] = activity.size()
	var history := bus.get_node_or_null(NodePath("MCPHistory")) if bus != null else null
	if history != null:
		info["journal_entries"] = (history.call("list_steps") as Array).size()
	return info
