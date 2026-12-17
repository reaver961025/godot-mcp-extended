@tool
class_name MCPToolRegistry
extends RefCounted
## Registry of tool handlers plus their metadata. The MCP server dispatches
## incoming tool calls here and builds the tools.list payload from it.


var _tools := {}  # method:String -> { "handler": Callable, "meta": Dictionary }
var _aliases := {}  # former method name -> method it now answers for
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


## Let a tool also answer calls made under `alias` (a name it had before a
## rename). The alias dispatches to `method` but is left out of tools.list,
## so the catalog shows a single name per tool.
func add_alias(alias: String, method: String) -> bool:
	if alias.is_empty() or not _tools.has(method) or _tools.has(alias) or _aliases.has(alias):
		return false
	_aliases[alias] = method
	return true


func remove(method: String) -> void:
	_tools.erase(method)
	for alias in _aliases:
		if _aliases[alias] == method:
			_aliases.erase(alias)


func clear() -> void:
	_tools.clear()
	_aliases.clear()


func has(method: String) -> bool:
	return _tools.has(method) or _aliases.has(method)


func methods() -> Array:
	return _tools.keys()


## Dispatch a tool call. Handlers must return a Dictionary; "success" is
## forced to true when absent so every tool answers the shared envelope.
func call_tool(method: String, params: Dictionary) -> Dictionary:
	if _aliases.has(method):
		method = _aliases[method]
	if not _tools.has(method):
		return {"success": false, "error": "unknown method: %s" % method, "code": "NOT_FOUND"}
	var handler: Callable = _tools[method]["handler"]
	var result = handler.call(params)
	if typeof(result) != TYPE_DICTIONARY:
		return {"success": false, "error": "handler failed (see editor log)", "code": "INTERNAL"}
	var dict: Dictionary = result
	# A runtime error inside a handler aborts it and yields the return type's
	# default value — an empty Dictionary. Every real handler returns at least
	# "success", so an empty answer is a failed call, never an empty success.
	if dict.is_empty():
		return {"success": false, "error": "handler aborted by a script error (see editor log)", "code": "INTERNAL"}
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


## True when the tool declared the readOnly annotation: the dispatch
## wrapper uses it to decide whether an edit belongs in the file journal.
func is_read_only(method: String) -> bool:
	var m := method
	if _aliases.has(m):
		m = _aliases[m]
	if not _tools.has(m):
		return false
	var meta: Dictionary = _tools[m]["meta"]
	var ann: Dictionary = meta.get("annotations", {})
	return bool(ann.get("readOnly", false))


func get_schema(method: String) -> Dictionary:
	if _aliases.has(method):
		method = _aliases[method]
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
