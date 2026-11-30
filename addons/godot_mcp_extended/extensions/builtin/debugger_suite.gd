@tool
class_name MCPDebuggerSuite
extends MCPExtension
## Debugger diagnostics from the editor process: performance counters,
## memory and video memory. Live-GAME debugging runs through the runtime
## tools (runtime_freeze/step/eval) instead.
## All tools live in the "debugger" on-demand group.


const GROUP := "debugger"
const GROUP_DESC := "Debugger diagnostics: editor performance, memory and video memory"
const GROUP_KW := ["debug", "debugger", "performance", "fps", "memory", "video", "monitor", "profiler"]


func register(registry: MCPToolRegistry, _server: Node) -> void:
	var g := func(desc: String) -> MCPToolOptions:
		return MCPToolOptions.new().with_description(desc).with_group(GROUP, GROUP_DESC, GROUP_KW)

	registry.add("debugger.performance", _performance, g.call("Live performance of the editor process: FPS, physics, draw calls, objects, video memory.").mark_read_only()
		.with_schema({"type": "object", "properties": {}}))
	registry.add("debugger.memory", _memory, g.call("Memory of the editor process: physical, free and available RAM from the OS.").mark_read_only()
		.with_schema({"type": "object", "properties": {}}))
	registry.add("debugger.video_memory", _video_memory, g.call("Video memory used by the editor process (0 in headless/no-render contexts).").mark_read_only()
		.with_schema({"type": "object", "properties": {}}))


func _performance(_params: Dictionary) -> Dictionary:
	var perf := {
		"fps": Performance.get_monitor(Performance.TIME_FPS),
		"process_time_ms": Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0,
		"physics_process_time_ms": Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0,
		"draw_calls": Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
		"objects": Performance.get_monitor(Performance.OBJECT_COUNT),
		"nodes": Performance.get_monitor(Performance.OBJECT_NODE_COUNT),
		"orphan_nodes": Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT),
		"video_memory_mb": roundf(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0 * 10) / 10.0,
		"texture_mem_mb": roundf(Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED) / 1048576.0 * 10) / 10.0,
	}
	return MCPDataUtil.ok({"performance": perf, "context": "editor process; for the running game use the runtime tools"})


func _memory(_params: Dictionary) -> Dictionary:
	var m := OS.get_memory_info()
	return MCPDataUtil.ok({
		"physical_mb": roundf(m.get("physical", 0) / 1048576.0),
		"free_mb": roundf(m.get("free", 0) / 1048576.0),
		"available_mb": roundf(m.get("available", 0) / 1048576.0),
		"static_memory_mb": roundf(OS.get_static_memory_usage() / 1048576.0),
		"context": "editor process",
	})


func _video_memory(_params: Dictionary) -> Dictionary:
	var bytes := float(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED))
	return MCPDataUtil.ok({
		"video_memory_mb": roundf(bytes / 1048576.0 * 10) / 10.0,
		"note": "0 is expected in headless runs (dummy renderer)",
	})
