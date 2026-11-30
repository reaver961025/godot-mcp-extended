@tool
class_name MCPShaderSuite
extends MCPExtension
## Shader text tools: list, read, write, create from templates, validate
## structure and extract uniforms. All tools live in the "shader" group.


const GROUP := "shader"
const GROUP_DESC := "Shader tools: .gdshader CRUD, templates, validation and uniform extraction"
const GROUP_KW := ["shader", "gdshader", "shaderinc", "fragment", "vertex", "light", "uniform", "spatial", "canvas_item"]

const TEMPLATES := {
	"canvas_item": """shader_type canvas_item;

uniform vec4 albedo : source_color = vec4(1.0);

void fragment() {
	COLOR = albedo;
}
""",
	"spatial": """shader_type spatial;

uniform vec4 albedo : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform float roughness : hint_range(0.0, 1.0) = 0.5;

void fragment() {
	ALBEDO = albedo.rgb;
	ROUGHNESS = roughness;
}
""",
	"particles": """shader_type particles;

void start() {
	COLOR = vec4(1.0);
}
""",
	"sky": """shader_type sky;

void sky() {
	SKY = vec3(0.0);
}
""",
	"fog": """shader_type fog;

void fog() {
}
""",
}


func register(registry: MCPToolRegistry, _server: Node) -> void:
	var g := func(desc: String) -> MCPToolOptions:
		return MCPToolOptions.new().with_description(desc).with_group(GROUP, GROUP_DESC, GROUP_KW)

	registry.add("shader.list", _list, g.call("List shader files (.gdshader, .gdshaderinc) with their shader_type.").mark_read_only()
		.with_schema({"type": "object", "properties": {"dir": {"type": "string", "default": "res://"}}}))
	registry.add("shader.read", _read, g.call("Read a shader file (or one of its include files).").mark_read_only()
		.with_schema({"type": "object", "properties": {"path": {"type": "string"}}, "required": ["path"]}))
	registry.add("shader.write", _write, g.call("Write a shader file's code (overwrites; validate first with shader.validate).")
		.with_schema({"type": "object", "properties": {
			"path": {"type": "string"}, "code": {"type": "string"}},
			"required": ["path", "code"]}))
	registry.add("shader.create", _create, g.call("Create a shader file from a template: canvas_item | spatial | particles | sky | fog, or custom code.")
		.with_schema({"type": "object", "properties": {
			"path": {"type": "string"}, "template": {"type": "string", "default": "canvas_item"},
			"code": {"type": "string", "description": "Custom code (overrides the template)."}},
			"required": ["path"]}))
	registry.add("shader.include_create", _include_create, g.call("Create a .gdshaderinc include file.")
		.with_schema({"type": "object", "properties": {
			"path": {"type": "string"}, "code": {"type": "string", "default": "// shared helpers\n"}},
			"required": ["path"]}))
	registry.add("shader.validate", _validate, g.call("Validate shader code: shader_type, function structure, balanced braces and uniform declarations. Does not compile the GPU code.")
		.mark_read_only()
		.with_schema({"type": "object", "properties": {
			"path": {"type": "string"}, "code": {"type": "string", "description": "Inline code (overrides path)."}}}))
	registry.add("shader.params", _params, g.call("Extract uniforms from a shader: name, type, hint, default value; plus render modes.")
		.mark_read_only()
		.with_schema({"type": "object", "properties": {"path": {"type": "string"}}, "required": ["path"]}))


func _read_text(path: String) -> String:
	var f := FileAccess.open(path, FileAccess.READ)
	return f.get_as_text() if f != null else ""


func _list(params: Dictionary) -> Dictionary:
	var files: Array = []
	MCPDataUtil.walk_files(String(params.get("dir", "res://")), [".gdshader", ".gdshaderinc"], files, 200)
	var out: Array = []
	for p in files:
		out.append({"path": p, "shader_type": _shader_type_of(_read_text(p)), "include": p.ends_with(".gdshaderinc")})
	return MCPDataUtil.ok({"shaders": out, "count": out.size()})


func _shader_type_of(code: String) -> String:
	for line in code.split("\n"):
		var l := line.strip_edges()
		if l.begins_with("shader_type"):
			return l.get_slice(" ", 1).trim_suffix(";")
	return ""


func _read(params: Dictionary) -> Dictionary:
	var path := String(params.get("path", ""))
	if not FileAccess.file_exists(path):
		return MCPDataUtil.err("NOT_FOUND", "shader not found: %s" % path)
	return MCPDataUtil.ok({"path": path, "code": _read_text(path), "shader_type": _shader_type_of(_read_text(path))})


func _write(params: Dictionary) -> Dictionary:
	var path := String(params.get("path", ""))
	if not (path.ends_with(".gdshader") or path.ends_with(".gdshaderinc")):
		return MCPDataUtil.err("INVALID_PATH", "path must be .gdshader or .gdshaderinc")
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return MCPDataUtil.err("WRITE_FAILED", "cannot write: %s" % path)
	f.store_string(String(params.get("code", "")))
	f.close()
	return MCPDataUtil.ok({"path": path, "bytes": String(params.get("code", "")).length()})


func _create(params: Dictionary) -> Dictionary:
	var path := String(params.get("path", ""))
	if not path.ends_with(".gdshader"):
		return MCPDataUtil.err("INVALID_PATH", "path must be .gdshader")
	if FileAccess.file_exists(path):
		return MCPDataUtil.err("ALREADY_EXISTS", "file already exists: %s" % path)
	var code := String(params.get("code", ""))
	if code.is_empty():
		var tpl := String(params.get("template", "canvas_item"))
		if not TEMPLATES.has(tpl):
			return MCPDataUtil.err("INVALID_PARAMS", "unknown template (use %s)" % ", ".join(TEMPLATES.keys()))
		code = TEMPLATES[tpl]
	return _write({"path": path, "code": code})


func _include_create(params: Dictionary) -> Dictionary:
	var path := String(params.get("path", ""))
	if not path.ends_with(".gdshaderinc"):
		return MCPDataUtil.err("INVALID_PATH", "path must be .gdshaderinc")
	if FileAccess.file_exists(path):
		return MCPDataUtil.err("ALREADY_EXISTS", "file already exists: %s" % path)
	return _write({"path": path, "code": String(params.get("code", "// shared helpers\n"))})


func _validate(params: Dictionary) -> Dictionary:
	var code := String(params.get("code", ""))
	if code.is_empty():
		var path := String(params.get("path", ""))
		if not FileAccess.file_exists(path):
			return MCPDataUtil.err("NOT_FOUND", "no code and no such shader: %s" % path)
		code = _read_text(path)
	var problems: Array = []
	var warnings: Array = []
	if not code.contains("shader_type"):
		problems.append("missing `shader_type` declaration (first line)")
	var open_braces := 0
	var in_comment := false
	var has_function := false
	for line in code.split("\n"):
		var l := line.strip_edges()
		if in_comment:
			if "*/" in l:
				in_comment = false
			continue
		if l.begins_with("/*"):
			in_comment = true
			continue
		if l.begins_with("//"):
			continue
		if l.begins_with("void "):
			has_function = true
			if not l.contains("("):
				problems.append("function without parameters: %s" % l.get_slice(" ", 1))
		open_braces += l.count("{") - l.count("}")
		if open_braces < 0:
			problems.append("unbalanced `}` before end of file")
			break
	if open_braces != 0:
		problems.append("unbalanced braces (difference %d at EOF)" % open_braces)
	if not has_function and not code.ends_with(".gdshaderinc"):
		warnings.append("no `void` function found (e.g. void fragment())")
	var uniforms := _parse_uniforms(code)
	return {
		"success": problems.is_empty(),
		"valid": problems.is_empty(),
		"problems": problems,
		"warnings": warnings,
		"shader_type": _shader_type_of(code),
		"uniforms": uniforms,
		"note": "structural validation; use the editor log for full compiler diagnostics",
	}


func _parse_uniforms(code: String) -> Array:
	var out: Array = []
	for line in code.split("\n"):
		var l := line.strip_edges()
		if not l.begins_with("uniform "):
			continue
		var body := l.trim_prefix("uniform ").trim_suffix(";")
		var parts := body.split(" ")
		if parts.size() < 2:
			continue
		var entry := {"type": parts[0], "name": parts[1]}
		var hint_idx := body.find(":")
		if hint_idx >= 0:
			entry["hint"] = body.substr(hint_idx + 1).strip_edges()
		var eq := body.find("=")
		if eq >= 0:
			entry["default"] = body.substr(eq + 1).strip_edges()
		out.append(entry)
	return out


func _params(params: Dictionary) -> Dictionary:
	var path := String(params.get("path", ""))
	if not FileAccess.file_exists(path):
		return MCPDataUtil.err("NOT_FOUND", "shader not found: %s" % path)
	var code := _read_text(path)
	var modes: Array = []
	for line in code.split("\n"):
		var l := line.strip_edges()
		if l.begins_with("render_mode"):
			modes = l.trim_prefix("render_mode").trim_suffix(";").split(",")
	return MCPDataUtil.ok({"path": path, "shader_type": _shader_type_of(code),
		"uniforms": _parse_uniforms(code), "render_modes": modes})
