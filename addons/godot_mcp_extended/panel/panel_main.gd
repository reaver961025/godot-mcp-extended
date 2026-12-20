@tool
extends VBoxContainer
## The "Godot MCP" main-screen editor: a full control surface for the MCP
## server running inside this editor. Tabs:
##   Actividad — live agent feed + usage dashboard
##   Log — persistent command log with filters and export
##   Extensiones — install/enable/disable/remove extension packs and suites
##   Catálogo — marketplace: install/update/uninstall the official
##             godot-mcp-extensions releases on demand
##   Historial — MCP undo/redo journal
##   Docs — every registered tool with schema and examples
##   Grupos/Skills — tool groups, activation state and MCP skills
##   Runtime — play/stop/pause and runtime-hub status
##   Ajustes — server state, token, panel preferences
##
## Everything is built in code (no .tscn) so the addon imports cleanly on
## first scan.

const TAB_ACTIVITY := "res://addons/godot_mcp_extended/panel/tab_activity.gd"
const TAB_LOG := "res://addons/godot_mcp_extended/panel/tab_log.gd"
const TAB_EXTENSIONS := "res://addons/godot_mcp_extended/panel/tab_extensions.gd"
const TAB_CATALOG := "res://addons/godot_mcp_extended/panel/tab_catalogo.gd"
const TAB_HISTORY := "res://addons/godot_mcp_extended/panel/tab_history.gd"
const TAB_DOCS := "res://addons/godot_mcp_extended/panel/tab_docs.gd"
const TAB_GROUPS := "res://addons/godot_mcp_extended/panel/tab_groups.gd"
const TAB_RUNTIME := "res://addons/godot_mcp_extended/panel/tab_runtime.gd"
const TAB_SETTINGS := "res://addons/godot_mcp_extended/panel/tab_settings.gd"
const ELICIT_DIALOG := "res://addons/godot_mcp_extended/panel/elicit_dialog.gd"

var bus: Node = null
var history: Node = null
var tabs: TabContainer
var status_label: Label


func _ready() -> void:
        bus = MCPPanelBus.instance()
        custom_minimum_size = Vector2(360, 0)
        # The editor main screen hosts this panel inside its own VBox; without
        # EXPAND_FILL the panel only takes its minimum height and the
        # TabContainer pages collapse to a single row.
        size_flags_horizontal = Control.SIZE_EXPAND_FILL
        size_flags_vertical = Control.SIZE_EXPAND_FILL
        _build_ui()
        _wire_bus()


func _visible_in_tree() -> bool:
        return is_visible_in_tree()


## Server node currently driving this editor (rebuilt on watchdog reloads).
func server() -> Node:
        if bus != null and bus.has_meta("mcp_server"):
                return bus.get_meta("mcp_server")
        return null


func _build_ui() -> void:
        var header := HBoxContainer.new()
        header.name = "Header"
        status_label = Label.new()
        status_label.text = "Godot MCP"
        status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
        header.add_child(status_label)
        var refresh_btn := Button.new()
        refresh_btn.text = "Refrescar catálogo"
        refresh_btn.tooltip_text = "Re-pull the editor tool catalog (same as refresh_tools)."
        refresh_btn.pressed.connect(_on_refresh)
        header.add_child(refresh_btn)
        add_child(header)

        tabs = TabContainer.new()
        tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
        tabs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
        add_child(tabs)

        _add_tab(load(TAB_ACTIVITY), "Actividad")
        _add_tab(load(TAB_LOG), "Log")
        _add_tab(load(TAB_EXTENSIONS), "Extensiones")
        _add_tab(load(TAB_CATALOG), "Catálogo")
        _add_tab(load(TAB_HISTORY), "Historial")
        _add_tab(load(TAB_DOCS), "Docs")
        _add_tab(load(TAB_GROUPS), "Grupos/Skills")
        _add_tab(load(TAB_RUNTIME), "Runtime")
        _add_tab(load(TAB_SETTINGS), "Ajustes")
        _update_status()


func _add_tab(script: GDScript, title: String) -> void:
        var ctl: Control = script.new()
        ctl.name = title
        ctl.set("bus", bus)
        ctl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
        ctl.size_flags_vertical = Control.SIZE_EXPAND_FILL
        tabs.add_child(ctl)
        tabs.set_tab_title(tabs.get_tab_count() - 1, title)


func _wire_bus() -> void:
        if bus == null:
                return
        bus.command_finished.connect(_on_any_call_finished)
        bus.elicit_requested.connect(_on_elicit_requested)


func _on_any_call_finished(_method: String, _ok: bool, _ms: int, _err: String) -> void:
        _update_status()


func _on_refresh() -> void:
        var s := server()
        if s == null:
                return
        s.call_deferred("_refresh_extensions")


func _update_status() -> void:
        var s := server()
        if s == null:
                status_label.text = "Godot MCP — servidor no iniciado (headless o reconstruyendo)"
                return
        var port: int = s.get("_port")
        var registry = s.get("_registry")
        var count: int = 0
        if registry != null:
                count = (registry.call("methods") as Array).size()
        status_label.text = "Godot MCP — puerto %d · %d herramientas" % [port, count]


# ---- elicitations ---------------------------------------------------------

func _on_elicit_requested(id: String, payload: Dictionary) -> void:
        var dlg: Control = load(ELICIT_DIALOG).new()
        dlg.set("elicit_id", id)
        dlg.set("payload", payload)
        dlg.set("bus", bus)
        add_child(dlg)
        dlg.call("popup_centered_ratio", 0.35)
