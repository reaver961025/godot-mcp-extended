@tool
extends EditorPlugin
## Editor plugin entry point: instantiates the MCP WebSocket server node
## inside the editor and cleans it up on exit. When the server's watchdog
## reports a corrupt instance (repeated pump-thread deaths after script
## reload storms), the whole node is torn down and rebuilt from a fresh
## script load — including the tool registry and extension suites.

const SERVER_SCRIPT := "res://addons/godot_mcp_extended/core/mcp_server.gd"
# Delay before rebuilding so the reload storm that killed the old instance
# has time to settle; rebuilding into a still-active storm just repeats it.
const REBUILD_SETTLE_S := 5.0

var _server: Node
var _rebuilding := false


func _enter_tree() -> void:
	_spawn_server()


func _exit_tree() -> void:
	if is_instance_valid(_server):
		_server.queue_free()
	_server = null


func _spawn_server() -> void:
	_server = load(SERVER_SCRIPT).new()
	_server.name = "GodotMCPServer"
	_server.rebuild_requested.connect(_rebuild_server)
	add_child(_server)


func _rebuild_server() -> void:
	if _rebuilding:
		return
	_rebuilding = true
	print("[Godot MCP] rebuilding MCP server node after corrupt instance")
	if is_instance_valid(_server):
		_server.queue_free()
	_server = null
	await get_tree().create_timer(REBUILD_SETTLE_S).timeout
	if _rebuilding:
		_rebuilding = false
		_spawn_server()
