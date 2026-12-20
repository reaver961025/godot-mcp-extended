@tool
extends EditorPlugin
## Editor plugin entry point for godot-mcp-extended 2.0:
##
##  - instantiates the MCP WebSocket server node inside the editor,
##  - installs the panel event bus at /root/GodotMCPPanelBus,
##  - wires the editor undo manager so MCP scene mutations become Ctrl+Z
##    actions and the file journal stays consistent,
##  - adds the dedicated MCP main-screen editor ("Godot MCP", next to the
##    2D/3D tabs) with the live agent feed, command log, extension manager,
##    undo/redo history, tool docs, groups/skills, runtime monitor and
##    settings tabs. Disable it with the project setting
##    godot_mcp_extended/panel_enabled = false.
##
## When the server's watchdog reports a corrupt instance (repeated
## pump-thread deaths after script reload storms), the whole node is torn
## down and rebuilt from a fresh script load — including the tool registry
## and extension suites.

const SERVER_SCRIPT := "res://addons/godot_mcp_extended/core/mcp_server.gd"
const BUS_SCRIPT := "res://addons/godot_mcp_extended/core/panel_bus.gd"
const PANEL_SCRIPT := "res://addons/godot_mcp_extended/panel/panel_main.gd"
const ICON_PATH := "res://addons/godot_mcp_extended/assets/icon.svg"
const PANEL_SETTING := "godot_mcp_extended/panel_enabled"
# Delay before rebuilding so the reload storm that killed the old instance
# has time to settle; rebuilding into a still-active storm just repeats it.
const REBUILD_SETTLE_S := 5.0
# Set to "1" to start the bridge inside a headless editor (an editor running
# in a container or CI that an MCP client drives remotely). Batch runs such as
# `godot --headless --import` must leave it unset.
const ALLOW_HEADLESS_ENV := "GODOT_MCP_ALLOW_HEADLESS"

var _server: Node
var _rebuilding := false
var _bus: Node
var _panel: Control


func _enter_tree() -> void:
        # A headless run gets no bridge unless explicitly allowed. During
        # `godot --headless --import` the engine recompiles scripts while the first
        # scan runs; a pump thread executing a script that is being reloaded dies
        # with "Nonexistent function '_drain_replies'" and can take the whole
        # process down with SIGSEGV (exit code 139), which fails the import.
        # Nothing can connect to the bridge during a batch import anyway.
        _install_panel_setting()
        if DisplayServer.get_name() == "headless" and not _headless_allowed():
                print("[Godot MCP] headless run: bridge not started (set %s=1 to start it)" % ALLOW_HEADLESS_ENV)
                return
        _install_bus()
        # The bus lands on /root this frame at the earliest (root may still
        # be busy while the plugin is being set up). Spawn server + panel
        # deferred so both _ready bodies resolve MCPPanelBus.instance() and
        # the panel comes up with live data (status, docs, history).
        _spawn_bridge.call_deferred()


## Deferred from _enter_tree once the bus is guaranteed to be in the tree.
func _spawn_bridge() -> void:
        if _bus != null and is_instance_valid(_bus) and not _bus.is_inside_tree():
                get_tree().root.add_child(_bus)
        _spawn_server()
        _spawn_panel()


func _install_panel_setting() -> void:
        if not ProjectSettings.has_setting(PANEL_SETTING):
                ProjectSettings.set_setting(PANEL_SETTING, true)
        var info := {}
        info["name"] = PANEL_SETTING
        info["type"] = TYPE_BOOL
        info["hint"] = PROPERTY_HINT_NONE
        # Note: add_property_info() does not accept "usage"; the setting is
        # stored automatically once it is set on ProjectSettings.
        ProjectSettings.set_initial_value(PANEL_SETTING, true)
        ProjectSettings.add_property_info(info)


func _headless_allowed() -> bool:
        var value := OS.get_environment(ALLOW_HEADLESS_ENV).strip_edges().to_lower()
        return value in ["1", "true", "yes", "on"]


func _exit_tree() -> void:
        if is_instance_valid(_panel):
                _panel.queue_free()
        _panel = null
        if is_instance_valid(_bus):
                _bus.queue_free()
        _bus = null
        if is_instance_valid(_server):
                _server.queue_free()
        _server = null


func _install_bus() -> void:
        if _bus != null and is_instance_valid(_bus):
                return
        _bus = load(BUS_SCRIPT).new()
        _bus.name = "GodotMCPPanelBus"
        # Install it on /root NOW: the server's and the panel's _ready both
        # resolve MCPPanelBus.instance(), so the bus must already be in the
        # tree when either runs. (Root is not busy here — the editor adds the
        # plugin node after its own setup.)
        get_tree().root.add_child(_bus)


func _spawn_server() -> void:
        _server = load(SERVER_SCRIPT).new()
        _server.name = "GodotMCPServer"
        _server.rebuild_requested.connect(_rebuild_server)
        _server.editor_undo_redo = get_undo_redo()
        add_child(_server)
        # The bus lives at /root (not under the server): server rebuilds must
        # never free it. History and commands look it up by that exact path.
        # _install_bus already added it; this deferred add only covers odd
        # timings (e.g. a root that was still busy during _enter_tree).
        if _bus != null and is_instance_valid(_bus) and not _bus.is_inside_tree():
                get_tree().root.add_child.call_deferred(_bus)


func _panel_enabled() -> bool:
        return bool(ProjectSettings.get_setting(PANEL_SETTING, true))


func _spawn_panel() -> void:
        if not _panel_enabled():
                print("[Godot MCP] panel disabled (%s = false)" % PANEL_SETTING)
                return
        _panel = load(PANEL_SCRIPT).new()
        _panel.name = "GodotMCPPanel"
        # Godot 4 main-screen plugins add their control straight into the
        # editor main screen container (add_control_to_main_screen is a Godot
        # 3 API that no longer exists). The editor calls _make_visible when
        # the "Godot MCP" tab is picked; hide it until then.
        EditorInterface.get_editor_main_screen().add_child(_panel)
        _make_visible(false)


func _make_visible(visible: bool) -> void:
        if _panel != null and is_instance_valid(_panel):
                _panel.call("set_visible", visible)


func _has_main_screen() -> bool:
        # EditorNode::add_editor_plugin asks this BEFORE add_child() runs
        # _enter_tree, so _panel is still null here. Answer from the project
        # setting instead (the official docs pattern returns true).
        return _panel_enabled()


func _get_plugin_name() -> String:
        return "Godot MCP"


func _get_plugin_icon() -> Texture2D:
        var tex: Texture2D = load(ICON_PATH)
        return tex


func _rebuild_server() -> void:
        if _rebuilding:
                return
        _rebuilding = true
        print("[Godot MCP] rebuilding MCP server node after corrupt instance")
        if is_instance_valid(_server):
                _server.queue_free()
        _server = null
        await get_tree().create_timer(REBUILD_SETTLE_S).timeout
        if _rebuilding:
                _rebuilding = false
                _spawn_server()
