@tool
class_name MCPDiffSuite
extends MCPExtension
## Diff tools: compare scenes, resources, text files and the open scene.
## All tools live in the "diff" on-demand group.


const GROUP := "diff"
const GROUP_DESC := "Diff tools: compare scenes, resources and text files"
const GROUP_KW := ["diff", "compare", "changes", "delta", "version", "scene", "resource", "text"]


func register(registry: MCPToolRegistry, _server: Node) -> void:
	var g := func(desc: String) -> MCPToolOptions:
		return MCPToolOptions.new().with_description(desc).with_group(GROUP, GROUP_DESC, GROUP_KW)

	registry.add("diff.scenes", _diff_files, g.call("Diff two .tscn scene files: added/removed nodes and changed properties.").mark_read_only()
		.with_schema({"type": "object", "properties": {
			"from": {"type": "string"}, "to": {"type": "string"}},
			"required": ["from", "to"]}))
	registry.add("diff.resources", _diff_resources, g.call("Diff two .tres resource files: added/removed/changed storage properties.").mark_read_only()
		.with_schema({"type": "object", "properties": {
			"from": {"type": "string"}, "to": {"type": "string"}},
			"required": ["from", "to"]}))
	registry.add("diff.scene_live", _scene_live, g.call("Diff the open editor scene against its last saved file: unsaved node and property changes.").mark_read_only()
		.with_schema({"type": "object", "properties": {}}))
	registry.add("diff.text", _diff_text, g.call("Diff two text files line by line (unified-style summary of changes).").mark_read_only()
		.with_schema({"type": "object", "properties": {
			"from": {"type": "string"}, "to": {"type": "string"}},
			"required": ["from", "to"]}))


func _read_text(path: String) -> String:
	if not FileAccess.file_exists(path):
		return ""
	var f := FileAccess.open(path, FileAccess.READ)
	var text := f.get_as_text() if f != null else ""
	if f != null:
		f.close()
	return text


func _node_map(packed: PackedScene) -> Dictionary:
	var out := {}
	if packed == null:
		return out
	var root := packed.instantiate()
	if root == null:
		return out
	var stack: Array = [{"node": root, "path": root.name}]
	while not stack.is_empty():
		var item: Dictionary = stack.pop_back()
		var n: Node = item["node"]
		var path := String(item["path"])
		var props := {}
		for p in n.get_property_list():
			var name := String(p.get("name", ""))
			var usage := int(p.get("usage", 0))
			if name.begins_with("_") or not (usage & PropertyUsageFlags.PROPERTY_USAGE_STORAGE) \
					or usage & PropertyUsageFlags.PROPERTY_USAGE_CATEGORY:
				continue
			var v = n.get(name)
			if typeof(v) != TYPE_OBJECT and typeof(v) != TYPE_CALLABLE and typeof(v) != TYPE_SIGNAL:
				props[name] = str(v)
		out[path] = {"class": n.get_class(), "props": props}
		for c in n.get_children():
			stack.push_back({"node": c, "path": path + "/" + String(c.name)})
	root.queue_free()
	return out


func _diff_files(params: Dictionary) -> Dictionary:
	var from_path := String(params.get("from", ""))
	var to_path := String(params.get("to", ""))
	if not FileAccess.file_exists(from_path) or not FileAccess.file_exists(to_path):
		return MCPDataUtil.err("NOT_FOUND", "both files must exist")
	var a := _node_map(load(from_path) as PackedScene)
	var b := _node_map(load(to_path) as PackedScene)
	var added: Array = []
	var removed: Array = []
	var changed: Array = []
	for path in b:
		if not a.has(path):
			added.append(path)
	for path in a:
		if not b.has(path):
			removed.append(path)
		else:
			var props_a: Dictionary = a[path]["props"]
			var props_b: Dictionary = b[path]["props"]
			var diff := {}
			for p in props_b:
				if not props_a.has(p) or props_a[p] != props_b[p]:
					diff[p] = {"from": props_a.get(p, null), "to": props_b[p]}
			for p in props_a:
				if not props_b.has(p):
					diff[p] = {"from": props_a[p], "to": null}
			if not diff.is_empty():
				changed.append({"path": path, "properties": diff})
	return MCPDataUtil.ok({"from": from_path, "to": to_path,
		"added_nodes": added, "removed_nodes": removed, "changed_nodes": changed,
		"summary": {"added": added.size(), "removed": removed.size(), "changed": changed.size()}})


func _resource_props(path: String) -> Dictionary:
	var res = MCPDataUtil.load_resource(path)
	if not (res is Resource):
		return {}
	return MCPDataUtil.serializable(res)


func _diff_resources(params: Dictionary) -> Dictionary:
	var from_path := String(params.get("from", ""))
	var to_path := String(params.get("to", ""))
	if not ResourceLoader.exists(from_path) or not ResourceLoader.exists(to_path):
		return MCPDataUtil.err("NOT_FOUND", "both resources must exist")
	var a := _resource_props(from_path)
	var b := _resource_props(to_path)
	if a.is_empty() or b.is_empty():
		return MCPDataUtil.err("INVALID_RESOURCE", "failed to load both resources")
	var changed := {}
	var added: Array = []
	var removed: Array = []
	for k in b:
		if not a.has(k):
			added.append(k)
		elif str(a[k]) != str(b[k]):
			changed[k] = {"from": a[k], "to": b[k]}
	for k in a:
		if not b.has(k):
			removed.append(k)
	return MCPDataUtil.ok({"from": from_path, "to": to_path,
		"properties": {"changed": changed, "added": added, "removed": removed}})


func _scene_live(_params: Dictionary) -> Dictionary:
	var root := EditorInterface.get_edited_scene_root()
	if root == null:
		return MCPDataUtil.err("NO_SCENE", "no scene is open in the editor")
	if root.scene_file_path.is_empty():
		return MCPDataUtil.err("NO_SCENE", "the open scene has never been saved")
	if not FileAccess.file_exists(root.scene_file_path):
		return MCPDataUtil.err("NOT_FOUND", "saved file missing: %s" % root.scene_file_path)
	var packed := load(root.scene_file_path) as PackedScene
	var live := _live_map(root)
	var saved := _node_map(packed)
	var added: Array = []
	var removed: Array = []
	var changed: Array = []
	for path in live:
		if not saved.has(path):
			added.append(path)
	for path in saved:
		if not live.has(path):
			removed.append(path)
		else:
			var diff := {}
			for p in saved[path]["props"]:
				if not live[path]["props"].has(p) or str(saved[path]["props"][p]) != str(live[path]["props"].get(p, "")):
					diff[p] = {"from": saved[path]["props"][p], "to": live[path]["props"].get(p, null)}
			for p in live[path]["props"]:
				if not saved[path]["props"].has(p):
					diff[p] = {"from": null, "to": live[path]["props"][p]}
			if not diff.is_empty():
				changed.append({"path": path, "properties": diff})
	return MCPDataUtil.ok({"scene": root.scene_file_path, "live_vs_saved": {
		"added_nodes": added, "removed_nodes": removed, "changed_nodes": changed,
		"summary": {"added": added.size(), "removed": removed.size(), "changed": changed.size()}}})


func _live_map(root: Node) -> Dictionary:
	var out := {}
	var stack: Array = [{"node": root, "path": String(root.name)}]
	while not stack.is_empty():
		var item: Dictionary = stack.pop_back()
		var n: Node = item["node"]
		var path := String(item["path"])
		var props := {}
		for p in n.get_property_list():
			var name := String(p.get("name", ""))
			var usage := int(p.get("usage", 0))
			if name.begins_with("_") or not (usage & PropertyUsageFlags.PROPERTY_USAGE_STORAGE) \
					or usage & PropertyUsageFlags.PROPERTY_USAGE_CATEGORY:
				continue
			var v = n.get(name)
			if typeof(v) != TYPE_OBJECT and typeof(v) != TYPE_CALLABLE and typeof(v) != TYPE_SIGNAL:
				props[name] = str(v)
		out[path] = {"class": n.get_class(), "props": props}
		for c in n.get_children():
			stack.push_back({"node": c, "path": path + "/" + String(c.name)})
	return out


func _diff_text(params: Dictionary) -> Dictionary:
	var from_path := String(params.get("from", ""))
	var to_path := String(params.get("to", ""))
	if not FileAccess.file_exists(from_path) or not FileAccess.file_exists(to_path):
		return MCPDataUtil.err("NOT_FOUND", "both files must exist")
	var a := _read_text(from_path).split("\n")
	var b := _read_text(to_path).split("\n")
	var changes: Array = []
	var ai := 0
	var bi := 0
	while ai < a.size() or bi < b.size():
		if ai < a.size() and bi < b.size() and a[ai] == b[bi]:
			ai += 1
			bi += 1
			continue
		# Collect the hunk of consecutive differing lines.
		var hunk_a: Array = []
		var hunk_b: Array = []
		while ai < a.size() and bi < b.size() and a[ai] != b[bi]:
			hunk_a.append(a[ai])
			hunk_b.append(b[bi])
			ai += 1
			bi += 1
		if hunk_a.is_empty() and ai < a.size():
			while bi >= b.size() and ai < a.size():
				hunk_a.append(a[ai])
				ai += 1
		if hunk_b.is_empty() and bi < b.size():
			while ai >= a.size() and bi < b.size():
				hunk_b.append(b[bi])
				bi += 1
		if hunk_a.is_empty() and hunk_b.is_empty():
			break
		changes.append({"from": hunk_a, "to": hunk_b})
	return MCPDataUtil.ok({"from": from_path, "to": to_path, "changes": changes,
		"count": changes.size(),
		"summary": {"changed_hunks": changes.size(),
			"lines_from": a.size(), "lines_to": b.size()}})
