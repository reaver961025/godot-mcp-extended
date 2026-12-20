@tool
extends VBoxContainer
## Docs tab: every tool registered in the editor registry — description,
## group, annotations and JSON schema — with search and a copyable example
## payload. This is the "documentación de comandos" the agent's human can
## browse without leaving Godot.

var bus: Node = null
var _search: LineEdit
var _list: Tree
var _details: RichTextLabel


func _ready() -> void:
        var toolbar := HBoxContainer.new()
        var label := Label.new()
        label.text = "Buscar:"
        toolbar.add_child(label)
        _search = LineEdit.new()
        _search.placeholder_text = "nombre o palabras clave"
        _search.size_flags_horizontal = Control.SIZE_EXPAND_FILL
        _search.text_changed.connect(func(_t: String): _redraw())
        toolbar.add_child(_search)
        var copy_btn := Button.new()
        copy_btn.text = "Copiar ejemplo JSON"
        copy_btn.pressed.connect(_copy_example)
        toolbar.add_child(copy_btn)
        add_child(toolbar)

        _list = Tree.new()
        _list.hide_root = true  # flat table: rows render as top level
        _list.columns = 3
        _list.set_column_title(0, "Tool")
        _list.set_column_title(1, "Grupo")
        _list.set_column_title(2, "Descripción")
        _list.set_column_titles_visible(true)
        _list.size_flags_vertical = Control.SIZE_EXPAND_FILL
        _list.item_selected.connect(_on_selected)
        add_child(_list)
        _list.create_item()

        _details = RichTextLabel.new()
        _details.size_flags_vertical = Control.SIZE_EXPAND_FILL
        _details.custom_minimum_size = Vector2(0, 200)
        add_child(_details)

        _refresh()


func _registry() -> RefCounted:
        var panel := get_node_or_null("/root/GodotMCPPanelBus")
        if panel != null and panel.has_meta("mcp_server"):
                var server: Node = panel.get_meta("mcp_server")
                if server != null:
                        return server.get("_registry")
        return null


func _refresh() -> void:
        _redraw()


func _tools() -> Array:
        var reg := _registry()
        if reg == null:
                return []
        return reg.call("tool_meta_list")


func _redraw() -> void:
        _list.clear()
        _list.create_item()
        var root := _list.get_root()
        var needle := _search.text.strip_edges().to_lower()
        for t in _tools():
                var method := String(t.get("method", ""))
                var group := String(t.get("group", ""))
                var desc := String(t.get("description", ""))
                if needle != "" and not (method.to_lower().contains(needle) or desc.to_lower().contains(needle) or group.contains(needle)):
                        continue
                var item := root.create_child()
                item.set_text(0, method)
                item.set_text(1, group if group != "" else "—")
                item.set_text(2, desc)
                item.set_metadata(0, t)


func _on_selected() -> void:
        var item := _list.get_selected()
        if item == null:
                return
        var t: Dictionary = item.get_metadata(0)
        var method := String(t.get("method", ""))
        var out := "[b]%s[/b]\n" % method
        if t.has("group") and String(t.get("group")) != "":
                out += "[color=#478cbf]grupo:[/color] %s\n" % String(t["group"])
        out += "\n%s\n" % String(t.get("description", ""))
        var schema: Dictionary = t.get("schema", {})
        if not schema.is_empty():
                out += "\n[color=#478cbf]Schema:[/color]\n[code]%s[/code]" % JSON.stringify(schema, "  ")
        var props: Dictionary = schema.get("properties", {})
        if not props.is_empty():
                var example := {}
                for p in props.keys():
                        var def: Variant = props[p].get("default")
                        if def == null:
                                var ptype := String(props[p].get("type", "string"))
                                match ptype:
                                        "integer": def = 0
                                        "number": def = 0.0
                                        "boolean": def = false
                                        "array": def = []
                                        "object": def = {}
                                        _: def = ""
                        example[p] = def
                out += "\n[color=#41d151]Ejemplo:[/color]\n[code]%s[/code]" % JSON.stringify({"method": method, "params": example}, "  ")
        _details.text = out


func _copy_example() -> void:
        var item := _list.get_selected()
        if item == null:
                return
        var t: Dictionary = item.get_metadata(0)
        var schema: Dictionary = t.get("schema", {})
        var props: Dictionary = schema.get("properties", {})
        var example := {}
        for p in props.keys():
                var def: Variant = props[p].get("default")
                if def == null:
                        def = ""
                example[p] = def
        DisplayServer.clipboard_set(JSON.stringify({"method": String(t.get("method", "")), "params": example}, "  "))
