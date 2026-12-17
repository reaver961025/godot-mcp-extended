@tool
class_name MCPExtension
extends RefCounted
## Base class for MCP tool suites written in GDScript.
##
## Create a script with a class_name that extends MCPExtension, override
## register(), and it is discovered automatically: every tool registered
## from there appears in the MCP catalog (under its group) without touching
## the Go server.
##
## Discovery locations (2.0):
##   - res://addons/godot_mcp_extended/extensions/**  (builtin suites)
##   - res://addons/*/mcp_extensions/**               (extension pack addons,
##     e.g. the godot-mcp-extensions repository pack)
##   - res://mcp_extensions/**                        (loose project packs)
## Every candidate can be disabled per script path through
## res://.godot-mcp/extensions.cfg (the editor panel writes it).


func register(_registry: MCPToolRegistry, _server: Node) -> void:
	push_warning("MCPExtension: register() not overridden in %s" % get_script().resource_path)


## Config file holding the enable/disable state of extension scripts.
const DISABLED_CONFIG := "res://.godot-mcp/extensions.cfg"
const BUILTIN_DIR := "res://addons/godot_mcp_extended/extensions"
const PACK_GLOBS := [
	"res://addons/*/mcp_extensions",
	"res://mcp_extensions",
]


## Discover and register every MCPExtension subclass in the project.
## Returns the list of loaded extension class names. Called by the server on
## startup and again on refresh, which gives extension scripts hot-reload
## semantics through the MCP refresh_tools tool.
static func load_all(registry: MCPToolRegistry, server: Node) -> Array:
	var found := _candidate_scripts(server)
	print("[Godot MCP] load_all: %d candidate scripts (server #%s)" % [found.size(), str(server.get_instance_id()) if server != null else -1])
	var loaded := []
	var disabled := _disabled_scripts()
	for path in found.keys():
		if disabled.has(path):
			print("[Godot MCP] extension disabled by config: %s" % path)
			continue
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
	_announce(found, loaded, disabled, server)
	return loaded


## Candidate scripts: global class list (fast path) plus a directory walk
## over the builtin and pack locations (first-run import: the plugin
## initializes mid-scan, before the editor's global class cache knows the
## suites, and the class list comes back empty).
static func _candidate_scripts(server: Node) -> Dictionary:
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
	_collect_scripts(BUILTIN_DIR, found)
	for glob_dir in _pack_dirs():
		_collect_scripts(glob_dir, found)
	return found


## Directory prefixes of installable extension packs.
static func _pack_dirs() -> Array:
	var dirs := []
	var d := DirAccess.open("res://addons")
	if d != null:
		d.list_dir_begin()
		var name := d.get_next()
		while name != "":
			if d.current_is_dir() and not name.begins_with(".") and name != "godot_mcp_extended":
				var candidate := "res://addons/%s/mcp_extensions" % name
				if DirAccess.dir_exists_absolute(candidate):
					dirs.append(candidate)
			name = d.get_next()
		d.list_dir_end()
	if DirAccess.dir_exists_absolute("res://mcp_extensions"):
		dirs.append("res://mcp_extensions")
	return dirs


## Scripts disabled by the user through the panel (or by hand).
static func _disabled_scripts() -> Dictionary:
	var out := {}
	var cfg := ConfigFile.new()
	if cfg.load(DISABLED_CONFIG) != OK:
		return out
	for key in cfg.get_section_keys("disabled") if cfg.has_section("disabled") else []:
		if bool(cfg.get_value("disabled", key, false)):
			out[key] = true
	return out


## Set (or clear) the disabled flag of one extension script and persist it.
static func set_disabled(script_path: String, disabled: bool) -> void:
	var cfg := ConfigFile.new()
	cfg.load(DISABLED_CONFIG)
	if disabled:
		cfg.set_value("disabled", script_path, true)
	else:
		cfg.set_value("disabled", script_path, false)
	DirAccess.make_dir_recursive_absolute(DISABLED_CONFIG.get_base_dir())
	cfg.save(DISABLED_CONFIG)


static func _collect_scripts(dir_path: String, out: Dictionary) -> void:
	var d := DirAccess.open(dir_path)
	if d == null:
		return
	d.list_dir_begin()
	var name := d.get_next()
	while name != "":
		var full := dir_path.path_join(name)
		if d.current_is_dir():
			if not name.begins_with("."):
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


## Tell the panel (when present) which suites exist and which loaded.
static func _announce(found: Dictionary, loaded: Array, disabled: Dictionary, server: Node) -> void:
	var bus := server.get_node_or_null(NodePath("/root/GodotMCPPanelBus")) if server != null else null
	if bus == null:
		return
	var suites := []
	for path in found.keys():
		var state := "loaded"
		if disabled.has(path):
			state = "disabled"
		elif not loaded.has(found[path]) and not loaded.has(path):
			state = "failed"
		var pack := "builtin"
		if path.begins_with("res://addons/") and path.contains("/mcp_extensions/"):
			pack = path.trim_prefix("res://addons/").get_slice("/", 0)
		elif path.begins_with("res://mcp_extensions/"):
			pack = "project"
		suites.append({"path": path, "class": found[path], "state": state, "pack": pack})
	bus.call("emit_signal", "extensions_status", suites)
