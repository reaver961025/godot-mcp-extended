@tool
extends RefCounted
## Runtime bootstrap commands: add/remove the GodotMCPRuntime autoload that
## lets the running game dial the MCP server's runtime hub. The agent script
## ships inside the addon, so installing it only writes one autoload entry.


const AGENT_PATH := "res://addons/godot_mcp_extended/runtime/runtime_agent.gd"
const AUTOLOAD_KEY := "autoload/GodotMCPRuntime"


func register(registry: MCPToolRegistry, _server: Node) -> void:
	registry.add("runtime_agent.install", _install,
		MCPToolOptions.new() \
			.with_description("Add the GodotMCPRuntime autoload to the project so every game run attaches to the runtime hub. Takes effect on the next game run (F5 or scene.run).") \
			.mark_idempotent())
	registry.add("runtime_agent.uninstall", _uninstall,
		MCPToolOptions.new() \
			.with_description("Remove the GodotMCPRuntime autoload from the project.") \
			.mark_destructive())


func _save_project() -> void:
	ProjectSettings.save_custom(ProjectSettings.globalize_path("res://project.godot"))


func _install(_params: Dictionary) -> Dictionary:
	if not FileAccess.file_exists(AGENT_PATH):
		return {"success": false,
			"error": "runtime agent script missing (reinstall the godot_mcp_extended addon)",
			"code": "NOT_FOUND"}
	ProjectSettings.set_setting(AUTOLOAD_KEY, "*" + AGENT_PATH)
	_save_project()
	return {
		"success": true,
		"autoload": "GodotMCPRuntime",
		"script": AGENT_PATH,
		"note": "effective on the next game run; the agent idles harmlessly when the MCP server is off",
	}


func _uninstall(_params: Dictionary) -> Dictionary:
	if not ProjectSettings.has_setting(AUTOLOAD_KEY):
		return {"success": true, "note": "autoload was not installed"}
	ProjectSettings.set_setting(AUTOLOAD_KEY, null)
	_save_project()
	return {"success": true, "removed": "GodotMCPRuntime"}
