// Package bridge contains the WebSocket client that talks to the Godot
// editor addon. hub.go orchestrates the connection lifecycle and the tool
// catalog projection: editor tools are registered with their schemas,
// refreshed via the refresh hook, and forwarded on tools/call.
package bridge

import (
	"context"
	"encoding/json"
	"fmt"
	"log"
	"sync"
	"time"

	"github.com/reaver961025/godot-mcp-extended/internal/catalog"
	"github.com/reaver961025/godot-mcp-extended/internal/mcp"
	"github.com/reaver961025/godot-mcp-extended/internal/skills"
)

// Hub owns the bridge connection and projects editor tools into the
// registry. It also relays server→editor panel events (activity, skills,
// groups, runtime status) and editor→server notifications
// (mcp.catalog_changed) so both sides stay in sync in real time.
type Hub struct {
	mu     sync.Mutex
	bridge *Bridge
	reg    *catalog.Registry

	// projectPath is the Godot project this hub serves.
	projectPath string

	// onListChanged is invoked when the catalog changes.
	onListChanged func()

	// skills exposes the Skills extension listing pushed to the panel.
	skills *skills.Registry

	// callTimeout bounds each forwarded tool call.
	callTimeout time.Duration
}

// NewHub creates a hub for a project. It does not connect yet.
func NewHub(reg *catalog.Registry, projectPath string, onListChanged func(), sk *skills.Registry) *Hub {
	return &Hub{
		reg:           reg,
		projectPath:   projectPath,
		onListChanged: onListChanged,
		skills:        sk,
		callTimeout:   120 * time.Second,
	}
}

// AttachPanelEvents wires the editor→server notification path and pushes
// the first skills/groups snapshots once the bridge is live.
func (h *Hub) AttachPanelEvents() {
	h.mu.Lock()
	b := h.bridge
	h.mu.Unlock()
	if b == nil {
		return
	}
	b.SetNotificationHandler(func(method string, params map[string]any) {
		switch method {
		case "mcp.catalog_changed":
			// The editor panel toggled extensions / hot-reloaded: re-pull
			// the catalog and tell MCP clients via tools/list_changed.
			go func() {
				if err := h.Refresh(); err != nil {
					log.Printf("panel: catalog refresh after change: %v", err)
				}
			}()
		case "mcp.extensions_changed":
			// Extension enable/disable state changed in the panel.
			if h.onListChanged != nil {
				// The catalog refresh above handles the tool list; this is
				// informational only.
			}
		}
	})
	h.PushSkillsSnapshot()
	h.PushGroupsSnapshot()
}

// PushSkillsSnapshot sends the skills listing to the editor panel.
func (h *Hub) PushSkillsSnapshot() {
	h.mu.Lock()
	b := h.bridge
	sk := h.skills
	h.mu.Unlock()
	if b == nil || sk == nil {
		return
	}
	list := []map[string]any{}
	for _, s := range sk.List() {
		name, _ := s.FrontMatter["name"].(string)
		if name == "" {
			name = s.Name
		}
		desc, _ := s.FrontMatter["description"].(string)
		list = append(list, map[string]any{
			"name":        name,
			"description": desc,
			"source":      s.Source,
			"uri":         fmt.Sprintf("skill://%s/SKILL.md", s.Name),
			"files":       len(s.Files),
		})
	}
	_ = b.Notify("mcp.skills", map[string]any{"skills": list})
}

// PushGroupsSnapshot sends the group catalog + activation state to the
// editor panel.
func (h *Hub) PushGroupsSnapshot() {
	h.mu.Lock()
	b := h.bridge
	reg := h.reg
	h.mu.Unlock()
	if b == nil {
		return
	}
	groups := []map[string]any{}
	for _, g := range reg.ListGroups() {
		groups = append(groups, map[string]any{
			"name":        g.Name,
			"description": g.Description,
			"keywords":    g.Keywords,
			"tools":       g.ToolCount,
			"active":      g.Active,
		})
	}
	_ = b.Notify("mcp.groups", map[string]any{"groups": groups})
}

// PushRuntimeStatus relays the runtime hub status to the editor panel.
func (h *Hub) PushRuntimeStatus(status map[string]any) {
	h.mu.Lock()
	b := h.bridge
	h.mu.Unlock()
	if b == nil {
		return
	}
	_ = b.Notify("mcp.runtime_status", status)
}

// NotifyPanel relays a raw panel event to the editor.
func (h *Hub) NotifyPanel(event string, payload map[string]any) {
	h.mu.Lock()
	b := h.bridge
	h.mu.Unlock()
	if b == nil {
		return
	}
	_ = b.Notify(event, payload)
}

// ElicitPanel shows a question in the editor panel (panel.elicit) and
// returns the human's answer.
func (h *Hub) ElicitPanel(ctx context.Context, params map[string]any) (map[string]any, error) {
	h.mu.Lock()
	b := h.bridge
	h.mu.Unlock()
	if b == nil {
		return nil, fmt.Errorf("editor not connected")
	}
	return b.Call(ctx, "panel.elicit", params)
}

// Connect finds a running editor instance and connects. It returns an error
// when no editor is running; the server keeps working with local tools.
func (h *Hub) Connect(ctx context.Context) error {
	b, err := ConnectToProject(ctx, h.projectPath)
	if err != nil {
		return err
	}
	h.mu.Lock()
	h.bridge = b
	h.mu.Unlock()
	return nil
}

// Status implements tools.StatusProvider.
func (h *Hub) Status() map[string]any {
	h.mu.Lock()
	defer h.mu.Unlock()
	out := map[string]any{
		"editor_connected": h.bridge != nil && h.bridge.EnsureConnected() == nil,
		"project_path":     h.projectPath,
	}
	if h.bridge != nil {
		out["editor_address"] = h.bridge.addr
	}
	return out
}

// GodotVersion returns the engine version of the connected editor ("" when
// the editor bridge is not connected).
func (h *Hub) GodotVersion() string {
	h.mu.Lock()
	b := h.bridge
	h.mu.Unlock()
	if b == nil {
		return ""
	}
	if b.EnsureConnected() != nil {
		return ""
	}
	return b.GodotVersion()
}

// Refresh implements the refresh_tools hook: it re-pulls the tool list from
// the editor and (re)registers editor tools, then declares group metadata.
func (h *Hub) Refresh() error {
	h.mu.Lock()
	b := h.bridge
	h.mu.Unlock()
	if b == nil {
		// Try to (re)connect: the editor may have been started after the
		// server launched.
		ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
		defer cancel()
		if err := h.Connect(ctx); err != nil {
			return fmt.Errorf("no editor bridge: %w", err)
		}
		h.mu.Lock()
		b = h.bridge
		h.mu.Unlock()
	}

	ctx, cancel := context.WithTimeout(context.Background(), 150*time.Second)
	defer cancel()
	// Ask the editor to re-run its extension load before pulling: editor
	// boots on addon-heavy projects can be cancelled mid-load by script
	// reloads, leaving the editor registry with builtin commands only. The
	// editor-side refresh clears and re-loads every suite, repairing the
	// registry; ignore errors so older addons without the command still
	// serve their cached tool list.
	refCtx, refCancel := context.WithTimeout(ctx, 120*time.Second)
	_, _ = b.Call(refCtx, "refresh", map[string]any{})
	refCancel()

	result, err := b.Call(ctx, "tools.list", map[string]any{"include_schema": true})
	if err != nil {
		return fmt.Errorf("tools.list failed: %w", err)
	}
	toolsRaw, ok := result["tools"]
	if !ok {
		return fmt.Errorf("tools.list returned no tools field")
	}
	toolList, err := decodeToolList(toolsRaw)
	if err != nil {
		return err
	}

	registered := 0
	for _, t := range toolList {
		if err := h.registerEditorTool(t); err != nil {
			log.Printf("bridge: register editor tool %s: %v", t.Method, err)
			continue
		}
		registered++
	}

	// Record group metadata when the editor sends it.
	if groupsRaw, ok := result["groups"]; ok {
		if groups, err := decodeGroups(groupsRaw); err == nil {
			for _, g := range groups {
				h.reg.DeclareGroup(&catalog.GroupDef{
					Name:        g.Name,
					Description: g.Description,
					Keywords:    g.Keywords,
				})
			}
		}
	}

	if h.onListChanged != nil {
		h.onListChanged()
	}
	h.PushSkillsSnapshot()
	h.PushGroupsSnapshot()
	log.Printf("bridge: refreshed %d editor tools", registered)
	return nil
}

// editorToolMeta is one entry of the editor's tools.list response.
type editorToolMeta struct {
	Method      string         `json:"method"`
	Description string         `json:"description"`
	Group       string         `json:"group"`
	Schema      map[string]any `json:"schema"`
	Annotations *struct {
		ReadOnly    bool `json:"readOnly"`
		Destructive bool `json:"destructive"`
		Idempotent  bool `json:"idempotent"`
	} `json:"annotations"`
}

func decodeToolList(raw any) ([]editorToolMeta, error) {
	data, err := json.Marshal(raw)
	if err != nil {
		return nil, err
	}
	var list []editorToolMeta
	if err := json.Unmarshal(data, &list); err != nil {
		return nil, fmt.Errorf("decode tools: %w", err)
	}
	return list, nil
}

type editorGroupMeta struct {
	Name        string   `json:"name"`
	Description string   `json:"description"`
	Keywords    []string `json:"keywords"`
}

func decodeGroups(raw any) ([]editorGroupMeta, error) {
	data, err := json.Marshal(raw)
	if err != nil {
		return nil, err
	}
	var list []editorGroupMeta
	if err := json.Unmarshal(data, &list); err != nil {
		return nil, fmt.Errorf("decode groups: %w", err)
	}
	return list, nil
}

// registerEditorTool registers (or updates) one editor tool. Local tools
// always win over an editor tool with the same projected name.
func (h *Hub) registerEditorTool(t editorToolMeta) error {
	name := catalog.NormalizeToolName(t.Method)
	if !catalog.ToolNameValid(name) {
		return fmt.Errorf("invalid tool name %q", name)
	}

	// Forward the call through the hub, reusing the live bridge. The
	// closure captures the dotted editor method (e.g. "scene.get_tree");
	// the MCP name may contain underscores that must survive the mapping.
	forward := func(raw json.RawMessage) (*mcp.CallToolResult, error) {
		return h.Forward(t.Method, raw)
	}

	h.mu.Lock()
	defer h.mu.Unlock()
	if existing, ok := h.reg.Get(name); ok && existing.Local {
		// Local tools win over editor tools with the same name.
		return fmt.Errorf("editor tool %s collides with a local tool", name)
	}

	annotations := &mcp.ToolAnnotations{Title: t.Method}
	if t.Annotations != nil {
		annotations.ReadOnlyHint = mcp.BoolPtr(t.Annotations.ReadOnly)
		annotations.DestructiveHint = mcp.BoolPtr(t.Annotations.Destructive)
		annotations.IdempotentHint = mcp.BoolPtr(t.Annotations.Idempotent)
	}

	// When the editor delivered a schema, use it; otherwise leave a
	// permissive placeholder (the editor delivers schemas eagerly in
	// tools.list).
	schema := t.Schema
	if len(schema) == 0 {
		schema = map[string]any{
			"type":       "object",
			"properties": map[string]any{},
		}
	}
	entry := &catalog.ToolEntry{
		Name:        name,
		Title:       t.Method,
		Description: t.Description,
		Schema:      schema,
		Annotations: annotations,
		Group:       t.Group,
		// Editor work (imports, scene saves, batch edits) can run long;
		// task augmentation is allowed when the client opted into Tasks.
		TaskSupport: mcp.TaskSupportOptional,
		Handler:     forward,
	}
	// Register (or replace) the entry. Replace semantics keep hot-reload
	// working: an editor tool may have changed description or group.
	h.reg.Unregister(name)
	if err := h.reg.Register(entry); err != nil {
		return err
	}
	return nil
}

// Forward relays a tool call to the editor addon and wraps the result as
// MCP content.
func (h *Hub) Forward(tool string, raw json.RawMessage) (*mcp.CallToolResult, error) {
	h.mu.Lock()
	b := h.bridge
	h.mu.Unlock()
	if b == nil {
		return mcp.ErrorResult("godot editor is not connected — start the editor with the godot_mcp_extended addon enabled, then call refresh_tools"), nil
	}

	params := map[string]any{}
	if len(raw) > 0 {
		if err := json.Unmarshal(raw, &params); err != nil {
			return mcp.ErrorResult("invalid arguments: " + err.Error()), nil
		}
	}
	ctx, cancel := context.WithTimeout(context.Background(), h.callTimeout)
	defer cancel()
	result, err := b.Call(ctx, tool, params)
	if err != nil {
		return mcp.ErrorResult("editor call failed: " + err.Error()), nil
	}

	// Wrap the addon envelope into MCP content as pretty JSON.
	rawEnvelope, _ := json.MarshalIndent(result, "", "  ")
	return mcp.TextResult(string(rawEnvelope)), nil
}

// EnsureCatalog loads the editor catalog once at server start (best
// effort; failures are logged, not fatal, so local tools still work).
func (h *Hub) EnsureCatalog() {
	if err := h.Refresh(); err != nil {
		log.Printf("bridge: initial catalog load skipped: %v", err)
	}
}
