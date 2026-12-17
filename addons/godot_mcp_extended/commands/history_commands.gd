@tool
extends RefCounted
## MCP history commands: mcp.undo, mcp.redo, mcp.history. They drive the
## file-level journal (MCPHistory) that snapshots every mutating agent edit,
## plus the editor's own undo/redo when the panel asks for it.
## Always visible (no group): recovering from a mistake must never require
## discovering a group first.

const HISTORY := "res://addons/godot_mcp_extended/core/history.gd"


func register(registry: MCPToolRegistry, server: Node) -> void:
	registry.add("mcp.undo", _undo,
		MCPToolOptions.new()
			.with_description("Undo the last agent edit recorded in the MCP file journal (restores the affected .tscn/.gd/.tres bytes and reloads the open scenes). Node-tree edits made through the MCP also appear in Godot's own Ctrl+Z history.")
			.with_schema({"type": "object", "properties": {"steps": {"type": "integer", "default": 1, "description": "How many journal steps to roll back."}}}))
	registry.add("mcp.redo", _redo,
		MCPToolOptions.new()
			.with_description("Re-apply the most recently undone MCP journal step.")
			.with_schema({"type": "object", "properties": {"steps": {"type": "integer", "default": 1}}}))
	registry.add("mcp.history", _history,
		MCPToolOptions.new()
			.with_description("List the MCP edit journal: one entry per file-changing agent call, newest last, with undo/redo cursor state.")
			.mark_read_only()
			.with_schema({"type": "object", "properties": {"limit": {"type": "integer", "default": 30}}}))


func _history_node(server: Node) -> Node:
	# The journal node lives under the MCP server node; the panel bus
	# carries the live server reference (rebuilt servers are picked up).
	var bus := MCPPanelBus.instance()
	if bus != null and bus.has_meta("mcp_server"):
		server = bus.get_meta("mcp_server")
	if server != null:
		return server.get_node_or_null(NodePath("MCPHistory"))
	return null


func _undo(params: Dictionary) -> Dictionary:
	var h := _history_node(_server_from_params())
	if h == null:
		return {"success": false, "error": "history journal not available", "code": "NO_HISTORY"}
	var steps := maxi(1, int(params.get("steps", 1)))
	var last := {}
	var count := 0
	for i in steps:
		last = h.call("undo")
		if not bool(last.get("success", false)):
			break
		count += 1
	if count == 0:
		return last
	return {"success": true, "steps_undone": count, "last": last}


func _redo(params: Dictionary) -> Dictionary:
	var h := _history_node(_server_from_params())
	if h == null:
		return {"success": false, "error": "history journal not available", "code": "NO_HISTORY"}
	var steps := maxi(1, int(params.get("steps", 1)))
	var last := {}
	var count := 0
	for i in steps:
		last = h.call("redo")
		if not bool(last.get("success", false)):
			break
		count += 1
	if count == 0:
		return last
	return {"success": true, "steps_redone": count, "last": last}


func _history(params: Dictionary) -> Dictionary:
	var h := _history_node(_server_from_params())
	if h == null:
		return {"success": true, "entries": [], "note": "no journal recorded yet"}
	var entries: Array = h.call("list_steps")
	var limit := int(params.get("limit", 30))
	if entries.size() > limit:
		entries = entries.slice(entries.size() - limit)
	return {"success": true, "entries": entries, "total": (h.call("list_steps") as Array).size()}


func _server_from_params() -> Node:
	var bus := MCPPanelBus.instance()
	if bus != null and bus.has_meta("mcp_server"):
		return bus.get_meta("mcp_server")
	return null
