// Package catalog holds the tool catalog: the list of tools exposed to MCP
// clients, their grouping into eager/on-demand groups, and the activation
// state that decides what a client sees in tools/list.
//
// Design rationale:
//
//   - Tools are grouped, and only a small "eager" set is visible until the
//     client activates a group via a discovery tool. This keeps the
//     tools/list payload small for clients that surface every tool to the
//     model.
//   - A search_tools meta-tool ranks tools by keyword so the model can find
//     what it needs without listing hundreds of entries.
package catalog

import (
	"encoding/json"
	"fmt"
	"sort"
	"strings"
	"sync"

	"github.com/reaver961025/godot-mcp-extended/internal/clientio"
	"github.com/reaver961025/godot-mcp-extended/internal/mcp"
)

// ToolEntry is one registered tool.
type ToolEntry struct {
	Name        string
	Title       string
	Description string
	Schema      map[string]any
	Annotations *mcp.ToolAnnotations

	// Group is the on-demand group the tool belongs to. Empty means the tool
	// is always visible ("eager").
	Group string

	// Handler is invoked on tools/call. It receives the raw JSON params.
	Handler func(raw json.RawMessage) (*mcp.CallToolResult, error)

	// SchemaLoader, when set, lazily fetches/refreshes the input schema
	// (used for editor tools whose schema is pulled on demand).
	SchemaLoader func() map[string]any

	// Local marks tools implemented in Go (file tools, meta tools) as
	// opposed to tools forwarded to the Godot addon.
	Local bool

	// TaskSupport declares task augmentation support for the Tasks
	// extension: "optional" (may run async), "required" or "forbidden"
	// (default). Only meaningful when the client opted into tasks.
	TaskSupport string

	// Interactive, when set, receives the client session and the full
	// tools/call envelope instead of plain arguments. Only ask_user uses
	// it: it needs the client channel (elicitation) and per-request _meta
	// (MRTR continuations).
	Interactive func(sess *clientio.Session, fullParams, args json.RawMessage) *mcp.CallToolResult
}

// GroupDef describes an on-demand group of tools.
type GroupDef struct {
	Name        string
	Description string
	Keywords    []string
}

// GroupInfo is group metadata as surfaced by get_status and discover_tools.
type GroupInfo struct {
	Name        string   `json:"name"`
	Description string   `json:"description,omitempty"`
	Keywords    []string `json:"keywords,omitempty"`
	ToolCount   int      `json:"tool_count"`
	Active      bool     `json:"active"`
}

// Registry is the shared, concurrency-safe tool catalog.
type Registry struct {
	mu     sync.RWMutex
	tools  map[string]*ToolEntry
	groups map[string]*GroupDef
	// activeGroups records which on-demand groups a client has activated.
	activeGroups map[string]bool
}

// New creates an empty registry.
func New() *Registry {
	return &Registry{
		tools:        map[string]*ToolEntry{},
		groups:       map[string]*GroupDef{},
		activeGroups: map[string]bool{},
	}
}

// Register adds a tool. It returns an error if the name is already taken;
// first-registered wins, mirroring the toolkit's anti-collision behavior.
func (r *Registry) Register(t *ToolEntry) error {
	if t == nil {
		return fmt.Errorf("nil tool")
	}
	if t.Name == "" {
		return fmt.Errorf("tool name is empty")
	}
	if t.Handler == nil && t.Interactive == nil {
		return fmt.Errorf("tool %s has no handler", t.Name)
	}
	r.mu.Lock()
	defer r.mu.Unlock()
	if _, dup := r.tools[t.Name]; dup {
		return fmt.Errorf("tool %s already registered", t.Name)
	}
	if t.Group != "" {
		if _, ok := r.groups[t.Group]; !ok {
			// Auto-create a bare group so extensions can register into a
			// group that was not declared ahead of time.
			r.groups[t.Group] = &GroupDef{Name: t.Group}
		}
	}
	r.tools[t.Name] = t
	return nil
}

// MustRegister is Register for static registrations; it panics on conflict,
// which is a programming error for built-in tools.
func (r *Registry) MustRegister(t *ToolEntry) {
	if err := r.Register(t); err != nil {
		panic(err)
	}
}

// Unregister removes a tool by name. It is used by the bridge when an
// editor tool changes definition (register replaces unregister+register).
func (r *Registry) Unregister(name string) {
	r.mu.Lock()
	defer r.mu.Unlock()
	delete(r.tools, name)
}

// DeclareGroup registers group metadata (description, keywords).
func (r *Registry) DeclareGroup(g *GroupDef) {
	r.mu.Lock()
	defer r.mu.Unlock()
	if g == nil || g.Name == "" {
		return
	}
	if existing, ok := r.groups[g.Name]; ok {
		if g.Description != "" {
			existing.Description = g.Description
		}
		if len(g.Keywords) > 0 {
			existing.Keywords = g.Keywords
		}
		return
	}
	r.groups[g.Name] = g
}

// Get returns a tool entry by name.
func (r *Registry) Get(name string) (*ToolEntry, bool) {
	r.mu.RLock()
	defer r.mu.RUnlock()
	t, ok := r.tools[name]
	return t, ok
}

// ActivateGroup marks an on-demand group as active: its tools become visible
// in tools/list and callable. It returns false if the group is unknown.
func (r *Registry) ActivateGroup(name string) bool {
	r.mu.Lock()
	defer r.mu.Unlock()
	if _, ok := r.groups[name]; !ok {
		return false
	}
	r.activeGroups[name] = true
	return true
}

// DeactivateGroup hides a previously activated group.
func (r *Registry) DeactivateGroup(name string) {
	r.mu.Lock()
	defer r.mu.Unlock()
	delete(r.activeGroups, name)
}

// ResetGroups deactivates every on-demand group (all, or just the listed ones).
func (r *Registry) ResetGroups(only []string) {
	r.mu.Lock()
	defer r.mu.Unlock()
	if len(only) == 0 {
		r.activeGroups = map[string]bool{}
		return
	}
	for _, name := range only {
		delete(r.activeGroups, name)
	}
}

// IsGroupActive reports whether a group is currently active.
func (r *Registry) IsGroupActive(name string) bool {
	r.mu.RLock()
	defer r.mu.RUnlock()
	return r.activeGroups[name]
}

// VisibleTools returns the tools a client should see in tools/list:
// eager tools plus the tools of every active group, sorted by name.
func (r *Registry) VisibleTools() []mcp.Tool {
	r.mu.RLock()
	defer r.mu.RUnlock()
	out := make([]mcp.Tool, 0, len(r.tools))
	for _, t := range r.tools {
		if t.Group != "" && !r.activeGroups[t.Group] {
			continue
		}
		out = append(out, toolWithExecution(t))
	}
	sort.Slice(out, func(i, j int) bool { return out[i].Name < out[j].Name })
	return out
}

// AllTools returns every registered tool regardless of activation state.
func (r *Registry) AllTools() []mcp.Tool {
	r.mu.RLock()
	defer r.mu.RUnlock()
	out := make([]mcp.Tool, 0, len(r.tools))
	for _, t := range r.tools {
		out = append(out, toolWithExecution(t))
	}
	sort.Slice(out, func(i, j int) bool { return out[i].Name < out[j].Name })
	return out
}

// ListGroups returns metadata for every group sorted by name.
func (r *Registry) ListGroups() []GroupInfo {
	r.mu.RLock()
	defer r.mu.RUnlock()
	out := make([]GroupInfo, 0, len(r.groups))
	for _, g := range r.groups {
		count := 0
		for _, t := range r.tools {
			if t.Group == g.Name {
				count++
			}
		}
		kw := append([]string(nil), g.Keywords...)
		out = append(out, GroupInfo{
			Name:        g.Name,
			Description: g.Description,
			Keywords:    kw,
			ToolCount:   count,
			Active:      r.activeGroups[g.Name],
		})
	}
	sort.Slice(out, func(i, j int) bool { return out[i].Name < out[j].Name })
	return out
}

// Snapshot describes the state of the catalog, used to decide whether to
// notify tools/list_changed after a refresh.
type Snapshot struct {
	// ToolNames is the sorted set of all known tool names.
	ToolNames []string
	// VisibleCount is how many tools the client can see right now.
	VisibleCount int
}

// SnapshotNow captures the current catalog state.
func (r *Registry) SnapshotNow() Snapshot {
	r.mu.RLock()
	defer r.mu.RUnlock()
	names := make([]string, 0, len(r.tools))
	for name := range r.tools {
		names = append(names, name)
	}
	sort.Strings(names)
	visible := 0
	for _, t := range r.tools {
		if t.Group == "" || r.activeGroups[t.Group] {
			visible++
		}
	}
	return Snapshot{ToolNames: names, VisibleCount: visible}
}

// toolWithExecution adds the Tasks extension execution declaration when a
// tool opted into task augmentation.
func toolWithExecution(t *ToolEntry) mcp.Tool {
	tool := mcp.Tool{
		Name:        t.Name,
		Title:       t.Title,
		Description: t.Description,
		InputSchema: t.Schema,
		Annotations: t.Annotations,
	}
	if t.TaskSupport != "" {
		tool.Execution = &mcp.ToolExecution{TaskSupport: t.TaskSupport}
	}
	return tool
}

// ToolNameValid reports whether a name is a legal MCP tool name
// (letters, digits, underscore, hyphen, dot; must start with a letter).
func ToolNameValid(name string) bool {
	if name == "" {
		return false
	}
	for i, c := range name {
		switch {
		case c >= 'a' && c <= 'z', c >= 'A' && c <= 'Z':
		case c >= '0' && c <= '9', c == '_', c == '-', c == '.':
			if i == 0 {
				return false
			}
		default:
			return false
		}
	}
	return true
}

// NormalizeToolName converts a dotted editor method (e.g. "scene.create")
// into a snake_case MCP tool name ("scene_create"), the same projection the
// reference toolkit applies.
func NormalizeToolName(method string) string {
	return strings.ReplaceAll(method, ".", "_")
}
