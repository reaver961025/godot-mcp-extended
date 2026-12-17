// Package tools contains the server-side meta tools (search_tools,
// discover_tools, refresh_tools, get_status) and the local file tools that
// work without a running editor. Meta tools are always visible regardless
// of group activation.
package tools

import (
	"encoding/json"
	"fmt"
	"sort"
	"strings"

	"github.com/reaver961025/godot-mcp-extended/internal/catalog"
	"github.com/reaver961025/godot-mcp-extended/internal/mcp"
)

// SearchToolsParams are the arguments of search_tools.
type SearchToolsParams struct {
	Query string `json:"query"`
	Limit int    `json:"limit,omitempty"`
}

// DiscoverToolsParams are the arguments of discover_tools.
type DiscoverToolsParams struct {
	// Request is one or more group names or keywords, either as a list or a
	// single space-separated string.
	Request any `json:"request"`
	// Activate marks matching groups as active (default true). When false,
	// discover_tools only reports what would activate.
	Activate *bool `json:"activate,omitempty"`
	// Reset deactivates all (or the listed) groups before applying Request.
	Reset any `json:"reset,omitempty"`
}

// StatusProvider supplies connection state for get_status.
type StatusProvider interface {
	Status() map[string]any
}

// Refresher is implemented by the bridge hub to re-pull the catalog.
type Refresher interface {
	Refresh() error
}

// refreshHook is set by the server so refresh_tools can trigger a catalog
// re-pull; kept as a package var to avoid an import cycle with the bridge.
var refreshHook func() error

// interactiveStatus, when set, enriches get_status with the interactive
// capabilities of the current build (skills count, editor panel link).
var interactiveStatus func() map[string]any

// SetInteractiveStatus wires the get_status enrichment.
func SetInteractiveStatus(fn func() map[string]any) { interactiveStatus = fn }

// SetRefreshHook wires the bridge refresh into refresh_tools.
func SetRefreshHook(hook func() error) { refreshHook = hook }

// RegisterMetaTools registers the four meta tools. They are registered as
// eager (no group).
func RegisterMetaTools(reg *catalog.Registry, status StatusProvider, onListChanged func()) {
	// ---- search_tools -------------------------------------------------
	reg.MustRegister(&catalog.ToolEntry{
		Name:  "search_tools",
		Title: "Search tools",
		Description: "Search the tool catalog by keyword. Returns ranked tool names, their " +
			"required parameters and their group. Tools in inactive groups show their group; " +
			"call discover_tools to activate a group before using its tools.",
		Schema: map[string]any{
			"type": "object",
			"properties": map[string]any{
				"query": map[string]any{
					"type":        "string",
					"description": "Keywords to search for (space-separated, all must match).",
				},
				"limit": map[string]any{
					"type":        "integer",
					"description": "Maximum results to return (default 25).",
				},
			},
			"required": []any{"query"},
		},
		Annotations: &mcp.ToolAnnotations{
			ReadOnlyHint: mcp.BoolPtr(true),
		},
		Handler: func(raw json.RawMessage) (*mcp.CallToolResult, error) {
			var p SearchToolsParams
			p.Limit = 25
			if len(raw) > 0 {
				if err := json.Unmarshal(raw, &p); err != nil {
					return mcp.ErrorResult("invalid params: " + err.Error()), nil
				}
			}
			results := reg.Search(p.Query, p.Limit)
			total := len(reg.Search(p.Query, 1000000))
			text := catalog.FormatSearchResults(p.Query, results, total)
			return mcp.TextResult(text), nil
		},
	})

	// ---- discover_tools -----------------------------------------------
	reg.MustRegister(&catalog.ToolEntry{
		Name:  "discover_tools",
		Title: "Activate tool groups",
		Description: "Activate on-demand tool groups by name or keyword, or list available " +
			"groups. Activated groups become visible in tools/list and their tools callable. " +
			"Call with {\"request\": [\"dialogic\"]} to activate, or {\"request\": [], \"reset\": true} " +
			"to deactivate everything.",
		Schema: map[string]any{
			"type": "object",
			"properties": map[string]any{
				"request": map[string]any{
					"type":        "array",
					"items":       map[string]any{"type": "string"},
					"description": "Group names or keywords to activate (empty to just list).",
				},
				"activate": map[string]any{
					"type":        "boolean",
					"description": "Mark matched groups active (default true).",
				},
				"reset": map[string]any{
					"oneOf": []any{
						map[string]any{"type": "boolean"},
						map[string]any{"type": "array", "items": map[string]any{"type": "string"}},
					},
					"description": "Deactivate groups first: true = all, or a list of names.",
				},
			},
		},
		Annotations: &mcp.ToolAnnotations{
			IdempotentHint: mcp.BoolPtr(true),
		},
		Handler: func(raw json.RawMessage) (*mcp.CallToolResult, error) {
			return handleDiscoverTools(reg, raw, onListChanged)
		},
	})

	// ---- refresh_tools --------------------------------------------------
	reg.MustRegister(&catalog.ToolEntry{
		Name:  "refresh_tools",
		Title: "Refresh tools from the editor",
		Description: "Re-pull the tool catalog from the Godot editor addon. Use after adding " +
			"or hot-reloading a GDScript extension in the editor so its tools appear without " +
			"restarting the MCP server.",
		Schema:  map[string]any{"type": "object"},
		Handler: func(raw json.RawMessage) (*mcp.CallToolResult, error) { return handleRefreshTools(status) },
		Local:   true,
		Annotations: &mcp.ToolAnnotations{
			IdempotentHint: mcp.BoolPtr(true),
		},
	})

	// ---- get_status -----------------------------------------------------
	reg.MustRegister(&catalog.ToolEntry{
		Name:  "get_status",
		Title: "Server status",
		Description: "Report the connection state of the Godot editor bridge, the number of " +
			"registered/visible tools, activated groups and the project path.",
		Schema: map[string]any{"type": "object"},
		Annotations: &mcp.ToolAnnotations{
			ReadOnlyHint: mcp.BoolPtr(true),
		},
		Handler: func(raw json.RawMessage) (*mcp.CallToolResult, error) {
			status := status.Status()
			status["visible_tools"] = len(reg.VisibleTools())
			status["total_tools"] = len(reg.AllTools())
			status["groups"] = reg.ListGroups()
			// Protocol capabilities of this build (MCP 2026-07-28).
			status["protocol"] = map[string]any{
				"latest_version": mcp.LATEST_PROTOCOL_VERSION,
				"tasks":          true,
				"skills":         true,
				"elicitation":    true,
				"mcp_undo_redo":  true,
			}
			if interactiveStatus != nil {
				status["interactive"] = interactiveStatus()
			}
			rawStatus, _ := json.MarshalIndent(status, "", "  ")
			return mcp.TextResult(string(rawStatus)), nil
		},
	})
}

// handleDiscoverTools implements the discover_tools logic.
func handleDiscoverTools(reg *catalog.Registry, raw json.RawMessage, onListChanged func()) (*mcp.CallToolResult, error) {
	var p DiscoverToolsParams
	if len(raw) > 0 {
		if err := json.Unmarshal(raw, &p); err != nil {
			return mcp.ErrorResult("invalid params: " + err.Error()), nil
		}
	}

	// Resolve reset: true (all) / []string (specific) / absent.
	resetAll := false
	var resetList []string
	if p.Reset != nil {
		switch v := p.Reset.(type) {
		case bool:
			resetAll = v
		case []any:
			for _, item := range v {
				if s, ok := item.(string); ok {
					resetList = append(resetList, s)
				}
			}
		}
	}
	if resetAll {
		reg.ResetGroups(nil)
	} else if len(resetList) > 0 {
		reg.ResetGroups(resetList)
	}

	// Resolve request: []string / "a b c" / string single.
	var wanted []string
	switch v := p.Request.(type) {
	case string:
		wanted = strings.Fields(v)
	case []any:
		for _, item := range v {
			if s, ok := item.(string); ok {
				wanted = append(wanted, strings.Fields(s)...)
			}
		}
	}

	activate := true
	if p.Activate != nil {
		activate = *p.Activate
	}

	// Match wanted tokens against group names and keywords.
	groups := reg.ListGroups()
	activated := []string{}
	notFound := []string{}
	for _, w := range wanted {
		lw := strings.ToLower(w)
		matched := false
		for _, g := range groups {
			if strings.Contains(strings.ToLower(g.Name), lw) || keywordMatch(g.Keywords, lw) {
				if activate {
					reg.ActivateGroup(g.Name)
				}
				activated = append(activated, g.Name)
				matched = true
			}
		}
		if !matched {
			notFound = append(notFound, w)
		}
	}

	var b strings.Builder
	fmt.Fprintf(&b, "Groups: %d\n", len(groups))
	for _, g := range groups {
		state := "inactive"
		if g.Active {
			state = "active"
		}
		fmt.Fprintf(&b, "- %s (%d tools) [%s]%s\n", g.Name, g.ToolCount, state, suffixKeywords(g.Keywords))
	}
	if len(activated) > 0 {
		fmt.Fprintf(&b, "\nActivated: %s\n", strings.Join(dedupe(activated), ", "))
	}
	if len(notFound) > 0 {
		fmt.Fprintf(&b, "\nNo group matched: %s\n", strings.Join(notFound, ", "))
	}
	fmt.Fprintf(&b, "\nVisible tools now: %d (call search_tools to explore them)\n", len(reg.VisibleTools()))

	if len(activated) > 0 && onListChanged != nil {
		onListChanged()
	}
	return mcp.TextResult(b.String()), nil
}

func keywordMatch(keywords []string, word string) bool {
	for _, kw := range keywords {
		if strings.Contains(strings.ToLower(kw), word) || word == strings.ToLower(kw) {
			return true
		}
	}
	return false
}

func suffixKeywords(keywords []string) string {
	if len(keywords) == 0 {
		return ""
	}
	return " — keywords: " + strings.Join(keywords, ", ")
}

func dedupe(in []string) []string {
	seen := map[string]bool{}
	out := []string(nil)
	for _, s := range in {
		if !seen[s] {
			seen[s] = true
			out = append(out, s)
		}
	}
	sort.Strings(out)
	return out
}

func handleRefreshTools(status StatusProvider) (*mcp.CallToolResult, error) {
	if refreshHook == nil {
		return mcp.ErrorResult("refresh not available (no editor bridge)"), nil
	}
	if err := refreshHook(); err != nil {
		return mcp.ErrorResult("refresh failed: " + err.Error()), nil
	}
	return mcp.TextResult("Tool catalog refreshed from the editor."), nil
}
