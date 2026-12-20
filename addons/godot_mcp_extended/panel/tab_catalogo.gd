@tool
extends VBoxContainer
## Catálogo tab: the marketplace for the godot-mcp-extensions releases.
##
## Queries the GitHub releases of the extensions repository, compares each
## release with the version installed in the project (mcp_extension.json
## manifests inside addons/mcp_ext_*/) and installs/updates/uninstalls on
## demand:
##   1. Downloads the release ZIP with HTTPRequest.
##   2. Backs up an existing addon copy to res://.godot-mcp/marketplace_backup/.
##   3. Extracts the ZIP into res:// (zip-slip guarded).
##   4. Rescans the editor filesystem, hot-reloads the extension suites and
##      notifies the Go server (mcp.catalog_changed) so MCP clients receive
##      tools/list_changed — no editor restart.
##
## Release conventions: tag <id>-v<semver>, asset <id>-<semver>.zip; the
## full pack uses tag pack-v<semver>. Zips are rooted at the project (they
## contain addons/…); GitHub source archives (repo-name/…) are stripped.

const DEFAULT_REPO := "reaver961025/godot-mcp-extensions"
const CONFIG_PATH := "res://.godot-mcp/panel.cfg"
const BACKUP_DIR := "res://.godot-mcp/marketplace_backup"
const DOWNLOAD_DIR := "user://marketplace"
const TAG_REGEX := "^([a-z_]+)-v(\\d+\\.\\d+\\.\\d+)$"
const TOKEN_ENV := "GODOT_MCP_GITHUB_TOKEN"

var bus: Node = null
var _repo := DEFAULT_REPO
var _repo_box: LineEdit
var _table: Tree
var _details: RichTextLabel
var _status: Label
var _catalog: Array = []          # [{id, version, tag, name, notes, asset, url, size}]
var _installed := {}              # id -> version
var _http: HTTPRequest = null
var _job := ""                    # "catalog" | "download"
var _job_ext := ""
var _busy := false


func _ready() -> void:
        _load_config()
        _build()
        _refresh_installed()
        _refresh_catalog()


func _process(_delta: float) -> void:
        if _job == "download" and _http != null and _busy:
                var got := _http.get_downloaded_bytes()
                if got > 0:
                        _status.text = "Descargando %s… (%d KiB)" % [_job_ext, got / 1024]


# ---- UI -------------------------------------------------------------------

func _build() -> void:
        var toolbar := HBoxContainer.new()
        var refresh_btn := Button.new()
        refresh_btn.text = "Actualizar catálogo"
        refresh_btn.tooltip_text = "Fetch the release list from GitHub."
        refresh_btn.pressed.connect(_refresh_catalog)
        toolbar.add_child(refresh_btn)
        var pack_btn := Button.new()
        pack_btn.text = "Instalar/actualizar pack"
        pack_btn.tooltip_text = "Install or update every extension (pack release)."
        pack_btn.pressed.connect(_install_pack)
        toolbar.add_child(pack_btn)
        var open_btn := Button.new()
        open_btn.text = "Ver releases"
        open_btn.tooltip_text = "Open the GitHub releases page in the browser."
        open_btn.pressed.connect(_open_releases)
        toolbar.add_child(open_btn)
        toolbar.add_child(HBoxContainer.new())
        add_child(toolbar)

        var repo_row := HBoxContainer.new()
        var lbl := Label.new()
        lbl.text = "Repo:"
        repo_row.add_child(lbl)
        _repo_box = LineEdit.new()
        _repo_box.text = _repo
        _repo_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
        _repo_box.tooltip_text = "owner/repo whose GitHub releases are the catalog."
        repo_row.add_child(_repo_box)
        var save_btn := Button.new()
        save_btn.text = "Guardar"
        save_btn.pressed.connect(_save_repo)
        repo_row.add_child(save_btn)
        add_child(repo_row)

        _table = Tree.new()
        _table.hide_root = true  # flat table: rows render as top level
        _table.columns = 5
        _table.set_column_title(0, "Extensión")
        _table.set_column_title(1, "Instalada")
        _table.set_column_title(2, "Disponible")
        _table.set_column_title(3, "Estado")
        _table.set_column_title(4, "Tamaño")
        _table.set_column_titles_visible(true)
        _table.set_column_expand(0, true)
        _table.set_column_expand(1, false)
        _table.set_column_expand(2, false)
        _table.set_column_expand(3, false)
        _table.set_column_expand(4, false)
        _table.size_flags_vertical = Control.SIZE_EXPAND_FILL
        _table.item_activated.connect(_on_activate)
        _table.item_selected.connect(_on_selected)
        _table.button_clicked.connect(_on_button)
        add_child(_table)
        _table.create_item()

        _details = RichTextLabel.new()
        _details.custom_minimum_size = Vector2(0, 120)
        add_child(_details)

        _status = Label.new()
        _status.text = "Catálogo sin cargar."
        add_child(_status)


func _icon(name: String) -> Texture2D:
        return get_theme_icon(name, "EditorIcons")


## Install or update, depending on what the row shows.
func _on_activate(item: TreeItem, _col: int) -> void:
        var id := String(item.get_metadata(0))
        if id != "":
                _install(id)


func _on_selected() -> void:
        var item := _table.get_selected()
        if item == null:
                return
        var notes := String(item.get_metadata(1))
        _details.text = notes if notes != "" else "_(sin notas de release)_"


func _on_button(item: TreeItem, _column: int, id: int, _mouse: int) -> void:
        var ext := String(item.get_metadata(0))
        if ext == "":
                return
        if id == 1:
                _uninstall(ext)
        else:
                _install(ext)


func _open_releases() -> void:
        OS.shell_open("https://github.com/%s/releases" % _repo)


func _install_pack() -> void:
        for entry in _catalog:
                if String(entry.get("id", "")) == "pack":
                        _install("pack")
                        return
        _status.text = "El catálogo aún no tiene el pack — pulsa Actualizar catálogo."


func _save_repo() -> void:
        var text := _repo_box.text.strip_edges().trim_suffix("/")
        if text.is_empty() or not text.contains("/"):
                _status.text = "Repo inválido (usa owner/repo)."
                return
        _repo = text
        var cfg := ConfigFile.new()
        cfg.load(CONFIG_PATH)
        cfg.set_value("marketplace", "repo", _repo)
        DirAccess.make_dir_recursive_absolute(CONFIG_PATH.get_base_dir())
        cfg.save(CONFIG_PATH)
        _refresh_catalog()


func _load_config() -> void:
        var cfg := ConfigFile.new()
        if cfg.load(CONFIG_PATH) == OK:
                var saved := String(cfg.get_value("marketplace", "repo", ""))
                if saved.contains("/"):
                        _repo = saved


# ---- catalog fetch ---------------------------------------------------------

func _refresh_catalog() -> void:
        if _busy:
                return
        _busy = true
        _job = "catalog"
        _status.text = "Consultando releases de %s…" % _repo
        _http = HTTPRequest.new()
        add_child(_http)
        _http.request_completed.connect(_on_request_completed)
        var err := _http.request("https://api.github.com/repos/%s/releases?per_page=100" % _repo, _github_headers())
        if err != OK:
                _fail_request("no se pudo iniciar la petición (%d)" % err)


## GitHub API headers. Anonymous calls are capped at 60/h per IP — behind a
## shared IP the catalog gets HTTP 403; a personal token (env var
## GODOT_MCP_GITHUB_TOKEN, or marketplace/token in panel.cfg) lifts it.
func _github_headers() -> PackedStringArray:
        var headers := PackedStringArray([
                "Accept: application/vnd.github+json",
                "User-Agent: godot-mcp-extended-panel",
        ])
        var token := OS.get_environment(TOKEN_ENV).strip_edges()
        if token == "":
                var cfg := ConfigFile.new()
                if cfg.load(CONFIG_PATH) == OK:
                        token = String(cfg.get_value("marketplace", "token", "")).strip_edges()
        if token != "":
                headers.append("Authorization: Bearer " + token)
        return headers


func _fail_request(msg: String) -> void:
        _cleanup_request()
        _busy = false
        _job = ""
        _status.text = "[error] %s" % msg
        if bus != null:
                bus.call("log", "marketplace: %s" % msg)


func _cleanup_request() -> void:
        if _http != null:
                _http.queue_free()
                _http = null


func _on_request_completed(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
        var job := _job
        var ext := _job_ext
        _cleanup_request()
        _busy = false
        _job = ""
        if result != HTTPRequest.RESULT_SUCCESS:
                _fail_request("descarga falló (result %d)" % result)
                return
        if code >= 400:
                var hint := ""
                if code == 403 or code == 429:
                        hint = " (rate limit de GitHub; reintenta en unos minutos)"
                elif code == 404:
                        hint = " (repo no encontrado: revisa owner/repo)"
                _fail_request("HTTP %d%s" % [code, hint])
                return
        if job == "catalog":
                _parse_catalog(body)
        elif job == "download":
                _install_from_bytes(body, ext)


func _parse_catalog(body: PackedByteArray) -> void:
        var parsed = JSON.parse_string(body.get_string_from_utf8())
        if typeof(parsed) != TYPE_ARRAY:
                _status.text = "[error] respuesta de GitHub inesperada."
                return
        _catalog = []
        var by_id := {}
        var tag_re := RegEx.new()
        tag_re.compile(TAG_REGEX)
        for rel in parsed:
                if typeof(rel) != TYPE_DICTIONARY:
                        continue
                var tag := String(rel.get("tag_name", ""))
                var m := tag_re.search(tag)
                if m == null:
                        continue
                var asset_url := ""
                var asset_name := ""
                var size := 0
                for asset in rel.get("assets", []):
                        if typeof(asset) == TYPE_DICTIONARY and String(asset.get("name", "")).ends_with(".zip"):
                                asset_url = String(asset.get("browser_download_url", ""))
                                asset_name = String(asset.get("name", ""))
                                size = int(asset.get("size", 0))
                                break
                if asset_url == "":
                        continue
                var entry := {
                        "id": m.get_string(1),
                        "version": m.get_string(2),
                        "tag": tag,
                        "name": String(rel.get("name", tag)),
                        "notes": String(rel.get("body", "")),
                        "asset": asset_name,
                        "url": asset_url,
                        "size": size,
                }
                # One row per extension: the API lists every release, so
                # keep only the newest version per id (_version_cmp guards
                # against unexpected ordering).
                var known: Variant = by_id.get(m.get_string(1))
                if known == null or _version_cmp(String(entry["version"]), String(known["version"])) > 0:
                        by_id[m.get_string(1)] = entry
        _catalog = by_id.values()
        _refresh_installed()
        _redraw()
        _status.text = "Catálogo actualizado: %d extensiones disponibles en %s." % [_catalog.size(), _repo]
        if bus != null:
                bus.call("log", "marketplace: catalog %s (%d releases)" % [_repo, _catalog.size()])


# ---- installed scan --------------------------------------------------------

func _refresh_installed() -> void:
        _installed.clear()
        var addons := DirAccess.open("res://addons")
        if addons == null:
                return
        addons.list_dir_begin()
        var name := addons.get_next()
        while name != "":
                if addons.current_is_dir() and not name.begins_with("."):
                        var manifest := _read_manifest("res://addons/%s/mcp_extension.json" % name)
                        if not manifest.is_empty():
                                _installed[String(manifest.get("id", name))] = String(manifest.get("version", "?"))
                name = addons.get_next()
        addons.list_dir_end()
        # The pack release carries no manifest of its own (it bundles the
        # three extension addons). Treat the pack as installed — at the
        # lowest installed version — when every extension listed in the
        # catalog is present, so its row does not read "no instalada"
        # forever after a pack install.
        var missing := false
        var min_ver := ""
        for entry in _catalog:
                var eid := String(entry.get("id", ""))
                if eid == "" or eid == "pack":
                        continue
                if _installed.has(eid):
                        var ver := String(_installed[eid])
                        if min_ver == "" or _version_cmp(ver, min_ver) < 0:
                                min_ver = ver
                else:
                        missing = true
        if min_ver != "" and not missing:
                _installed["pack"] = min_ver
        else:
                _installed.erase("pack")


func _read_manifest(path: String) -> Dictionary:
        if not FileAccess.file_exists(path):
                return {}
        var f := FileAccess.open(path, FileAccess.READ)
        if f == null:
                return {}
        var parsed = JSON.parse_string(f.get_as_text())
        return parsed if typeof(parsed) == TYPE_DICTIONARY else {}


static func _version_cmp(a: String, b: String) -> int:
        var pa := a.split(".")
        var pb := b.split(".")
        for i in 3:
                var va := int(pa[i]) if i < pa.size() else 0
                var vb := int(pb[i]) if i < pb.size() else 0
                if va != vb:
                        return va - vb
        return 0


func _redraw() -> void:
        _table.clear()
        _table.create_item()
        var root := _table.get_root()
        for entry in _catalog:
                var id := String(entry["id"])
                var available := String(entry["version"])
                var installed := String(_installed.get(id, ""))
                var item := root.create_child()
                item.set_text(0, "%s (%s)" % [id, available])
                item.set_text(1, installed if installed != "" else "—")
                item.set_text(2, available)
                item.set_text(3, _state_text(installed, available, id))
                item.set_text(4, "%d KiB" % (int(entry.get("size", 0)) / 1024))
                item.set_metadata(0, id)
                item.set_metadata(1, String(entry.get("notes", "")))
                item.set_tooltip_text(3, String(entry.get("tag", "")))
                var btn_icon := "Load"
                if installed != "" and _version_cmp(available, installed) > 0:
                        btn_icon = "Reload"
                item.add_button(3, _icon(btn_icon), 0, false, "Instalar/actualizar %s" % id)
                if _has_manifest(id):
                        item.add_button(3, _icon("Remove"), 1, false, "Desinstalar %s" % id)
        if _catalog.is_empty():
                var item := root.create_child()
                item.set_text(0, "— pulsa «Actualizar catálogo» —")


func _state_text(installed: String, available: String, id: String) -> String:
        if installed == "":
                return "no instalada"
        if _version_cmp(available, installed) > 0:
                return "actualizable → %s" % available
        if _version_cmp(available, installed) < 0:
                return "más nueva que el catálogo"
        if id == "pack":
                return "pack al día"
        return "al día"


func _has_manifest(id: String) -> bool:
        return id != "pack" and _installed.has(id)


# ---- install / uninstall ---------------------------------------------------

func _install(id: String) -> void:
        if _busy:
                _status.text = "Otra operación en curso…"
                return
        var entry: Dictionary = {}
        for e in _catalog:
                if String(e.get("id", "")) == id:
                        entry = e
                        break
        if entry.is_empty():
                _status.text = "%s no está en el catálogo — pulsa Actualizar catálogo." % id
                return
        _busy = true
        _job = "download"
        _job_ext = id
        _status.text = "Descargando %s %s…" % [id, entry["version"]]
        _http = HTTPRequest.new()
        add_child(_http)
        _http.request_completed.connect(_on_request_completed)
        var err := _http.request(String(entry["url"]))
        if err != OK:
                _fail_request("no se pudo iniciar la descarga (%d)" % err)


func _install_from_bytes(body: PackedByteArray, id: String) -> void:
        DirAccess.make_dir_recursive_absolute(DOWNLOAD_DIR)
        var zip_path := "%s/%s.zip" % [DOWNLOAD_DIR, id]
        var f := FileAccess.open(zip_path, FileAccess.WRITE)
        if f == null:
                _fail_request("no se pudo escribir el ZIP temporal")
                return
        f.store_buffer(body)
        f.close()
        var count := _extract_zip(ProjectSettings.globalize_path(zip_path))
        if count <= 0:
                _fail_request("el ZIP de %s no contiene addons instalables" % id)
                return
        _status.text = "%s instalado (%d archivos). Recargando catálogo…" % [id, count]
        if bus != null:
                bus.call("log", "marketplace: installed %s (%d files)" % [id, count])
        _finish_mutation("%s instalado/actualizado (%d archivos)." % [id, count])


func _uninstall(id: String) -> void:
        if _busy:
                return
        var addon_dir := _addon_dir_for(id)
        if addon_dir == "" or not DirAccess.dir_exists_absolute(addon_dir):
                _status.text = "%s no está instalado." % id
                return
        if _backup_dir(addon_dir, id) == "":
                _fail_request("no se pudo mover %s al backup" % addon_dir)
                return
        if bus != null:
                bus.call("log", "marketplace: uninstalled %s" % id)
        _finish_mutation("%s desinstalado (backup en .godot-mcp/marketplace_backup)." % id)


## Rescan + hot reload + notify MCP clients, then refresh the UI.
func _finish_mutation(msg: String) -> void:
        EditorInterface.get_resource_filesystem().scan()
        _refresh_installed()
        _redraw()
        var panel := get_node_or_null("/root/GodotMCPPanelBus")
        var server: Node = null
        if panel != null and panel.has_meta("mcp_server"):
                server = panel.get_meta("mcp_server")
        if server != null:
                server.call_deferred("_refresh_extensions")
                server.call_deferred("_notify_catalog_changed")
        _status.text = msg


## Which installed addon dir belongs to an extension id (mcp_extension.json).
func _addon_dir_for(id: String) -> String:
        var addons := DirAccess.open("res://addons")
        if addons == null:
                return ""
        addons.list_dir_begin()
        var name := addons.get_next()
        while name != "":
                if addons.current_is_dir() and not name.begins_with("."):
                        var manifest := _read_manifest("res://addons/%s/mcp_extension.json" % name)
                        if not manifest.is_empty() and String(manifest.get("id", "")) == id:
                                addons.list_dir_end()
                                return "res://addons/%s" % name
                name = addons.get_next()
        addons.list_dir_end()
        return ""


func _backup_dir(addon_dir: String, id: String) -> String:
        var stamp := str(int(Time.get_unix_time_from_system()))
        var target := "%s/%s-%s" % [BACKUP_DIR, id, stamp]
        DirAccess.make_dir_recursive_absolute(BACKUP_DIR)
        var err := DirAccess.rename_absolute(
                ProjectSettings.globalize_path(addon_dir),
                ProjectSettings.globalize_path(target))
        return "" if err != OK else target


## Extract a zip into res://. Accepts project-rooted zips (addons/…) and
## GitHub source archives (single top folder). Returns file count, 0 when
## nothing usable was found. Guards against zip-slip paths.
func _extract_zip(zip_fs_path: String) -> int:
        var reader := ZIPReader.new()
        if reader.open(zip_fs_path) != OK:
                return 0
        var files := reader.get_files()
        var strip := ""
        var first := _first_entry_root(files)
        if first != "" and first != "addons/" and first != "addons":
                strip = first  # GitHub source archive: strip repo-name/
        var count := 0
        for file_path in files:
                var rel := String(file_path)
                if strip != "":
                        if not rel.begins_with(strip):
                                continue
                        rel = rel.trim_prefix(strip)
                if rel.begins_with("/") or rel.contains("..") or rel.contains("\\") or rel.is_empty():
                        continue
                if not rel.begins_with("addons/"):
                        continue  # only install addon content
                var data: PackedByteArray = reader.read_file(file_path, false)
                if data == null:
                        continue
                var target := "res://" + rel
                if rel.ends_with("/"):
                        DirAccess.make_dir_recursive_absolute(target)
                        continue
                DirAccess.make_dir_recursive_absolute(target.get_base_dir())
                var out := FileAccess.open(target, FileAccess.WRITE)
                if out != null:
                        out.store_buffer(data)
                        out.close()
                        count += 1
        reader.close()
        return count


## "repo-main/…", "addons/…" or "" when entries are not consistently rooted.
func _first_entry_root(files: PackedStringArray) -> String:
        var root := ""
        for f in files:
                var s := String(f)
                if s.is_empty() or s.contains(".."):
                        continue
                var top := s.get_slice("/", 0)
                if top == "":
                        continue
                if root == "":
                        root = top
                elif root != top:
                        return ""
        return root + "/" if root != "" else ""
