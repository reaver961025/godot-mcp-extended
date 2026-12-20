@tool
extends VBoxContainer
## Extensiones tab: install, enable, disable, refresh and remove MCP
## extension packs and suites.
##
## Packs are Godot addons that carry an `mcp_extensions/` folder; the loader
## (MCPExtension) scans `res://addons/*/mcp_extensions` and
## `res://mcp_extensions`. Enable/disable state lives in
## res://.godot-mcp/extensions.cfg; every change refreshes the editor
## registry and notifies the Go server (mcp.catalog_changed) so MCP clients
## get tools/list_changed.

const DISABLED_CONFIG := "res://.godot-mcp/extensions.cfg"

var bus: Node = null
var _table: Tree
var _details: RichTextLabel
var _url_box: LineEdit
var _suites: Array = []


func _ready() -> void:
        _build()
        if bus != null:
                bus.extensions_status.connect(_on_status)
        _refresh()


func _build() -> void:
        var toolbar := HBoxContainer.new()
        var refresh_btn := Button.new()
        refresh_btn.text = "Refrescar"
        refresh_btn.pressed.connect(_refresh_and_notify)
        toolbar.add_child(refresh_btn)
        var install_btn := Button.new()
        install_btn.text = "Instalar ZIP…"
        install_btn.pressed.connect(_install_dialog)
        toolbar.add_child(install_btn)
        var reload_btn := Button.new()
        reload_btn.text = "Recargar catálogo"
        reload_btn.tooltip_text = "Re-run the extension load pass inside the editor."
        reload_btn.pressed.connect(_reload_extensions)
        toolbar.add_child(reload_btn)
        toolbar.add_child(HBoxContainer.new())
        add_child(toolbar)

        var url_row := HBoxContainer.new()
        var label := Label.new()
        label.text = "URL del pack (zip):"
        url_row.add_child(label)
        _url_box = LineEdit.new()
        _url_box.placeholder_text = "https://github.com/…/archive/refs/heads/main.zip"
        _url_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
        url_row.add_child(_url_box)
        var fetch_btn := Button.new()
        fetch_btn.text = "Descargar"
        fetch_btn.pressed.connect(_install_from_url)
        url_row.add_child(fetch_btn)
        add_child(url_row)

        _table = Tree.new()
        _table.hide_root = true  # flat table: rows render as top level
        _table.columns = 4
        _table.set_column_title(0, "Suite")
        _table.set_column_title(1, "Pack")
        _table.set_column_title(2, "Estado")
        _table.set_column_title(3, "Acción")
        _table.set_column_titles_visible(true)
        _table.size_flags_vertical = Control.SIZE_EXPAND_FILL
        _table.set_column_expand(0, true)
        _table.set_column_expand(1, false)
        _table.set_column_expand(2, false)
        _table.set_column_expand(3, false)
        _table.item_activated.connect(_on_toggle)
        add_child(_table)
        _table.create_item()

        _details = RichTextLabel.new()
        _details.custom_minimum_size = Vector2(0, 140)
        add_child(_details)


func _refresh() -> void:
        # Ask the extension loader for the current status (it also emits
        # extensions_status through the bus during the load pass).
        var bus_ref := bus
        var code := """
extends SceneTree
func _init():
        var reg := MCPToolRegistry.new()
        var loaded := MCPExtension.load_all(reg, null)
        quit()
""".strip_edges()
        # A full headless pass is too heavy inside the editor; instead ask the
        # server node for its last announce (bus caches the latest snapshot).
        if bus_ref == null:
                return
        # Optimistically rebuild the table from the last known snapshot plus a
        # fresh directory scan.
        _suites = _scan()
        _redraw()


func _refresh_and_notify() -> void:
        _refresh()
        _reload_extensions()


func _reload_extensions() -> void:
        var panel := get_node_or_null("/root/GodotMCPPanelBus")
        var server: Node = panel.get_meta("mcp_server") if panel != null and panel.has_meta("mcp_server") else null
        if server != null:
                server.call_deferred("_refresh_extensions")
        # Tell the Go server the catalog changed so clients refresh too.
        if server != null:
                server.call_deferred("_notify_catalog_changed")


func _scan() -> Array:
        var out: Array = []
        # Builtin suites.
        _scan_dir("res://addons/godot_mcp_extended/extensions", "builtin", out)
        # Packs: label each with its mcp_extension.json identity when present.
        var addons := DirAccess.open("res://addons")
        if addons != null:
                addons.list_dir_begin()
                var name := addons.get_next()
                while name != "":
                        if addons.current_is_dir() and not name.begins_with(".") and name != "godot_mcp_extended":
                                var pack_label := name
                                var manifest := _read_manifest("res://addons/%s/mcp_extension.json" % name)
                                if not manifest.is_empty():
                                        pack_label = "%s v%s" % [manifest.get("id", name), manifest.get("version", "?")]
                                _scan_dir("res://addons/%s/mcp_extensions" % name, pack_label, out)
                        name = addons.get_next()
                addons.list_dir_end()
        _scan_dir("res://mcp_extensions", "project", out)
        var disabled := _disabled_map()
        for suite in out:
                var path := String(suite["path"])
                suite["state"] = "disabled" if disabled.has(path) else "enabled"
        return out


func _read_manifest(path: String) -> Dictionary:
        if not FileAccess.file_exists(path):
                return {}
        var f := FileAccess.open(path, FileAccess.READ)
        if f == null:
                return {}
        var parsed = JSON.parse_string(f.get_as_text())
        return parsed if typeof(parsed) == TYPE_DICTIONARY else {}


func _scan_dir(dir: String, pack: String, out: Array) -> void:
        var d := DirAccess.open(dir)
        if d == null:
                return
        d.list_dir_begin()
        var name := d.get_next()
        while name != "":
                var full := dir.path_join(name)
                if d.current_is_dir() and not name.begins_with("."):
                        _scan_dir(full, pack, out)
                elif name.ends_with(".gd"):
                        out.append({"path": full, "pack": pack, "class": name.get_basename()})
                name = d.get_next()
        d.list_dir_end()


func _disabled_map() -> Dictionary:
        var out := {}
        var cfg := ConfigFile.new()
        if cfg.load(DISABLED_CONFIG) != OK:
                return out
        if cfg.has_section("disabled"):
                for key in cfg.get_section_keys("disabled"):
                        if bool(cfg.get_value("disabled", key, false)):
                                out[key] = true
        return out


func _redraw() -> void:
        _table.clear()
        _table.create_item()
        var root := _table.get_root()
        for suite in _suites:
                var item := root.create_child()
                item.set_text(0, String(suite["path"]))
                item.set_text(1, String(suite["pack"]))
                var state := String(suite["state"])
                item.set_text(2, state)
                item.set_text(3, "doble clic: " + ("habilitar" if state == "disabled" else "deshabilitar"))
                item.set_metadata(0, suite)


func _on_status(suites: Array) -> void:
        _suites = suites
        _redraw()


func _on_toggle() -> void:
        var item := _table.get_selected()
        if item == null:
                return
        var suite: Dictionary = item.get_metadata(0)
        var path := String(suite["path"])
        var disable := String(suite["state"]) == "enabled"
        MCPExtension.set_disabled(path, disable)
        if bus != null:
                bus.log("extension %s: %s" % [path, "disabled" if disable else "enabled"])
        _reload_extensions()


func _install_dialog() -> void:
        var dialog := FileDialog.new()
        dialog.file_mode = FileDialog.FILE_MODE_OPEN_ANY
        dialog.access = FileDialog.ACCESS_FILESYSTEM
        dialog.add_filter("*.zip")
        dialog.current_dir = ProjectSettings.globalize_path("res://")
        dialog.title = "Instalar pack de extensiones (ZIP)"
        add_child(dialog)
        dialog.file_selected.connect(func(path: String):
                _install_from_path(path)
                dialog.queue_free())
        dialog.canceled.connect(func(): dialog.queue_free())
        dialog.popup_centered(Vector2i(720, 480))


func _install_from_path(path: String) -> void:
        var reader := ZIPReader.new()
        var err := reader.open(path)
        if err != OK:
                _details.text = "[color=red]ZIP inválido: %s[/color]" % path
                return
        var count := _extract(reader, "")
        reader.close()
        _details.text = "[color=green]Instalado desde %s: %d archivos[/color]" % [path, count]
        _refresh()


func _install_from_url() -> void:
        var url := _url_box.text.strip_edges()
        if url.is_empty() or not url.begins_with("http"):
                _details.text = "[color=orange]Introduce una URL http(s) de un ZIP de pack.[/color]"
                return
        _details.text = "Descargando %s …" % url
        var http := HTTPRequest.new()
        add_child(http)
        http.request_completed.connect(func(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray):
                http.queue_free()
                if result != HTTPRequest.RESULT_SUCCESS or code >= 400:
                        _details.text = "[color=red]Descarga falló (HTTP %d)[/color]" % code
                        return
                var tmp := "user://pack_download.zip"
                var f := FileAccess.open(tmp, FileAccess.WRITE)
                if f == null:
                        _details.text = "[color=red]No se pudo escribir el archivo temporal[/color]"
                        return
                f.store_buffer(body)
                f.close()
                _install_from_path(ProjectSettings.globalize_path(tmp)))
        http.request(url)


## Extract a pack ZIP into res://. Accepts GitHub-style archives (a single
## top folder) by stripping it so the pack lands directly under addons/.
func _extract(reader: ZIPReader, strip_root: String) -> int:
        var count := 0
        for file_path in reader.get_files():
                var rel := file_path
                if strip_root != "":
                        if not rel.begins_with(strip_root):
                                continue
                        rel = rel.trim_prefix(strip_root)
                # Find a single top-level folder once and remember it.
                if strip_root == "":
                        var parts := rel.split("/")
                        if parts.size() > 1 and parts[0] != "":
                                return _extract(reader, parts[0] + "/")
                if rel.begins_with("/") or rel.contains("..") or rel.is_empty():
                        continue
                var data: PackedByteArray = reader.read_file(file_path, false)
                if data == null:
                        continue
                var target := "res://" + rel
                if rel.ends_with("/"):
                        DirAccess.make_dir_recursive_absolute(target)
                        continue
                DirAccess.make_dir_recursive_absolute(target.get_base_dir())
                var f := FileAccess.open(target, FileAccess.WRITE)
                if f != null:
                        f.store_buffer(data)
                        f.close()
                        count += 1
        return count
