package tools

import (
	"context"
	"encoding/json"
	"time"

	"github.com/reaver961025/godot-mcp-extended/internal/bridge"
	"github.com/reaver961025/godot-mcp-extended/internal/catalog"
	"github.com/reaver961025/godot-mcp-extended/internal/mcp"
	"github.com/reaver961025/godot-mcp-extended/internal/runtimehub"
)

// RegisterRuntimeTools registers the "runtime" on-demand group: tools that
// control the RUNNING game. The game connects to the runtime hub through a
// small autoload agent, so these calls reach a live game process — no editor
// needed once the game is up. runtime_install/runtime_uninstall are the two
// bootstrap tools and are forwarded to the editor bridge instead.
func RegisterRuntimeTools(reg *catalog.Registry, hub *runtimehub.Hub, projectPath string, editor *bridge.Hub) {
	reg.DeclareGroup(&catalog.GroupDef{
		Name: "runtime",
		Description: "Control the running game: scene tree, node properties, method calls, " +
			"signals, input injection, freeze/step, screenshot and GDScript eval. " +
			"Bootstrap with runtime_install (forwards to the editor's runtime_agent.install, " +
			"which adds the autoload agent), then start the game.",
		Keywords: []string{"runtime", "game", "playing", "input", "pause", "screenshot", "debug"},
	})

	call := func(name, desc, method string, timeout time.Duration, schema map[string]any, opts ...func(*catalog.ToolEntry)) {
		entry := &catalog.ToolEntry{
			Name:        name,
			Title:       name,
			Description: desc,
			Schema:      schema,
			Annotations: &mcp.ToolAnnotations{Title: method},
			Group:       "runtime",
			Handler: func(raw json.RawMessage) (*mcp.CallToolResult, error) {
				params := map[string]any{}
				if len(raw) > 0 {
					if err := json.Unmarshal(raw, &params); err != nil {
						return mcp.ErrorResult("invalid arguments: " + err.Error()), nil
					}
				}
				ctx, cancel := contextWithTimeout(timeout)
				defer cancel()
				result, err := hub.Call(ctx, projectPath, method, params)
				if err != nil {
					return mcp.ErrorResult("runtime call failed: " + err.Error()), nil
				}
				return wrapJSON(result), nil
			},
		}
		for _, o := range opts {
			o(entry)
		}
		reg.MustRegister(entry)
	}

	hintNoScene := "path is a NodePath inside the running scene tree, e.g. \"Player\" or \"UI/HealthBar\""

	objSchema := func(props map[string]any, required ...string) map[string]any {
		s := map[string]any{
			"type":       "object",
			"properties": props,
		}
		if len(required) > 0 {
			req := make([]any, len(required))
			for i, r := range required {
				req[i] = r
			}
			s["required"] = req
		}
		return s
	}

	// ---- bootstrap (forwarded to the editor bridge) --------------------
	bootstrap := func(name, desc, editorMethod string, opts ...func(*catalog.ToolEntry)) {
		entry := &catalog.ToolEntry{
			Name:        name,
			Title:       name,
			Description: desc,
			Schema:      objSchema(map[string]any{}),
			Annotations: &mcp.ToolAnnotations{Title: editorMethod},
			Group:       "runtime",
			Handler: func(raw json.RawMessage) (*mcp.CallToolResult, error) {
				return editor.Forward(editorMethod, raw)
			},
		}
		for _, o := range opts {
			o(entry)
		}
		reg.MustRegister(entry)
	}

	bootstrap("runtime_install",
		"Add the GodotMCPRuntime autoload agent to the project (via the editor addon). "+
			"After this, every game run (F5 or scene.run) connects to the runtime hub automatically. "+
			"The agent only runs inside the game and idles harmlessly when the MCP server is off.",
		"runtime_agent.install")
	bootstrap("runtime_uninstall",
		"Remove the GodotMCPRuntime autoload from the project (via the editor addon). Destructive.",
		"runtime_agent.uninstall")

	// ---- live game tools ------------------------------------------------
	call("runtime_ping", "Check the runtime channel: returns godot version, pid, current scene, paused state and FPS of the RUNNING game.",
		"ping", 5*time.Second, objSchema(map[string]any{}), markReadOnly)

	call("runtime_get_tree", "Serialize the live scene tree of the running game (name, class, path, children).",
		"get_tree", 10*time.Second,
		objSchema(map[string]any{
			"max_depth":  map[string]any{"type": "integer", "description": "Max tree depth (default 12)."},
			"max_nodes":  map[string]any{"type": "integer", "description": "Max nodes serialized (default 2000)."},
			"from":       map[string]any{"type": "string", "description": "Subtree root NodePath (default: current scene)."},
		}), markReadOnly)

	call("runtime_get_node", "Read properties of a node in the running game. Without `properties`, all simple-typed properties are returned.",
		"get_node", 5*time.Second,
		objSchema(map[string]any{
			"path":       map[string]any{"type": "string", "description": hintNoScene},
			"properties": map[string]any{"type": "array", "items": map[string]any{"type": "string"}, "description": "Property names to read (default: all simple ones)."},
		}, "path"), markReadOnly)

	call("runtime_set_node", "Set a property on a node of the running game. Vector/color values as {\"x\":..,\"y\":..} / {\"r\":..,\"g\":..,\"b\":..,\"a\":..} dicts.",
		"set_node", 5*time.Second,
		objSchema(map[string]any{
			"path":     map[string]any{"type": "string"},
			"property": map[string]any{"type": "string"},
			"value":    map[string]any{"description": "JSON value; x/y(/z) dicts become Vector2/3, r/g/b(/a) becomes Color."},
		}, "path", "property", "value"))

	call("runtime_call_method", "Call a method on a node of the running game and return its result.",
		"call_method", 15*time.Second,
		objSchema(map[string]any{
			"path":   map[string]any{"type": "string"},
			"method": map[string]any{"type": "string"},
			"args":   map[string]any{"type": "array", "description": "Positional arguments (decoded like `value`)."},
		}, "path", "method"))

	call("runtime_emit_signal", "Emit a signal on a node of the running game with the given arguments.",
		"emit_signal", 5*time.Second,
		objSchema(map[string]any{
			"path":   map[string]any{"type": "string"},
			"signal": map[string]any{"type": "string"},
			"args":   map[string]any{"type": "array"},
		}, "path", "signal"))

	call("runtime_input", "Inject input into the running game. One of: {\"type\":\"key\",\"key\":\"X\",\"pressed\":true,...modifiers}, {\"type\":\"mouse_button\",\"button_index\":1,\"position\":{\"x\":..,\"y\":..},\"pressed\":true}, {\"type\":\"mouse_motion\",\"position\":{...},\"relative\":{...}}, {\"type\":\"action\",\"action\":\"jump\",\"pressed\":true,\"strength\":1.0}.",
		"input", 5*time.Second,
		objSchema(map[string]any{
			"event": map[string]any{"type": "object", "description": "Input event spec (see description)."},
		}, "event"))

	call("runtime_freeze", "Pause the running game (SceneTree.paused). Nodes with PROCESS_MODE_ALWAYS (UI, the agent itself) keep running.",
		"freeze", 5*time.Second, objSchema(map[string]any{}))

	call("runtime_unfreeze", "Resume a paused game.", "unfreeze", 5*time.Second, objSchema(map[string]any{}))

	call("runtime_step", "Advance a frozen game exactly one rendered frame and re-freeze. Fails when the game is not frozen.",
		"step", 10*time.Second, objSchema(map[string]any{}))

	call("runtime_screenshot", "Capture the running game's viewport as PNG (base64, optionally saved to output_path). Fails gracefully in headless runs.",
		"screenshot", 15*time.Second,
		objSchema(map[string]any{
			"output_path": map[string]any{"type": "string", "description": "Absolute or user:// path to also save the PNG."},
		}), markReadOnly)

	call("runtime_eval", "Run a GDScript snippet inside the running game. The snippet becomes the body of `_run()` on a temporary Node added under the CURRENT SCENE (relative NodePaths resolve from that node: use `../Name` or absolute `/root/Scene/Name`; use `return value` to return a result).",
		"eval", 30*time.Second,
		objSchema(map[string]any{
			"code": map[string]any{"type": "string", "description": "GDScript statements, e.g. `var p = get_node(\"Player\"); return p.position`."},
		}, "code"))
}

// markReadOnly is an entry option setting the readOnly hint.
func markReadOnly(e *catalog.ToolEntry) {
	e.Annotations.ReadOnlyHint = mcp.BoolPtr(true)
}

// contextWithTimeout is a tiny helper to keep the registration table tight.
func contextWithTimeout(d time.Duration) (context.Context, context.CancelFunc) {
	return context.WithTimeout(context.Background(), d)
}

// wrapJSON renders an addon-style envelope as pretty JSON MCP content.
func wrapJSON(result map[string]any) *mcp.CallToolResult {
	raw, _ := json.MarshalIndent(result, "", "  ")
	return mcp.TextResult(string(raw))
}
