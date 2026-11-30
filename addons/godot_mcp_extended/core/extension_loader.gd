@tool
class_name MCPExtension
extends RefCounted
## Base class for MCP tool suites written in GDScript.
##
## Create a script with a class_name that extends MCPExtension, override
## register(), and it is discovered automatically: every tool registered
## from there appears in the MCP catalog (under its group) without touching
## the Go server. This mirrors the extension model of NPGameDev's
## godot-mcp-toolkit.


func register(_registry: MCPToolRegistry, _server: Node) -> void:
	push_warning("MCPExtension: register() not overridden in %s" % get_script().resource_path)


## Discover and register every MCPExtension subclass in the project.
## Returns the list of loaded extension class names. Called by the server on
## startup and again on refresh, which gives extension scripts hot-reload
## semantics through the MCP refresh_tools tool.
static func load_all(registry: MCPToolRegistry, server: Node) -> Array:
	var loaded := []
	for entry in ProjectSettings.get_global_class_list():
		if String(entry.get("base", "")) != "MCPExtension":
			continue
		var path := String(entry.get("path", ""))
		if path.is_empty() or not FileAccess.file_exists(path):
			continue
		if path.begins_with("res://addons/godot_mcp_extended/core/"):
			continue  # never load the base class itself
		var script := load(path)
		if script == null:
			continue
		var ext = script.new()
		ext.register(registry, server)
		loaded.append(String(entry.get("class", path)))
	return loaded
