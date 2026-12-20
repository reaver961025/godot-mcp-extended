@tool
extends VBoxContainer
## Historial tab: the MCP file journal with undo/redo. One entry per
## file-changing agent call; the cursor marks what undo will roll back.

var bus: Node = null
var _list: Tree
var _details: RichTextLabel
var history: Node = null


func _ready() -> void:
	var toolbar := HBoxContainer.new()
	var undo_btn := Button.new()
	undo_btn.text = "← Deshacer"
	undo_btn.pressed.connect(func(): _step("undo"))
	toolbar.add_child(undo_btn)
	var redo_btn := Button.new()
	redo_btn.text = "Rehacer →"
	redo_btn.pressed.connect(func(): _step("redo"))
	toolbar.add_child(redo_btn)
	var editor_undo := Button.new()
	editor_undo.text = "Editor: undo (Ctrl+Z)"
	editor_undo.tooltip_text = "Undoes the last undoable editor action (node edits made through the MCP)."
	editor_undo.pressed.connect(func():
		var ur: EditorUndoRedoManager = _editor_undo()
		if ur != null:
			ur.undo(EditorInterface.get_edited_scene_root())
		_refresh())
	toolbar.add_child(editor_undo)
	var editor_redo := Button.new()
	editor_redo.text = "Editor: redo"
	editor_redo.pressed.connect(func():
		var ur: EditorUndoRedoManager = _editor_undo()
		if ur != null:
			ur.redo(EditorInterface.get_edited_scene_root())
		_refresh())
	toolbar.add_child(editor_redo)
	var clear_btn := Button.new()
	clear_btn.text = "Vaciar journal"
	clear_btn.pressed.connect(func():
		if history != null:
			history.call("clear")
		_refresh())
	toolbar.add_child(clear_btn)
	toolbar.add_child(HBoxContainer.new())
	add_child(toolbar)

	_list = Tree.new()
	_list.hide_root = true  # flat table: rows render as top level
	_list.columns = 4
	_list.set_column_title(0, "Cuando")
	_list.set_column_title(1, "Tool")
	_list.set_column_title(2, "Archivos")
	_list.set_column_title(3, "Estado")
	_list.set_column_titles_visible(true)
	_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_list.item_selected.connect(_on_selected)
	add_child(_list)
	_list.create_item()

	_details = RichTextLabel.new()
	_details.custom_minimum_size = Vector2(0, 120)
	add_child(_details)

	history = _find_history()
	if bus != null:
		bus.history_changed.connect(_refresh)
	_refresh()


func _find_history() -> Node:
	var panel := get_node_or_null("/root/GodotMCPPanelBus")
	if panel != null and panel.has_meta("mcp_server"):
		var server: Node = panel.get_meta("mcp_server")
		if server != null:
			return server.get_node_or_null(NodePath("MCPHistory"))
	return null


func _editor_undo() -> EditorUndoRedoManager:
	# The EditorUndoRedoManager belongs to the plugin; reach it through the
	# server's editor_undo_redo field (an EditorUndoRedoManager exposes
	# undo/redo over the global history by default).
	var panel := get_node_or_null("/root/GodotMCPPanelBus")
	if panel != null and panel.has_meta("mcp_server"):
		var server: Node = panel.get_meta("mcp_server")
		if server != null and server.get("editor_undo_redo") != null:
			return server.get("editor_undo_redo")
	return null


func _step(action: String) -> void:
	if history == null:
		return
	var result: Dictionary = history.call(action)
	if bus != null:
		if bool(result.get("success", false)):
			bus.log("[panel] %s -> %s" % [action, String(result.get("method", ""))])
	_refresh()


func _refresh() -> void:
	if history == null:
		history = _find_history()
	_list.clear()
	_list.create_item()
	var root := _list.get_root()
	if history == null:
		return
	var entries: Array = history.call("list_steps")
	for e in entries:
		var item := root.create_child()
		item.set_text(0, String(e.get("ts", "")))
		item.set_text(1, String(e.get("method", "")))
		var files: Array = e.get("files", [])
		item.set_text(2, "%d archivo(s)" % files.size())
		var state := "activo" if not bool(e.get("undone", false)) else "deshecho"
		item.set_text(3, state)
		item.set_metadata(0, e)


func _on_selected() -> void:
	var item := _list.get_selected()
	if item == null:
		return
	var e: Dictionary = item.get_metadata(0)
	var files: Array = e.get("files", [])
	var out := "[b]%s[/b]\n%s\n\n" % [String(e.get("method", "")), String(e.get("ts", ""))]
	for f in files:
		out += "• %s\n" % String(f)
	_details.text = out
