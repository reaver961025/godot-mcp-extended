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
# Set to "1" to start the bridge inside a headless editor (an editor running
# in a container or CI that an MCP client drives remotely). Batch runs such as
# `godot --headless --import` must leave it unset.
const ALLOW_HEADLESS_ENV := "GODOT_MCP_ALLOW_HEADLESS"

var _server: Node
var _rebuilding := false


func _enter_tree() -> void:
	# A headless run gets no bridge unless explicitly allowed. During
	# `godot --headless --import` the engine recompiles scripts while the first
	# scan runs; a pump thread executing a script that is being reloaded dies
	# with "Nonexistent function '_drain_replies'" and can take the whole
	# process down with SIGSEGV (exit code 139), which fails the import.
	# Nothing can connect to the bridge during a batch import anyway.
	if DisplayServer.get_name() == "headless" and not _headless_allowed():
		print("[Godot MCP] headless run: bridge not started (set %s=1 to start it)" % ALLOW_HEADLESS_ENV)
		return
	_spawn_server()


func _headless_allowed() -> bool:
	var value := OS.get_environment(ALLOW_HEADLESS_ENV).strip_edges().to_lower()
	return value in ["1", "true", "yes", "on"]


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
