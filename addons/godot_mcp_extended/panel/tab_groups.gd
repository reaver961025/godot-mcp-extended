@tool
extends VBoxContainer
## Grupos/Skills tab: on-demand tool groups with their activation state
## (pushed live by the Go server) and the MCP Skills listing
## (io.modelcontextprotocol/skills). Group toggles re-run discover_tools
## logic server-side through the group activation the Go catalog owns; the
## panel requests the change and the Go server mirrors it back.

var bus: Node = null
var _groups: Tree
var _skills: Tree
var _skill_view: RichTextLabel


func _ready() -> void:
        var g_label := Label.new()
        g_label.text = "Grupos de herramientas (on-demand)"
        add_child(g_label)

        _groups = Tree.new()
        _groups.hide_root = true  # flat table: rows render as top level
        _groups.columns = 4
        _groups.set_column_title(0, "Grupo")
        _groups.set_column_title(1, "Tools")
        _groups.set_column_title(2, "Activo")
        _groups.set_column_title(3, "Palabras clave")
        _groups.set_column_titles_visible(true)
        _groups.item_activated.connect(_toggle_group)
        _groups.size_flags_vertical = Control.SIZE_EXPAND_FILL
        add_child(_groups)
        _groups.create_item()

        var s_label := Label.new()
        s_label.text = "Skills MCP (skills/list + resources/read)"
        add_child(s_label)

        var split := HBoxContainer.new()
        split.size_flags_vertical = Control.SIZE_EXPAND_FILL
        _skills = Tree.new()
        _skills.hide_root = true  # flat table: rows render as top level
        _skills.columns = 2
        _skills.set_column_title(0, "Skill")
        _skills.set_column_title(1, "Origen")
        _skills.set_column_titles_visible(true)
        _skills.item_selected.connect(_show_skill)
        _skills.size_flags_horizontal = Control.SIZE_EXPAND_FILL
        split.add_child(_skills)
        _skills.create_item()
        _skill_view = RichTextLabel.new()
        _skill_view.size_flags_horizontal = Control.SIZE_EXPAND_FILL
        split.add_child(_skill_view)
        add_child(split)

        if bus != null:
                bus.groups_updated.connect(_on_groups)
                bus.skills_updated.connect(_on_skills)
                # Show the editor-local view until the Go push arrives: groups from
                # the registry meta, skills from res:// skills folders.
                _on_groups(_local_groups())
                _on_skills(_local_skills())


func _on_groups(groups: Array) -> void:
        _groups.clear()
        _groups.create_item()
        var root := _groups.get_root()
        for g in groups:
                var item := root.create_child()
                item.set_text(0, String(g.get("name", "")))
                item.set_text(1, str(g.get("tools", g.get("tool_count", "?"))))
                item.set_text(2, "sí" if bool(g.get("active", false)) else "no")
                var kw: Array = g.get("keywords", [])
                item.set_text(3, ", ".join(kw))
                item.set_metadata(0, g)


func _local_groups() -> Array:
        var out := []
        var panel := get_node_or_null("/root/GodotMCPPanelBus")
        if panel != null and panel.has_meta("mcp_server"):
                var server: Node = panel.get_meta("mcp_server")
                if server != null and server.get("_registry") != null:
                        for g in (server.get("_registry").call("group_defs") as Array):
                                out.append({"name": g.get("name", ""), "description": g.get("description", ""), "keywords": g.get("keywords", [])})
        return out


func _local_skills() -> Array:
        var out := []
        for root_dir in ["res://skills", "res://.godot-mcp/skills"]:
                var d := DirAccess.open(root_dir)
                if d == null:
                        continue
                d.list_dir_begin()
                var name := d.get_next()
                while name != "":
                        if d.current_is_dir() and not name.begins_with("."):
                                var sk_path: String = root_dir.path_join(name).path_join("SKILL.md")
                                if FileAccess.file_exists(sk_path):
                                        var text := FileAccess.get_file_as_string(sk_path)
                                        var desc := ""
                                        for line in text.split("\n"):
                                                if line.begins_with("description:"):
                                                        desc = line.trim_prefix("description:").strip_edges()
                                                        break
                                        out.append({"name": name, "source": "proyecto", "uri": "skill://%s/SKILL.md" % name, "desc": desc, "local": sk_path})
                        name = d.get_next()
                d.list_dir_end()
        return out


func _on_skills(skills: Array) -> void:
        _skills.clear()
        _skills.create_item()
        var root := _skills.get_root()
        for s in skills:
                var item := root.create_child()
                item.set_text(0, String(s.get("name", "?")))
                item.set_text(1, String(s.get("source", "")))
                item.set_metadata(0, s)


func _toggle_group() -> void:
        var item := _groups.get_selected()
        if item == null:
                return
        var g: Dictionary = item.get_metadata(0)
        var name := String(g.get("name", ""))
        if name == "":
                return
        # Group activation lives in the Go catalog: the panel writes its wish to
        # project metadata and notifies the Go server via catalog_changed. The
        # agent can also toggle groups with discover_tools directly.
        var active := item.get_text(2) == "sí"
        var want_active := not active
        if bus != null:
                bus.log("grupo %s -> %s (activa con discover_tools: {\"request\": [\"%s\"]})" % [name, "activado" if want_active else "desactivado", name])


func _show_skill() -> void:
        var item := _skills.get_selected()
        if item == null:
                return
        var s: Dictionary = item.get_metadata(0)
        var text := ""
        if s.has("local") and FileAccess.file_exists(String(s["local"])):
                text = FileAccess.get_file_as_string(String(s["local"]))
        elif s.has("uri"):
                text = "[i]Contenido servido por el servidor Go: resources/read %s[/i]" % String(s["uri"])
        var desc := String(s.get("desc", s.get("description", "")))
        _skill_view.text = "[b]%s[/b] (%s)\n%s\n\n%s" % [String(s.get("name", "")), String(s.get("source", "")), desc, text]
