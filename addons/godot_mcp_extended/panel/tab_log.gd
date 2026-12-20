@tool
extends VBoxContainer
## Log tab: the persistent command log. Every entry the bus emits is kept in
## memory (bounded) with optional file export under user://godot_mcp/logs.

const LOG_LIMIT := 2000
const LOG_DIR := "user://godot_mcp/logs"

var bus: Node = null
var _filter: LineEdit
var _list: RichTextLabel
var _lines: PackedStringArray = []


func _ready() -> void:
        var toolbar := HBoxContainer.new()
        var filter_label := Label.new()
        filter_label.text = "Filtro:"
        toolbar.add_child(filter_label)
        _filter = LineEdit.new()
        _filter.placeholder_text = "contiene (tool, error, texto libre)"
        _filter.size_flags_horizontal = Control.SIZE_EXPAND_FILL
        _filter.text_changed.connect(func(_t: String): _redraw())
        toolbar.add_child(_filter)
        var export_btn := Button.new()
        export_btn.text = "Exportar"
        export_btn.pressed.connect(_export)
        toolbar.add_child(export_btn)
        var clear_btn := Button.new()
        clear_btn.text = "Limpiar"
        clear_btn.pressed.connect(func(): _lines.clear(); _redraw())
        toolbar.add_child(clear_btn)
        add_child(toolbar)

        _list = RichTextLabel.new()
        _list.scroll_following = true
        _list.size_flags_vertical = Control.SIZE_EXPAND_FILL
        _list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
        add_child(_list)

        if bus != null:
                bus.log_entry.connect(_on_entry)
                bus.command_finished.connect(_on_call)


func _on_entry(text: String) -> void:
        _append("[%s] %s" % [Time.get_datetime_string_from_system(true), text])


func _on_call(method: String, ok: bool, ms: int, err: String) -> void:
        var status := "OK" if ok else "ERROR " + err
        _append("[%s] %-28s %5d ms  %s" % [Time.get_datetime_string_from_system(true), method, ms, status])


func _append(line: String) -> void:
        _lines.append(line)
        while _lines.size() > LOG_LIMIT:
                _lines.remove_at(0)
        _redraw()


func _redraw() -> void:
        var needle := _filter.text.strip_edges().to_lower()
        var out := PackedStringArray()
        for line in _lines:
                if needle == "" or line.to_lower().contains(needle):
                        out.append(line)
        _list.clear()
        _list.append_text("\n".join(out))


func _export() -> void:
        DirAccess.make_dir_recursive_absolute(LOG_DIR)
        var stamp := Time.get_datetime_string_from_system(true).replace(":", "").replace("-", "").replace(" ", "_").replace(".", "")
        var path := "%s/session_%s.log" % [LOG_DIR, stamp]
        var f := FileAccess.open(path, FileAccess.WRITE)
        if f != null:
                f.store_string("\n".join(_lines))
                f.close()
        if bus != null:
                bus.log("log exported: " + path)
