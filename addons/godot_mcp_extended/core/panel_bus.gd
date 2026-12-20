@tool
class_name MCPPanelBus
extends Node
## Editor-side event hub shared by the MCP server, the history
## journal and the panel UI. The plugin installs exactly one instance at
## /root/GodotMCPPanelBus; every consumer looks it up by that path, so the
## node survives server rebuilds.

signal command_started(method: String, params: Dictionary, client: String)
signal command_finished(method: String, ok: bool, duration_ms: int, error: String)
signal panel_event(kind: String, payload: Dictionary)
signal extensions_status(suites: Array)
signal history_changed()
signal runtime_status(status: Dictionary)
signal skills_updated(skills: Array)
signal groups_updated(groups: Array)
signal log_entry(text: String)
signal elicit_requested(id: String, payload: Dictionary)
signal elicit_answered(id: String, answer: Dictionary)

# Ring buffers for the panel dashboards (activity keeps the last 500 calls).
const ACTIVITY_LIMIT := 500
# How long a panel question waits for the human before answering cancel.
const ELICIT_TIMEOUT_S := 90.0

var activity: Array = []
var _pending_elicit: Dictionary = {}


## Record one agent tool call for the live feed and the usage dashboard.
## Calls reach the bus twice (Go panel events + local dispatch) within
## milliseconds; the duplicate updates the first entry instead of adding a
## second row.
func record_call(method: String, ok: bool, duration_ms: int, client: String, error: String = "") -> void:
        var now := Time.get_ticks_msec()
        if not activity.is_empty():
                var last: Dictionary = activity[activity.size() - 1]
                if String(last.get("tool", "")) == method and bool(last.get("ok", true)) == ok and now - int(last.get("_ticks", -100000)) < 600:
                        last["duration_ms"] = maxi(int(last.get("duration_ms", 0)), duration_ms)
                        if String(last.get("client", "")) == "" and client != "":
                                last["client"] = client
                        if error != "" and String(last.get("error", "")) == "":
                                last["error"] = error
                        last["ok"] = ok
                        return
        var entry := {
                "ts": Time.get_datetime_string_from_system(true) + "." + str(Time.get_ticks_msec() % 1000).pad_zeros(3),
                "tool": method,
                "ok": ok,
                "duration_ms": duration_ms,
                "client": client,
                "error": error,
                "_ticks": now,
        }
        activity.append(entry)
        while activity.size() > ACTIVITY_LIMIT:
                activity.pop_front()
        command_started.emit(method, {}, client)
        command_finished.emit(method, ok, duration_ms, error)


## Push one panel event coming from the Go server (activity, task,
## elicitation, ...) or from the editor side.
func emit_event(kind: String, payload: Dictionary) -> void:
        panel_event.emit(kind, payload)
        if kind.begins_with("activity"):
                record_call(
                        String(payload.get("tool", "?")),
                        bool(payload.get("ok", true)),
                        int(payload.get("duration_ms", 0)),
                        String(payload.get("client", "agent")),
                        String(payload.get("error", "")),
                )


## Editor-side log line (panel Log tab).
func log(text: String) -> void:
        log_entry.emit(text)


## Show a question in the panel (panel.elicit) and wait for the human.
## Returns {"action": "accept"|"decline"|"cancel", "content": {...}}.
func elicit(payload: Dictionary) -> Dictionary:
        var id := "%d" % Time.get_ticks_usec()
        var box := {}
        _pending_elicit[id] = box
        elicit_requested.emit(id, payload)
        var deadline := Time.get_ticks_msec() + int(ELICIT_TIMEOUT_S * 1000.0)
        while not box.has("answer") and Time.get_ticks_msec() < deadline:
                await elicit_answered
        var answer: Dictionary = box.get("answer", {"action": "cancel"})
        _pending_elicit.erase(id)
        return answer


## Runtime status coming from the Go server runtime hub.
func set_runtime_status(status: Dictionary) -> void:
        runtime_status.emit(status)


func set_skills(skills: Array) -> void:
        skills_updated.emit(skills)


func set_groups(groups: Array) -> void:
        groups_updated.emit(groups)


func notify_history_changed() -> void:
        history_changed.emit()


## Resolve a pending elicitation (called by the dialog UI).
func answer_elicit(id: String, answer: Dictionary) -> void:
        elicit_answered.emit(id, answer)


## Singleton lookup used by every consumer.
static func instance() -> Node:
        var tree_root := Engine.get_main_loop() as SceneTree
        if tree_root == null:
                return null
        return tree_root.root.get_node_or_null(NodePath("GodotMCPPanelBus"))
