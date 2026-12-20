@tool
extends VBoxContainer
## Runtime tab: play/stop/pause controls (editor native) plus the runtime
## hub status pushed live by the Go server (game pid, project, connection
## state) and the last runtime_* calls.

var bus: Node = null
var _status: RichTextLabel
var _feed: Tree


func _ready() -> void:
	var toolbar := HBoxContainer.new()
	var run_btn := Button.new()
	run_btn.text = "▶ Jugar"
	run_btn.pressed.connect(func(): EditorInterface.play_main_scene())
	toolbar.add_child(run_btn)
	var run_here := Button.new()
	run_here.text = "▶▶ Escena actual"
	run_here.pressed.connect(func():
		var root := EditorInterface.get_edited_scene_root()
		if root != null:
			EditorInterface.play_custom_scene(root.scene_file_path))
	toolbar.add_child(run_here)
	var stop_btn := Button.new()
	stop_btn.text = "■ Parar"
	stop_btn.pressed.connect(func(): EditorInterface.stop_playing_scene())
	toolbar.add_child(stop_btn)
	toolbar.add_child(HBoxContainer.new())
	add_child(toolbar)

	_status = RichTextLabel.new()
	_status.text = "[i]Esperando estado del runtime hub…[/i]"
	_status.custom_minimum_size = Vector2(0, 90)
	add_child(_status)

	var feed_label := Label.new()
	feed_label.text = "Llamadas runtime_* recientes"
	add_child(feed_label)
	_feed = Tree.new()
	_feed.hide_root = true  # flat table: rows render as top level
	_feed.columns = 3
	_feed.set_column_title(0, "Hora")
	_feed.set_column_title(1, "Tool")
	_feed.set_column_title(2, "Estado")
	_feed.set_column_titles_visible(true)
	_feed.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(_feed)
	_feed.create_item()

	if bus != null:
		bus.runtime_status.connect(_on_runtime)
		bus.command_finished.connect(_on_call)


func _on_runtime(status: Dictionary) -> void:
	var connected := bool(status.get("connected", false))
	var pid := str(status.get("pid", "?"))
	var project := String(status.get("project_path", ""))
	_status.text = "[b]Runtime hub[/b]\n[color=#%s]●[/color] %s   pid: %s\nproyecto: %s" % [
		"41d151" if connected else "c05050",
		"juego conectado" if connected else "sin juego",
		pid,
		project,
	]


func _on_call(method: String, ok: bool, _ms: int, _err: String) -> void:
	if not method.begins_with("runtime_"):
		return
	var root := _feed.get_root()
	if root == null:
		root = _feed.create_item()
	var item := root.create_child()
	item.set_text(0, Time.get_datetime_string_from_system(true))
	item.set_text(1, method)
	item.set_text(2, "OK" if ok else "ERROR " + _err)
	if root.get_children().size() > 100:
		root.remove_child(root.get_first_child())
