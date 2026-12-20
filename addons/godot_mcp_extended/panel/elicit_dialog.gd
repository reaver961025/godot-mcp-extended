@tool
extends ConfirmationDialog
## One pending elicitation rendered as a dialog. Built from the payload
## produced by ask_user / panel.elicit:
##   {message, kind: confirm|text|choice, choices, default, title}
## The answer flows back through the bus (answer_elicit) with the MCP
## three-action model: accept / decline / cancel.

var elicit_id := ""
var payload: Dictionary = {}
var bus: Node = null
var _answered := false

var _input: Control = null
var _choice_box: OptionButton = null
var _text_box: LineEdit = null
var _check_box: CheckBox = null


func _ready() -> void:
        title = str(payload.get("title", "El agente pregunta"))
        var message := str(payload.get("message", ""))
        # Dialog sizing
        min_size = Vector2(420, 140)

        var box := VBoxContainer.new()
        add_child(box)

        var msg := Label.new()
        msg.text = message
        msg.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
        msg.custom_minimum_size = Vector2(380, 0)
        box.add_child(msg)

        var desc := str(payload.get("description", ""))
        if desc != "":
                var dl := Label.new()
                dl.text = desc
                dl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
                dl.modulate = Color(1, 1, 1, 0.7)
                box.add_child(dl)

        var kind := str(payload.get("kind", "confirm"))
        match kind:
                "choice":
                        _choice_box = OptionButton.new()
                        var choices: Array = payload.get("choices", ["sí", "no"])
                        for c in choices:
                                _choice_box.add_item(String(c))
                        var def: Variant = payload.get("default", "")
                        if def is String and (def as String) != "":
                                for i in _choice_box.item_count:
                                        if _choice_box.get_item_text(i) == def:
                                                _choice_box.select(i)
                                                break
                        box.add_child(_choice_box)
                        _input = _choice_box
                "text":
                        _text_box = LineEdit.new()
                        var def: Variant = payload.get("default", "")
                        if def != null:
                                _text_box.text = str(def)
                        _text_box.custom_minimum_size = Vector2(380, 28)
                        box.add_child(_text_box)
                        _input = _text_box
                _:
                        _check_box = CheckBox.new()
                        _check_box.text = "Confirmar"
                        _check_box.button_pressed = bool(payload.get("default", false))
                        box.add_child(_check_box)
                        _input = _check_box

        ok_button_text = "Aceptar"
        add_button("Rechazar", false).pressed.connect(_on_decline)
        get_cancel_button().text = "Cancelar"
        confirmed.connect(_on_accept)
        canceled.connect(_on_cancel)


func _answer(action: String, content: Dictionary) -> void:
        if _answered:
                return
        _answered = true
        if bus != null:
                bus.call("answer_elicit", elicit_id, {"action": action, "content": content})
        queue_free()


func _collect() -> Dictionary:
        if _check_box != null:
                return {"answer": _check_box.button_pressed}
        if _text_box != null:
                return {"answer": _text_box.text}
        if _choice_box != null:
                return {"answer": _choice_box.get_item_text(_choice_box.selected)}
        return {}


func _on_accept() -> void:
        _answer("accept", _collect())


func _on_decline() -> void:
        _answer("decline", {})


func _on_cancel() -> void:
        _answer("cancel", {})
