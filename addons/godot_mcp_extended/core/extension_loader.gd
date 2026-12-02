@tool
class_name MCPExtension
extends RefCounted
## Base class for MCP tool suites written in GDScript.
##
## Create a script with a class_name that extends MCPExtension, override
## register(), and it is discovered automatically: every tool registered
## from there appears in the MCP catalog (under its group) without touching
## the Go server.


func register(_registry: MCPToolRegistry, _server: Node) -> void:
	push_warning("MCPExtension: register() not overridden in %s" % get_script().resource_path)


## Discover and register every MCPExtension subclass in the project.
## Returns the list of loaded extension class names. Called by the server on
## startup and again on refresh, which gives extension scripts hot-reload
## semantics through the MCP refresh_tools tool.
static func load_all(registry: MCPToolRegistry, server: Node) -> Array:
	var found := {}  # path -> class name ("" when not in the global cache yet)
	for entry in ProjectSettings.get_global_class_list():
		if String(entry.get("base", "")) != "MCPExtension":
			continue
		var path := String(entry.get("path", ""))
		if path.is_empty() or not FileAccess.file_exists(path):
			continue
		if path.begins_with("res://addons/godot_mcp_extended/core/"):
			continue  # never load the base class itself
		found[path] = String(entry.get("class", ""))
	# First-run import: the plugin initializes mid-scan, before the editor's
	# global class cache knows our builtin suites, and the list above comes
	# back empty (catalog collapses to the base commands). Walk the directory
	# directly as well so builtin suites always register.
	_collect_scripts("res://addons/godot_mcp_extended/extensions", found)
	print("[Godot MCP] load_all: %d candidate scripts (server #%s)" % [found.size(), str(server.get_instance_id())])
	var loaded := []
	for path in found.keys():
		# CACHE_MODE_REPLACE: a reload storm (editor scans, plugin reloads)
		# can leave corrupted bytecode in the resource cache; loading from
		# the cache then either fails or returns a script whose new() faults
		# with "Internal script error! Opcode: 0". Replacing the cached
		# resource forces a fresh compile from disk, so every refresh gets
		# a clean script and silently-missing suites recover.
		var script: GDScript = ResourceLoader.load(path, "GDScript", ResourceLoader.CACHE_MODE_REPLACE)
		if script == null or not _is_extension(script):
			push_warning("[Godot MCP] extension failed to load: %s" % path)
			continue
		var ext = script.new()
		ext.register(registry, server)
		loaded.append(found[path] if String(found[path]) != "" else path)
	print("[Godot MCP] load_all: %d/%d suites registered" % [loaded.size(), found.size()])
	return loaded


static func _collect_scripts(dir_path: String, out: Dictionary) -> void:
	var d := DirAccess.open(dir_path)
	if d == null:
		return
	d.list_dir_begin()
	var name := d.get_next()
	while name != "":
		var full := dir_path.path_join(name)
		if d.current_is_dir():
			_collect_scripts(full, out)
		elif name.ends_with(".gd"):
			out[full] = out.get(full, "")
		name = d.get_next()
	d.list_dir_end()


static func _is_extension(script: Script) -> bool:
	var s: Script = script
	while s != null:
		if s.get_global_name() == "MCPExtension":
			return true
		s = s.get_base_script()
	return false
