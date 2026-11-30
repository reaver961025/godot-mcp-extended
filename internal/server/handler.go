package server

import (
	"encoding/json"
	"fmt"
	"sync"

	"github.com/reaver961025/godot-mcp-extended/internal/catalog"
	"github.com/reaver961025/godot-mcp-extended/internal/jsonrpc"
	"github.com/reaver961025/godot-mcp-extended/internal/mcp"
)

// Handler processes MCP requests for one client session. It is transport
// agnostic: stdio and HTTP sessions both drive it through HandleMessage.
type Handler struct {
	Reg *catalog.Registry

	// ServerName / ServerVersion identify this server in initialize.
	ServerName    string
	ServerVersion string

	// Instructions are returned in initialize for the model's benefit.
	Instructions string

	// OnToolsListChanged, when non-nil, is invoked after the visible tool
	// set changes so the transport can emit tools/list_changed.
	OnToolsListChanged func()

	mu sync.Mutex
	// initialized becomes true after a successful initialize request.
	initialized bool
	// negotiatedVersion is the protocol version agreed with the client.
	negotiatedVersion string
}

// NewHandler builds a handler over a registry.
func NewHandler(reg *catalog.Registry, name, version, instructions string) *Handler {
	return &Handler{
		Reg:            reg,
		ServerName:     name,
		ServerVersion:  version,
		Instructions:   instructions,
	}
}

// HandleMessage parses one incoming JSON-RPC message, dispatches it and
// returns the response (nil for notifications). It never lets a panic
// inside tool handlers cross the boundary.
func (h *Handler) HandleMessage(raw []byte) *jsonrpc.Response {
	var req jsonrpc.Request
	if err := json.Unmarshal(raw, &req); err != nil {
		return jsonrpc.NewError(nil, jsonrpc.CodeParseError, "parse error: "+err.Error(), nil)
	}
	if req.Method == "" {
		return jsonrpc.NewError(req.ID, jsonrpc.CodeInvalidRequest, "invalid request: missing method", nil)
	}

	// Notifications are silently acknowledged.
	if req.IsNotification() {
		if req.Method == "notifications/initialized" {
			h.mu.Lock()
			h.initialized = true
			h.mu.Unlock()
		}
		return nil
	}

	switch req.Method {
	case "initialize":
		return h.handleInitialize(&req)
	case "ping":
		return jsonrpc.NewResult(req.ID, map[string]any{})
	case "tools/list":
		return h.handleToolsList(&req)
	case "tools/call":
		return h.handleToolsCall(&req)
	default:
		// Resources and prompts are not supported; answer with the standard
		// method-not-found error.
		return jsonrpc.NewError(req.ID, jsonrpc.CodeMethodNotFound, "method not found: "+req.Method, nil)
	}
}

func (h *Handler) handleInitialize(req *jsonrpc.Request) *jsonrpc.Response {
	var params mcp.InitializeRequest
	if len(req.Params) > 0 {
		if err := json.Unmarshal(req.Params, &params); err != nil {
			return jsonrpc.NewError(req.ID, jsonrpc.CodeInvalidParams, "invalid initialize params", nil)
		}
	}
	version := mcp.LATEST_PROTOCOL_VERSION
	for _, supported := range mcp.SUPPORTED_PROTOCOL_VERSIONS {
		if params.ProtocolVersion == supported {
			version = supported
			break
		}
	}
	h.mu.Lock()
	h.negotiatedVersion = version
	h.mu.Unlock()

	result := mcp.InitializeResult{
		ProtocolVersion: version,
		Capabilities: mcp.ServerCaps{
			// The client is notified when group activation changes the
			// visible tool set (e.g. after discover_tools or when the
			// editor hot-reloads an extension).
			Tools: &mcp.ToolsCaps{ListChanged: true},
		},
		ServerInfo:   mcp.Implementation{Name: h.ServerName, Version: h.ServerVersion},
		Instructions: h.Instructions,
	}
	return jsonrpc.NewResult(req.ID, result)
}

func (h *Handler) handleToolsList(req *jsonrpc.Request) *jsonrpc.Response {
	tools := h.Reg.VisibleTools()
	if tools == nil {
		tools = []mcp.Tool{}
	}
	type listResult struct {
		Tools      []mcp.Tool `json:"tools"`
		NextCursor string     `json:"nextCursor,omitempty"`
	}
	return jsonrpc.NewResult(req.ID, listResult{Tools: tools})
}

func (h *Handler) handleToolsCall(req *jsonrpc.Request) *jsonrpc.Response {
	var params struct {
		Name      string          `json:"name"`
		Arguments json.RawMessage `json:"arguments,omitempty"`
	}
	if err := json.Unmarshal(req.Params, &params); err != nil {
		return jsonrpc.NewError(req.ID, jsonrpc.CodeInvalidParams, "invalid tools/call params", nil)
	}

	tool, ok := h.Reg.Get(params.Name)
	if !ok {
		// An unknown tool may live in a not-yet-activated group: point the
		// caller to search_tools and discover_tools instead of failing flat.
		return jsonrpc.NewError(req.ID, jsonrpc.CodeInvalidParams,
			fmt.Sprintf("unknown tool %q — use search_tools to find tools and discover_tools to activate groups", params.Name), nil)
	}

	var result *mcp.CallToolResult
	func() {
		defer func() {
			if r := recover(); r != nil {
				result = mcp.ErrorResult(fmt.Sprintf("tool %s panicked: %v", params.Name, r))
			}
		}()
		res, err := tool.Handler(params.Arguments)
		if err != nil {
			result = mcp.ErrorResult(err.Error())
		} else {
			result = res
		}
	}()

	// Tools returning no content at all get an empty text block so clients
	// that require content always have something to render.
	if result == nil || len(result.Content) == 0 {
		result = mcp.TextResult("")
	}
	return jsonrpc.NewResult(req.ID, result)
}

// NotifyToolsListChanged triggers the registered callback after a catalog
// change (called by meta tools and by the bridge after editor refresh).
func (h *Handler) NotifyToolsListChanged() {
	h.mu.Lock()
	cb := h.OnToolsListChanged
	h.mu.Unlock()
	if cb != nil {
		cb()
	}
}
