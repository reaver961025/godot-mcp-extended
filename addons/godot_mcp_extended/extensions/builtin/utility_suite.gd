@tool
class_name MCPUtilitySuite
extends MCPExtension
## Utility tools: textures, styleboxes, signal catalog, .gdextension and
## C# project files. All tools live in the "utility" on-demand group.


const GROUP := "utility"
const GROUP_DESC := "Utility tools: textures, atlases, styleboxes, signal catalog, gdextension and C# projects"
const GROUP_KW := ["utility", "texture", "atlas", "stylebox", "signals", "gdextension", "csproj", "csharp"]


func register(registry: MCPToolRegistry, _server: Node) -> void:
	var g := func(desc: String) -> MCPToolOptions:
		return MCPToolOptions.new().with_description(desc).with_group(GROUP, GROUP_DESC, GROUP_KW)

	registry.add("utility.texture_list", _texture_list, g.call("List texture files (png, jpg, webp, svg, tga, bmp) with size.").mark_read_only()
		.with_schema({"type": "object", "properties": {"dir": {"type": "string", "default": "res://"}}}))
	registry.add("utility.texture_info", _texture_info, g.call("Read a texture or image: size, format, mipmaps and alpha.").mark_read_only()
		.with_schema({"type": "object", "properties": {"path": {"type": "string"}}, "required": ["path"]}))
	registry.add("utility.atlas_create", _atlas_create, g.call("Create an AtlasTexture resource (.tres) over a texture file with a region {x,y,w,h}.")
		.with_schema({"type": "object", "properties": {
			"path": {"type": "string"}, "atlas": {"type": "string"},
			"region": {"type": "object", "description": "{x, y, w, h}"}},
			"required": ["path", "atlas", "region"]}))
	registry.add("utility.stylebox_read", _stylebox_read, g.call("Read a StyleBox resource (.tres): type and storage properties.").mark_read_only()
		.with_schema({"type": "object", "properties": {"path": {"type": "string"}}, "required": ["path"]}))
	registry.add("utility.signal_catalog", _signal_catalog, g.call("List every signal of a class (built-in or scripted) with its argument names and types.").mark_read_only()
		.with_schema({"type": "object", "properties": {
			"class_name": {"type": "string"}, "script": {"type": "string", "description": "Script path for custom signals (overrides class_name)"}},
			"required": ["class_name"]}))
	registry.add("utility.gdextension_read", _gdextension_read, g.call("Read a .gdextension file: configuration, entry libraries and compatibilities.").mark_read_only()
		.with_schema({"type": "object", "properties": {"path": {"type": "string"}}, "required": ["path"]}))
	registry.add("utility.csproj_list", _csproj_list, g.call("List .csproj files and the project's C# state.").mark_read_only()
		.with_schema({"type": "object", "properties": {}}))


func _texture_list(params: Dictionary) -> Dictionary:
	var files: Array = []
	MCPDataUtil.walk_files(String(params.get("dir", "res://")),
		[".png", ".jpg", ".jpeg", ".webp", ".svg", ".tga", ".bmp"], files, 300)
	var out: Array = []
	for p in files:
		var tex = MCPDataUtil.load_resource(p)
		if tex != null and tex is Texture2D:
			out.append({"path": p, "width": tex.get_width(), "height": tex.get_height()})
	return MCPDataUtil.ok({"textures": out, "count": out.size()})


func _texture_info(params: Dictionary) -> Dictionary:
	var path := String(params.get("path", ""))
	var res = MCPDataUtil.load_resource(path)
	var out := {"path": path}
	if res != null and res is Texture2D:
		out["class"] = res.get_class()
		out["width"] = res.get_width()
		out["height"] = res.get_height()
		var img := (res as Texture2D).get_image()
		if img != null:
			out["format"] = img.get_format_name(img.get_format())
			out["has_alpha"] = img.detect_alpha()
			out["mipmaps"] = img.has_mipmaps()
		return MCPDataUtil.ok(out)
	if FileAccess.file_exists(path):
		var img2 := Image.load_from_file(ProjectSettings.globalize_path(path))
		if img2 != null:
			out["class"] = "Image (not imported)"
			out["width"] = img2.get_width()
			out["height"] = img2.get_height()
			out["format"] = img2.get_format_name(img2.get_format())
			return MCPDataUtil.ok(out)
	return MCPDataUtil.err("NOT_FOUND", "texture not found: %s" % path)


func _atlas_create(params: Dictionary) -> Dictionary:
	var path := String(params.get("path", ""))
	if not MCPDataUtil.valid_res_path(path):
		return MCPDataUtil.err("INVALID_PATH", "path must be res:// .tres")
	if FileAccess.file_exists(path):
		return MCPDataUtil.err("ALREADY_EXISTS", "file already exists: %s" % path)
	var atlas_path := String(params.get("atlas", ""))
	if not FileAccess.file_exists(atlas_path):
		return MCPDataUtil.err("NOT_FOUND", "atlas texture not found: %s" % atlas_path)
	var atlas_tex := load(atlas_path)
	if not (atlas_tex is Texture2D):
		return MCPDataUtil.err("INVALID_RESOURCE", "not a texture: %s" % atlas_path)
	var r: Dictionary = params.get("region", {})
	var atlas := AtlasTexture.new()
	atlas.atlas = atlas_tex
	atlas.region = Rect2(float(r.get("x", 0)), float(r.get("y", 0)),
		float(r.get("w", 0)), float(r.get("h", 0)))
	var e := ResourceSaver.save(atlas, path)
	if e != OK:
		return MCPDataUtil.err("SAVE_FAILED", "save failed (code %d)" % e)
	return MCPDataUtil.ok({"path": path, "atlas": atlas_path,
		"region": {"x": atlas.region.position.x, "y": atlas.region.position.y,
			"w": atlas.region.size.x, "h": atlas.region.size.y}})


func _stylebox_read(params: Dictionary) -> Dictionary:
	var res = MCPDataUtil.load_resource(String(params.get("path", "")))
	if not (res is StyleBox):
		return MCPDataUtil.err("NOT_FOUND", "StyleBox not found")
	var box := res as StyleBox
	var out := {"path": String(params.get("path", "")), "class": box.get_class(),
		"properties": MCPDataUtil.serializable(box)}
	if box is StyleBoxFlat:
		out["corners"] = {"top_left": [box.corner_radius_top_left.x, box.corner_radius_top_left.y],
			"bottom_right": [box.corner_radius_bottom_right.x, box.corner_radius_bottom_right.y]}
	return MCPDataUtil.ok(out)


func _signal_catalog(params: Dictionary) -> Dictionary:
	var script_path := String(params.get("script", ""))
	var signals: Array = []
	if script_path != "":
		if not FileAccess.file_exists(script_path):
			return MCPDataUtil.err("NOT_FOUND", "script not found: %s" % script_path)
		var script := load(script_path) as GDScript
		if script == null:
			return MCPDataUtil.err("INVALID_RESOURCE", "not a script: %s" % script_path)
		for sig in script.get_script_signal_list():
			signals.append(_fmt_signal(sig, true))
		return MCPDataUtil.ok({"source": script_path, "signals": signals, "count": signals.size()})
	var cls := String(params.get("class_name", ""))
	if ClassDB.class_exists(cls):
		for sig in ClassDB.class_get_signal_list(cls):
			signals.append(_fmt_signal(sig, false))
		return MCPDataUtil.ok({"source": "ClassDB", "class": cls, "signals": signals, "count": signals.size()})
	return MCPDataUtil.err("UNKNOWN_CLASS", "unknown class: %s" % cls)


func _fmt_signal(sig: Dictionary, _scripted: bool) -> Dictionary:
	var args: Array = []
	for a in sig.get("args", []):
		args.append({"name": String(a.get("name", "")), "type": type_string(int(a.get("type", 0)))})
	return {"name": String(sig.get("name", "")), "args": args}


func _gdextension_read(params: Dictionary) -> Dictionary:
	var path := String(params.get("path", ""))
	if not FileAccess.file_exists(path):
		return MCPDataUtil.err("NOT_FOUND", "gdextension file not found: %s" % path)
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return MCPDataUtil.err("READ_FAILED", "cannot read: %s" % path)
	var text := f.get_as_text()
	f.close()
	var cfg := ConfigFile.new()
	var e := cfg.parse(text)
	if e != OK:
		return MCPDataUtil.err("PARSE_FAILED", "not a valid .gdextension file")
	var out := {"path": path, "configuration": {}, "libraries": [], "dependencies": cfg.get_value("dependencies", "size", 0)}
	for key in cfg.get_section_keys("configuration") if cfg.has_section("configuration") else []:
		out["configuration"][key] = cfg.get_value("configuration", key)
	if cfg.has_section("libraries"):
		for lib in cfg.get_section_keys("libraries"):
			out["libraries"].append({"platform": lib, "path": String(cfg.get_value("libraries", lib))})
	return MCPDataUtil.ok(out)


func _csproj_list(_params: Dictionary) -> Dictionary:
	var files: Array = []
	MCPDataUtil.walk_files("res://", [".csproj", ".sln"], files, 50)
	var out: Array = []
	for p in files:
		var f := FileAccess.open(p, FileAccess.READ)
		if f == null:
			continue
		var text := f.get_as_text()
		f.close()
		var entry := {"path": p}
		var m := text.find("<RootNamespace>")
		if m >= 0:
			var end := text.find("</RootNamespace>", m)
			if end > m:
				entry["root_namespace"] = text.substr(m + "<RootNamespace>".length(), end - m - "<RootNamespace>".length())
		out.append(entry)
	return MCPDataUtil.ok({"projects": out, "count": out.size(),
		"csharp_supported": ClassDB.class_exists("CSharpScript")})
