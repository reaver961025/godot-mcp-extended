@tool
class_name MCPAudioSuite
extends MCPExtension
## Audio bus tools over the AudioServer singleton (the same state the editor's
## Audio dock shows). All tools live in the "audio" on-demand group; call
## audio_save_layout to persist the layout to default_bus_layout.tres.


const GROUP := "audio"


func register(registry: MCPToolRegistry, _server: Node) -> void:
	var g := func(desc: String) -> MCPToolOptions:
		return MCPToolOptions.new().with_description(desc).with_group(GROUP,
			"Audio bus tools: buses, volume, effects and layout persistence",
			["audio", "bus", "sound", "volume", "effect", "mixer"])

	registry.add("audio.get_buses", _get_buses, g.call("List audio buses with volume, solo/mute/bypass flags, sends and effects.").mark_read_only())
	registry.add("audio.add_bus", _add_bus, g.call("Add an audio bus (optionally at a given index) and name it.")
		.with_schema({"type": "object", "properties": {
			"name": {"type": "string"}, "at": {"type": "integer", "description": "Insert position (default: last)"},
			"send": {"type": "string", "description": "Target bus name (default Master)"}}}))
	registry.add("audio.set_bus", _set_bus, g.call("Update a bus: name, volume_db, solo, mute, bypass_fx or send target.")
		.with_schema({"type": "object", "properties": {
			"bus": {"type": "string", "description": "Bus name or index"},
			"name": {"type": "string"}, "volume_db": {"type": "number"},
			"solo": {"type": "boolean"}, "mute": {"type": "boolean"},
			"bypass_fx": {"type": "boolean"}, "send": {"type": "string"}}}))
	registry.add("audio.add_effect", _add_effect, g.call("Add an audio effect to a bus by class name (e.g. AudioEffectReverb, AudioEffectDelay, AudioEffectCompressor).")
		.with_schema({"type": "object", "properties": {
			"bus": {"type": "string"}, "effect": {"type": "string"}},
			"required": ["bus", "effect"]}))
	registry.add("audio.remove_effect", _remove_effect, g.call("Remove an effect from a bus by index.").mark_destructive()
		.with_schema({"type": "object", "properties": {
			"bus": {"type": "string"}, "effect_index": {"type": "integer"}},
			"required": ["bus", "effect_index"]}))
	registry.add("audio.remove_bus", _remove_bus, g.call("Remove an audio bus by name or index. Other buses sending to it are redirected to Master; the Master bus cannot be removed. Remember audio.save_layout to persist.")
		.mark_destructive().with_schema({"type": "object", "properties": {
			"bus": {"type": "string", "description": "Bus name or index"}},
			"required": ["bus"]}))
	registry.add("audio.save_layout", _save_layout, g.call("Persist the current bus layout to default_bus_layout.tres (referenced from project settings).")
		.with_schema({"type": "object", "properties": {"path": {"type": "string", "default": "res://default_bus_layout.tres"}}}))


func _bus_index(params: Dictionary) -> int:
	var b = params.get("bus", "Master")
	if typeof(b) == TYPE_INT or (typeof(b) == TYPE_FLOAT):
		return int(b)
	return AudioServer.get_bus_index(String(b))


func _effects_summary(bus: int) -> Array:
	var out := []
	for i in AudioServer.get_bus_effect_count(bus):
		var fx := AudioServer.get_bus_effect(bus, i)
		out.append({"index": i, "class": fx.get_class(), "enabled": AudioServer.is_bus_effect_enabled(bus, i)})
	return out


func _bus_summary(i: int) -> Dictionary:
	return {
		"index": i,
		"name": AudioServer.get_bus_name(i),
		"volume_db": AudioServer.get_bus_volume_db(i),
		"solo": AudioServer.is_bus_solo(i),
		"mute": AudioServer.is_bus_mute(i),
		"bypass_fx": AudioServer.is_bus_bypassing_effects(i),
		"send": AudioServer.get_bus_send(i),
		"channels": AudioServer.get_bus_channels(i),
		"effects": _effects_summary(i),
	}


func _get_buses(_params: Dictionary) -> Dictionary:
	var buses := []
	for i in AudioServer.get_bus_count():
		buses.append(_bus_summary(i))
	return {"success": true, "buses": buses}


func _add_bus(params: Dictionary) -> Dictionary:
	var at := int(params.get("at", -1))
	AudioServer.add_bus(at)
	var index := AudioServer.get_bus_count() - 1 if at < 0 else at
	if params.has("name"):
		AudioServer.set_bus_name(index, String(params["name"]))
	else:
		AudioServer.set_bus_name(index, "NewBus%d" % index)
	if params.has("send"):
		AudioServer.set_bus_send(index, String(params["send"]))
	return {"success": true, "bus": _bus_summary(index)}


func _set_bus(params: Dictionary) -> Dictionary:
	var index := _bus_index(params)
	if index < 0 or index >= AudioServer.get_bus_count():
		return {"success": false, "error": "bus not found", "code": "NOT_FOUND"}
	if params.has("name"):
		AudioServer.set_bus_name(index, String(params["name"]))
	if params.has("volume_db"):
		AudioServer.set_bus_volume_db(index, float(params["volume_db"]))
	if params.has("solo"):
		AudioServer.set_bus_solo(index, bool(params["solo"]))
	if params.has("mute"):
		AudioServer.set_bus_mute(index, bool(params["mute"]))
	if params.has("bypass_fx"):
		AudioServer.set_bus_bypass_effects(index, bool(params["bypass_fx"]))
	if params.has("send"):
		AudioServer.set_bus_send(index, String(params["send"]))
	return {"success": true, "bus": _bus_summary(index)}


func _add_effect(params: Dictionary) -> Dictionary:
	var index := _bus_index(params)
	if index < 0 or index >= AudioServer.get_bus_count():
		return {"success": false, "error": "bus not found", "code": "NOT_FOUND"}
	var effect_name := String(params.get("effect", ""))
	if not ClassDB.class_exists(effect_name) or not ClassDB.is_parent_class(effect_name, "AudioEffect"):
		return {"success": false, "error": "not an AudioEffect class: %s" % effect_name, "code": "UNKNOWN_CLASS"}
	var fx: AudioEffect = ClassDB.instantiate(effect_name)
	AudioServer.add_bus_effect(index, fx)
	var at := AudioServer.get_bus_effect_count(index) - 1
	return {"success": true, "bus": AudioServer.get_bus_name(index), "effect": _effects_summary(index)[at]}


func _remove_effect(params: Dictionary) -> Dictionary:
	var index := _bus_index(params)
	if index < 0 or index >= AudioServer.get_bus_count():
		return {"success": false, "error": "bus not found", "code": "NOT_FOUND"}
	var fx_index := int(params.get("effect_index", -1))
	if fx_index < 0 or fx_index >= AudioServer.get_bus_effect_count(index):
		return {"success": false, "error": "effect index out of range", "code": "INVALID_PARAMS"}
	AudioServer.remove_bus_effect(index, fx_index)
	return {"success": true, "bus": AudioServer.get_bus_name(index), "effects": _effects_summary(index)}


func _remove_bus(params: Dictionary) -> Dictionary:
	var index := _bus_index(params)
	if index < 0 or index >= AudioServer.get_bus_count():
		return {"success": false, "error": "bus not found: %s" % String(params.get("bus", "")), "code": "NOT_FOUND"}
	if index == 0:
		return {"success": false, "error": "the Master bus cannot be removed", "code": "INVALID_PARAMS"}
	var bus_name := AudioServer.get_bus_name(index)
	# Buses sending to the removed one would point at a dead bus; Godot does
	# not rewrite their send, so redirect them to Master before removing.
	var redirected: Array = []
	for i in AudioServer.get_bus_count():
		if i != index and AudioServer.get_bus_send(i) == bus_name:
			AudioServer.set_bus_send(i, "Master")
			redirected.append(AudioServer.get_bus_name(i))
	AudioServer.remove_bus(index)
	return {"success": true, "removed": bus_name, "redirected_to_master": redirected,
		"buses": AudioServer.get_bus_count()}


func _save_layout(params: Dictionary) -> Dictionary:
	var layout := AudioBusLayout.new()
	for i in AudioServer.get_bus_count():
		var p := "bus/%d" % i
		layout.set(p + "/solo", AudioServer.is_bus_solo(i))
		layout.set(p + "/mute", AudioServer.is_bus_mute(i))
		layout.set(p + "/bypass_fx", AudioServer.is_bus_bypassing_effects(i))
		layout.set(p + "/volume_db", AudioServer.get_bus_volume_db(i))
		layout.set(p + "/send", AudioServer.get_bus_send(i))
		for e in AudioServer.get_bus_effect_count(i):
			layout.set("%s/effect/%d/effect" % [p, e], AudioServer.get_bus_effect(i, e))
			layout.set("%s/effect/%d/enabled" % [p, e], AudioServer.is_bus_effect_enabled(i, e))
	var path := String(params.get("path", "res://default_bus_layout.tres"))
	var err := ResourceSaver.save(layout, path)
	if err != OK:
		return {"success": false, "error": "save failed (code %d)" % err, "code": "SAVE_FAILED"}
	if not ProjectSettings.has_setting("audio/buses/default_bus_layout"):
		ProjectSettings.set_setting("audio/buses/default_bus_layout", path)
		ProjectSettings.save_custom(ProjectSettings.globalize_path("res://project.godot"))
	return {"success": true, "saved": path, "buses": AudioServer.get_bus_count()}
