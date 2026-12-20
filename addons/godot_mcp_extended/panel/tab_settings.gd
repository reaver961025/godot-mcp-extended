@tool
extends VBoxContainer
## Ajustes tab: server state, token, panel preferences and about.

const PANEL_SETTING := "godot_mcp_extended/panel_enabled"

var bus: Node = null
var _info: RichTextLabel


func _ready() -> void:
        _info = RichTextLabel.new()
        _info.size_flags_vertical = Control.SIZE_EXPAND_FILL
        add_child(_info)

        var row := HBoxContainer.new()
        var label := Label.new()
        label.text = "Panel habilitado:"
        row.add_child(label)
        var check := CheckBox.new()
        check.button_pressed = bool(ProjectSettings.get_setting(PANEL_SETTING, true))
        check.toggled.connect(func(on: bool): ProjectSettings.set_setting(PANEL_SETTING, on))
        row.add_child(check)
        add_child(row)

        var token_row := HBoxContainer.new()
        var token_btn := Button.new()
        token_btn.text = "Copiar token del bridge"
        token_btn.tooltip_text = "The 256-bit token the Go server reads from the machine registry; copied for manual debugging."
        token_btn.pressed.connect(_copy_token)
        token_row.add_child(token_btn)
        add_child(token_row)

        var hint := Label.new()
        hint.text = ("El panel vive en la pestaña principal 'Godot MCP' (junto a 2D/3D).\n"
                + "Extensiones: instala packs con mcp_extensions/ bajo res://addons/<pack>/ o res://mcp_extensions/.\n"
                + "Protocolo: MCP 2026-07-28 con extensiones Tasks y Skills + elicitation (form) + MRTR.")
        hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
        add_child(hint)

        _refresh()


func _refresh() -> void:
        var panel := get_node_or_null("/root/GodotMCPPanelBus")
        var server: Node = panel.get_meta("mcp_server") if panel != null and panel.has_meta("mcp_server") else null
        # Version comes from plugin.cfg (already loaded by the editor), so the
        # panel never shows a stale hardcoded number.
        var plugin_cfg := ConfigFile.new()
        plugin_cfg.load("res://addons/godot_mcp_extended/plugin.cfg")
        var version := String(plugin_cfg.get_value("plugin", "version", "?"))
        var out := "[b]godot-mcp-extended[/b] (editor addon %s)\n" % version
        if server == null:
                out += "[color=orange]Servidor no iniciado[/color] — headless sin GODOT_MCP_ALLOW_HEADLESS=1 o reconstruyendo."
        else:
                var port: int = server.get("_port")
                var peers: Dictionary = server.get("_peers")
                var registry = server.get("_registry")
                var tools := (registry.call("methods") as Array).size() if registry != null else 0
                out += "Puerto del bridge: %d\nClientes conectados: %d\nHerramientas registradas: %d\n" % [port, peers.size(), tools]
                var history := server.get_node_or_null(NodePath("MCPHistory"))
                if history != null:
                        out += "Entradas en el journal: %d\n" % (history.call("list_steps") as Array).size()
        out += "\nGodot: %s" % Engine.get_version_info().get("string", "")
        _info.text = out


func _copy_token() -> void:
        var panel := get_node_or_null("/root/GodotMCPPanelBus")
        var server: Node = panel.get_meta("mcp_server") if panel != null and panel.has_meta("mcp_server") else null
        if server == null:
                return
        var token: String = server.get("_token")
        DisplayServer.clipboard_set(token)
