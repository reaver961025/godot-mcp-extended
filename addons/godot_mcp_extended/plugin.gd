@tool
extends EditorPlugin
## Editor plugin entry point: instantiates the MCP WebSocket server node
## inside the editor and cleans it up on exit.

var _server: Node


func _enter_tree() -> void:
	_server = preload("res://addons/godot_mcp_extended/core/mcp_server.gd").new()
	_server.name = "GodotMCPServer"
	add_child(_server)


func _exit_tree() -> void:
	if is_instance_valid(_server):
		_server.queue_free()
	_server = null
