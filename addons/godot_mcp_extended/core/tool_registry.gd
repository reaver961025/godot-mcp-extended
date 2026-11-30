@tool
class_name MCPToolRegistry
extends RefCounted
## Registry of tool handlers plus their metadata. The MCP server dispatches
## incoming tool calls here and builds the tools.list payload from it.


var _tools := {}  # method:String -> { "handler": Callable, "meta": Dictionary }
var _extension_methods := []  # methods registered during extension load
var _loading_extensions := false
var _keep_alive := []  # strong refs to the objects bound to handlers


## Begin/end extension registration windows: tools registered in between
## are tracked so hot-reload can remove exactly those.
func begin_extension_load() -> void:
	_loading_extensions = true


func end_extension_load() -> void:
	_loading_extensions = false


## Remove every tool registered by extensions (used on hot-reload).
func clear_extension_tools() -> void:
	for method in _extension_methods:
		_tools.erase(method)
	_extension_methods.clear()


func add(method: String, handler: Callable, options: MCPToolOptions = null) -> bool:
	if method.is_empty() or not handler.is_valid():
		return false
	if _tools.has(method):
		push_warning("MCP registry: duplicate tool %s ignored (first registered wins)" % method)
		return false
	var meta := {}
	if options != null:
		meta = options.to_dict()
	_tools[method] = {"handler": handler, "meta": meta}
	# Method Callables bind weakly to their object: command/extension
	# instances are RefCounted and would be freed after register() returns,
	# turning every dispatch into a "null instance" call. Keep them alive
	# for the lifetime of the registry.
	var bound = handler.get_object()
	if bound is Object:
		_keep_alive.append(bound)
	if _loading_extensions:
		_extension_methods.append(method)
	return true


func remove(method: String) -> void:
	_tools.erase(method)


func clear() -> void:
	_tools.clear()


func has(method: String) -> bool:
	return _tools.has(method)


func methods() -> Array:
	return _tools.keys()


## Dispatch a tool call. Handlers must return a Dictionary; "success" is
## forced to true when absent so every tool answers the shared envelope.
func call_tool(method: String, params: Dictionary) -> Dictionary:
	if not _tools.has(method):
		return {"success": false, "error": "unknown method: %s" % method, "code": "NOT_FOUND"}
	var handler: Callable = _tools[method]["handler"]
	var result = handler.call(params)
	if typeof(result) != TYPE_DICTIONARY:
		return {"success": false, "error": "handler failed (see editor log)", "code": "INTERNAL"}
	var dict: Dictionary = result
	if not dict.has("success"):
		dict["success"] = true
	return dict


func tool_meta_list() -> Array:
	var out := []
	for method in _tools.keys():
		var meta: Dictionary = _tools[method]["meta"]
		var entry := {"method": method}
		for key in ["description", "group", "schema", "annotations"]:
			if meta.has(key) and meta[key] != null:
				entry[key] = meta[key]
		out.append(entry)
	out.sort_custom(func(a, b) -> bool: return String(a["method"]) < String(b["method"]))
	return out


func get_schema(method: String) -> Dictionary:
	if not _tools.has(method):
		return {}
	var meta: Dictionary = _tools[method]["meta"]
	return meta.get("schema", {})


## Unique group definitions across all registered tools.
func group_defs() -> Array:
	var groups := {}
	for method in _tools.keys():
		var meta: Dictionary = _tools[method]["meta"]
		var g := String(meta.get("group", ""))
		if g != "" and not groups.has(g):
			groups[g] = {
				"name": g,
				"description": String(meta.get("group_description", "")),
				"keywords": meta.get("group_keywords", []),
			}
	return groups.values()
