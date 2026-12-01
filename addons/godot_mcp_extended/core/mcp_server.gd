@tool
extends Node
## The MCP WebSocket server node. Serves JSON-RPC 2.0 over WebSocket on
## 127.0.0.1 (port band 6650-6669, pin with GODOT_MCP_EDITOR_PORT), with
## first-frame token auth.
##
## Socket I/O runs on a dedicated thread so the bridge stays responsive no
## matter how the editor paces its main loop (headless/low-processor mode
## included). Tool handlers still execute on the MAIN thread via
## call_deferred, because they touch EditorInterface.

const PORT_MIN := 6650
const PORT_MAX := 6669
const AUTH_TIMEOUT_MS := 10000

var _server := TCPServer.new()
var _peers := {}          # WebSocketPeer -> {"authed": bool, "opened_ms": int}
var _port := -1
var _token := ""
var _registry: MCPToolRegistry
var _mutex := Mutex.new()
var _thread: Thread
var _thread_started_ms := 0
var _stop := false
var _jobs := []           # main-thread jobs: {peer, id, method, params}
var _replies := []        # responses from main thread, consumed by the thread


func _ready() -> void:
	_registry = MCPToolRegistry.new()
	_token = _generate_token()
	_register_builtin_commands()
	# Extensions load eagerly here (main thread) so tools.list can be
	# answered directly by the pump thread without touching the editor.
	_registry.begin_extension_load()
	MCPExtension.load_all(_registry, self)
	_registry.end_extension_load()
	if _start_listening():
		_thread = Thread.new()
		_thread.start(_pump)
		_thread_started_ms = Time.get_ticks_msec()


# A GDScript VM fault inside the pump thread (seen when a first-run import
# regenerates .uid files and reloads scripts whose bytecode the thread is
# executing) silently kills the loop. The watchdog below restarts it so the
# bridge comes back without restarting the editor. The grace period avoids
# restarting a healthy thread that has not been scheduled yet.
func _process(_delta: float) -> void:
	if _stop or _thread == null:
		return
	if _thread.is_started() and not _thread.is_alive() \
			and Time.get_ticks_msec() - _thread_started_ms > 5000:
		_thread.wait_to_finish()
		_thread = Thread.new()
		_thread.start(_pump)
		_thread_started_ms = Time.get_ticks_msec()


func _exit_tree() -> void:
	_stop = true
	if _thread != null and _thread.is_started():
		if _thread.is_alive():
			_thread.wait_to_finish()
		# A fault-dead thread cannot be joined safely; leave it to the OS.
		_thread = null
	MCPRegistryEntry.unpublish()


func _generate_token() -> String:
	return Crypto.new().generate_random_bytes(32).hex_encode()


func _start_listening() -> bool:
	var pinned := OS.get_environment("GODOT_MCP_EDITOR_PORT")
	if not pinned.is_empty():
		if _server.listen(int(pinned), "127.0.0.1") == OK:
			_port = int(pinned)
		else:
			push_error("MCP: pinned port %s unavailable" % pinned)
			return false
	else:
		for p in range(PORT_MIN, PORT_MAX + 1):
			if _server.listen(p, "127.0.0.1") == OK:
				_port = p
				break
	if _port > 0:
		MCPRegistryEntry.publish(_port, _token)
		print("MCP: godot-mcp-extended listening on 127.0.0.1:%d" % _port)
		return true
	return false


# ---- pump thread: owns all socket I/O -----------------------------------

func _pump() -> void:
	while not _stop:
		_mutex.lock()
		var server := _server
		var peers: Array = _peers.keys().duplicate()
		_mutex.unlock()

		while server != null and server.is_connection_available():
			var tcp := server.take_connection()
			var peer := WebSocketPeer.new()
			# tools.list with every schema can reach a few MB; the default
			# 64KiB outbound buffer overflows and drops the frame.
			peer.set_outbound_buffer_size(16 * 1024 * 1024)
			if peer.accept_stream(tcp) == OK:
				_mutex.lock()
				_peers[peer] = {"authed": false, "opened_ms": Time.get_ticks_msec()}
				_mutex.unlock()

		for peer in peers:
			peer.poll()
			var state: int = peer.get_ready_state()
			if state == WebSocketPeer.STATE_OPEN:
				_pump_peer(peer)
			elif state == WebSocketPeer.STATE_CLOSED:
				_mutex.lock()
				_peers.erase(peer)
				_mutex.unlock()
		_drain_replies()
		OS.delay_msec(10)


func _pump_peer(peer: WebSocketPeer) -> void:
	_mutex.lock()
	var ctx: Dictionary = _peers.get(peer, {})
	_mutex.unlock()
	if not ctx.get("authed", false):
		if Time.get_ticks_msec() - int(ctx.get("opened_ms", 0)) > AUTH_TIMEOUT_MS:
			peer.close(1008, "auth timeout")
			return
	while peer.get_available_packet_count() > 0:
		var text := peer.get_packet().get_string_from_utf8()
		if not _handle_frame(peer, text):
			break


# Returns false when the peer was closed (stop reading this cycle).
func _handle_frame(peer: WebSocketPeer, text: String) -> bool:
	var parsed = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		_send(peer, {"jsonrpc": "2.0", "id": null, "error": {"code": -32700, "message": "parse error"}})
		return true
	var msg: Dictionary = parsed

	_mutex.lock()
	var authed: bool = _peers.get(peer, {}).get("authed", false)
	_mutex.unlock()
	if not authed:
		if String(msg.get("auth", "")) == _token:
			_mutex.lock()
			var ctx: Dictionary = _peers.get(peer, {})
			ctx["authed"] = true
			_peers[peer] = ctx
			_mutex.unlock()
			_send(peer, {
				"authed": true,
				"godot_version": Engine.get_version_info().get("string", ""),
				"version": "1.0.0",
				"project_path": MCPRegistryEntry.project_key(),
			})
			return true
		peer.close(1008, "invalid token")
		_mutex.lock()
		_peers.erase(peer)
		_mutex.unlock()
		return false

	var id = msg.get("id", null)
	var method := String(msg.get("method", ""))
	if method.is_empty():
		_send(peer, _error(id, -32600, "invalid request"))
		return true

	# Thread-safe meta tools: pure registry reads, no editor API.
	match method:
		"ping":
			_send(peer, _result(id, {"success": true}))
			return true
		"tools.list":
			_mutex.lock()
			var tools := _registry.tool_meta_list()
			var groups := _registry.group_defs()
			_mutex.unlock()
			var include_schema := true
			if typeof(msg.get("params")) == TYPE_DICTIONARY:
				include_schema = bool(msg["params"].get("include_schema", true))
			if not include_schema:
				for entry in tools:
					entry.erase("schema")
			_send(peer, _result(id, {"tools": tools, "groups": groups}))
			return true
		"tools.schema":
			var m := ""
			if typeof(msg.get("params")) == TYPE_DICTIONARY:
				m = String(msg["params"].get("method", ""))
			_mutex.lock()
			var schema := _registry.get_schema(m)
			_mutex.unlock()
			_send(peer, _result(id, {"schema": schema}))
			return true

	# Everything else (editor tools, refresh) is dispatched to the main
	# thread; the reply is picked up by _drain_replies.
	var params: Dictionary = msg.get("params", {}) if typeof(msg.get("params")) == TYPE_DICTIONARY else {}
	_mutex.lock()
	_jobs.append({"peer": peer, "id": id, "method": method, "params": params})
	_mutex.unlock()
	call_deferred("_drain_jobs")
	return true


func _send(peer: WebSocketPeer, payload: Dictionary) -> void:
	if peer.get_ready_state() == WebSocketPeer.STATE_OPEN:
		peer.send_text(JSON.stringify(payload))


func _drain_replies() -> void:
	_mutex.lock()
	var replies: Array = _replies.duplicate()
	_replies.clear()
	_mutex.unlock()
	for r in replies:
		var peer: WebSocketPeer = r["peer"]
		if peer.get_ready_state() == WebSocketPeer.STATE_OPEN:
			peer.send_text(JSON.stringify(r["payload"]))


# ---- main thread: executes tool calls ------------------------------------

func _drain_jobs() -> void:
	_mutex.lock()
	var jobs: Array = _jobs.duplicate()
	_jobs.clear()
	_mutex.unlock()
	for job in jobs:
		var peer: WebSocketPeer = job["peer"]
		var result = null
		if String(job["method"]) == "refresh":
			result = _refresh_extensions()
		else:
			result = _registry.call_tool(String(job["method"]), job["params"])
		if typeof(result) != TYPE_DICTIONARY:
			# A runtime error inside the handler aborts its call chain; report
			# a clean envelope instead of stringifying null.
			result = {"success": false, "error": "handler failed (see editor log)", "code": "INTERNAL"}
		_mutex.lock()
		_replies.append({"peer": peer, "payload": _result(job["id"], result)})
		_mutex.unlock()


func _refresh_extensions() -> Dictionary:
	_registry.clear_extension_tools()
	_registry.begin_extension_load()
	MCPExtension.load_all(_registry, self)
	_registry.end_extension_load()
	return {"success": true, "refreshed": true}


func _result(id, result: Dictionary) -> Dictionary:
	return {"jsonrpc": "2.0", "id": id, "result": result}


func _error(id, code: int, message: String) -> Dictionary:
	return {"jsonrpc": "2.0", "id": id, "error": {"code": code, "message": message}}


func _register_builtin_commands() -> void:
	for script_path in [
		"res://addons/godot_mcp_extended/commands/scene_commands.gd",
		"res://addons/godot_mcp_extended/commands/node_commands.gd",
		"res://addons/godot_mcp_extended/commands/script_commands.gd",
		"res://addons/godot_mcp_extended/commands/editor_commands.gd",
		"res://addons/godot_mcp_extended/commands/project_commands.gd",
		"res://addons/godot_mcp_extended/commands/runtime_commands.gd",
	]:
		var cmd = load(script_path).new()
		cmd.register(_registry, self)
