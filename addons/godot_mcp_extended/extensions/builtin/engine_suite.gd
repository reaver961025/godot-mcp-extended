@tool
class_name MCPEngineSuite
extends MCPExtension
## Engine tools: version/detection info and one-command project export.
## All tools live in the "engine" on-demand group.


const GROUP := "engine"
const GROUP_DESC := "Engine tools: version info, detection and project export"
const GROUP_KW := ["engine", "godot", "version", "export", "templates", "build", "binary"]


func register(registry: MCPToolRegistry, _server: Node) -> void:
	var g := func(desc: String) -> MCPToolOptions:
		return MCPToolOptions.new().with_description(desc).with_group(GROUP, GROUP_DESC, GROUP_KW)

	registry.add("engine.info", _info, g.call("Engine version, features, executable path and project paths.").mark_read_only()
		.with_schema({"type": "object", "properties": {}}))
	registry.add("engine.export", _export, g.call("Export the project with an export preset (runs in the editor process; needs export templates installed).")
		.with_schema({"type": "object", "properties": {
			"preset": {"type": "string", "description": "Preset name from export_presets.cfg (default: the first one)"},
			"output_path": {"type": "string", "description": "Where to write the exported file (empty = editor default)"},
			"debug": {"type": "boolean", "default": true}},
			"required": ["preset"]}))
	registry.add("engine.presets", _presets, g.call("List export presets: names, platforms, targets and script export mode from export_presets.cfg (same data as project.read_export_presets plus script_export_mode).").mark_read_only()
		.with_schema({"type": "object", "properties": {}}))
	# project.read_export_presets returned the same file with fewer fields;
	# it now answers as an alias of engine.presets.
	registry.add_alias("project.read_export_presets", "engine.presets")


func _info(_params: Dictionary) -> Dictionary:
	var v := Engine.get_version_info()
	return MCPDataUtil.ok({
		"version": "%s.%s.%s %s" % [v.get("major", ""), v.get("minor", ""), v.get("patch", ""), v.get("status", "")],
		"version_string": v.get("string", ""),
		"build": v.get("build", ""),
		"hash": v.get("hash", ""),
		"features": Engine.get_architecture_name(),
		"engine_features": v.get("features", []),
		"executable": OS.get_executable_path(),
		"is_editor": Engine.is_editor_hint(),
		"project_path": ProjectSettings.globalize_path("res://"),
		"user_path": ProjectSettings.globalize_path("user://"),
		"command_line": OS.get_cmdline_args(),
	})


func _export(params: Dictionary) -> Dictionary:
	var preset := String(params.get("preset", ""))
	if preset.is_empty():
		return MCPDataUtil.err("INVALID_PARAMS", "preset is required (see engine.presets)")
	var found := false
	for p in _parse_presets():
		if String(p.get("name", "")) == preset:
			found = true
			break
	if not found:
		return MCPDataUtil.err("NOT_FOUND", "no such export preset: %s (see engine.presets)" % preset)
	var debug := bool(params.get("debug", true))
	var output_path := String(params.get("output_path", ""))
	var args := ["--headless", "--path", ProjectSettings.globalize_path("res://"),
		"--export-debug" if debug else "--export-release", preset]
	if not output_path.is_empty():
		args.append(ProjectSettings.globalize_path(output_path))
	var pid := OS.create_process(OS.get_executable_path(), args)
	if pid < 0:
		return MCPDataUtil.err("EXPORT_FAILED", "failed to start the export process")
	return MCPDataUtil.ok({
		"preset": preset, "debug": debug, "pid": pid,
		"output_path": output_path,
		"command": "%s %s" % [OS.get_executable_path(), " ".join(args)],
		"note": "export runs in a separate headless process; needs export templates installed",
	})


func _parse_presets() -> Array:
	var path := "res://export_presets.cfg"
	if not FileAccess.file_exists(path):
		return []
	var cfg := ConfigFile.new()
	if cfg.load(path) != OK:
		return []
	var presets: Array = []
	var i := 0
	while cfg.has_section("preset." + str(i)):
		var section := "preset." + str(i)
		presets.append({
			"name": cfg.get_value(section, "name", ""),
			"platform": cfg.get_value(section, "platform", ""),
			"export_path": cfg.get_value(section, "export_path", ""),
			"script_export_mode": cfg.get_value(section, "script_export_mode", 0),
		})
		i += 1
	return presets


func _presets(_params: Dictionary) -> Dictionary:
	var presets := _parse_presets()
	if presets.is_empty():
		return MCPDataUtil.err("NOT_FOUND", "no export_presets.cfg in the project root (or no presets in it)")
	return MCPDataUtil.ok({"presets": presets, "count": presets.size()})
