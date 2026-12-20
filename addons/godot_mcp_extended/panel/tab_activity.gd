@tool
extends VBoxContainer
## Actividad tab: the live agent feed (one row per tool call, newest at the
## bottom) plus a usage dashboard (top tools, error rate, average duration,
## per-hour activity bars). Data comes from the bus ring buffer, which
## merges editor-side dispatch with Go-side panel events (client names and
## the local file tools that never reach the editor).

const MAX_ROWS := 400

var bus: Node = null
var _table: Tree
var _stats: Label
var _top: Label
var _bars: VBoxContainer
var _paused := false


func _ready() -> void:
        _build()
        if bus != null:
                for entry in bus.get("activity"):
                        _add_row(entry)
                bus.command_finished.connect(_on_call)


func _build() -> void:
        var toolbar := HBoxContainer.new()
        var pause_btn := Button.new()
        pause_btn.text = "Pausar"
        pause_btn.toggle_mode = true
        pause_btn.toggled.connect(func(on: bool):
                _paused = on
                pause_btn.text = "Reanudar" if on else "Pausar")
        toolbar.add_child(pause_btn)
        var clear_btn := Button.new()
        clear_btn.text = "Limpiar"
        clear_btn.pressed.connect(func():
                _table.clear()
                _table.create_item())
        toolbar.add_child(clear_btn)
        _stats = Label.new()
        _stats.size_flags_horizontal = Control.SIZE_EXPAND_FILL
        toolbar.add_child(_stats)
        add_child(toolbar)

        _table = Tree.new()
        _table.hide_root = true  # flat table: rows render as top level
        _table.columns = 5
        _table.size_flags_vertical = Control.SIZE_EXPAND_FILL
        _table.size_flags_horizontal = Control.SIZE_EXPAND_FILL
        _table.set_column_title(0, "Hora")
        _table.set_column_title(1, "Cliente")
        _table.set_column_title(2, "Tool")
        _table.set_column_title(3, "Duración")
        _table.set_column_title(4, "Resultado")
        _table.set_column_titles_visible(true)
        _table.set_column_expand(0, false)
        _table.set_column_custom_minimum_width(0, 90)
        _table.set_column_expand(1, false)
        _table.set_column_custom_minimum_width(1, 110)
        _table.set_column_expand(2, true)
        _table.set_column_expand(3, false)
        _table.set_column_custom_minimum_width(3, 80)
        _table.set_column_expand(4, true)
        add_child(_table)
        _table.create_item()

        var dash := Label.new()
        dash.text = "Dashboard de uso (ventana del bus, %d llamadas máx.)" % 500
        add_child(dash)
        _top = Label.new()
        _top.text = "—"
        add_child(_top)
        _bars = VBoxContainer.new()
        add_child(_bars)


func _on_call(_method: String, _ok: bool, _ms: int, _err: String) -> void:
        if _paused:
                return
        var activity: Array = bus.get("activity")
        if not activity.is_empty():
                _add_row(activity[activity.size() - 1])


func _add_row(entry: Dictionary) -> void:
        var root := _table.get_root()
        if root == null:
                root = _table.create_item()
        var item := root.create_child()
        item.set_text(0, String(entry.get("ts", "")))
        item.set_text(1, String(entry.get("client", "agent")))
        item.set_text(2, String(entry.get("tool", "?")))
        item.set_text(3, "%d ms" % int(entry.get("duration_ms", 0)))
        var ok := bool(entry.get("ok", true))
        if ok:
                item.set_text(4, "OK")
        else:
                item.set_text(4, "ERROR: " + String(entry.get("error", "")))
                item.set_custom_bg_color(4, Color(0.55, 0.12, 0.12, 0.35))
        # Bound the table.
        var kids := root.get_children()
        if kids.size() > MAX_ROWS:
                root.remove_child(root.get_first_child())
        _refresh_dash()


func _refresh_dash() -> void:
        var activity: Array = bus.get("activity")
        var by_tool: Dictionary = {}
        var total := 0
        var errors := 0
        var total_ms := 0
        for e in activity:
                var tool := String(e.get("tool", "?"))
                var rec: Dictionary = by_tool.get(tool, {"count": 0, "errors": 0, "ms": 0})
                rec["count"] = int(rec["count"]) + 1
                var err_here := not bool(e.get("ok", true))
                if err_here:
                        rec["errors"] = int(rec["errors"]) + 1
                        errors += 1
                rec["ms"] = int(rec["ms"]) + int(e.get("duration_ms", 0))
                total_ms += int(e.get("duration_ms", 0))
                by_tool[tool] = rec
                total += 1

        if total == 0:
                _stats.text = "Sin llamadas todavía"
                _top.text = "—"
                return

        var avg := total_ms / float(total)
        _stats.text = "Llamadas: %d · errores: %.1f%% · media: %.0f ms" % [total, 100.0 * errors / total, avg]

        var names := by_tool.keys()
        names.sort_custom(func(a, b): return int(by_tool[b]["count"]) - int(by_tool[a]["count"]))
        var lines: PackedStringArray = []
        for i in mini(8, names.size()):
                var r: Dictionary = by_tool[String(names[i])]
                lines.append("%-30s %5d llamadas  %d err" % [String(names[i]), int(r["count"]), int(r["errors"])])
        _top.text = "\n".join(lines)

        # Activity per hour of the current session: text bars for the last 12 h.
        var hours: Dictionary = {}
        for e in activity:
                var ts := String(e.get("ts", ""))
                if ts.length() >= 13:
                        hours[ts.substr(0, 13)] = int(hours.get(ts.substr(0, 13), 0)) + 1
        for c in _bars.get_children():
                c.queue_free()
        var values: Array = []
        var labels: Array = []
        for i in range(11, -1, -1):
                var stamp := int(Time.get_unix_time_from_system()) - i * 3600
                var d := Time.get_datetime_dict_from_unix_time(stamp)
                var key := "%04d-%02d-%02dT%02d" % [d["year"], d["month"], d["day"], d["hour"]]
                values.append(int(hours.get(key, 0)))
                labels.append("%02d" % d["hour"])
        var peak := 1
        for v in values:
                peak = maxi(peak, v)
        var max_rows := 5
        for row in range(max_rows - 1, -1, -1):
                var line := ""
                var threshold := (row + 1) * peak / float(max_rows)
                for v in values:
                        line += "#" if v >= threshold else "."
                _bars.add_child(_mono(line))
        var axis := ""
        for l in labels:
                axis += l + " "
        _bars.add_child(_mono(axis))


func _mono(text: String) -> Label:
        var l := Label.new()
        l.text = text
        return l
