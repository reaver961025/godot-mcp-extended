// Package server implements the MCP method dispatcher: lifecycle
// (initialize / server/discover), tools, resources, skills, tasks and the
// interactive elicitation surface. It is transport agnostic — stdio and
// HTTP sessions both drive it through HandleMessage / HandleMessageFor.
package server

import (
	"context"
	"encoding/json"
	"fmt"
	"strings"
	"sync"
	"time"

	"github.com/reaver961025/godot-mcp-extended/internal/catalog"
	"github.com/reaver961025/godot-mcp-extended/internal/clientio"
	"github.com/reaver961025/godot-mcp-extended/internal/jsonrpc"
	"github.com/reaver961025/godot-mcp-extended/internal/mcp"
	"github.com/reaver961025/godot-mcp-extended/internal/skills"
	"github.com/reaver961025/godot-mcp-extended/internal/tasks"
)

// Handler processes MCP requests. One instance serves every transport; the
// per-client state (capabilities, negotiated version) lives in the
// clientio.Session each transport threads through HandleMessageFor.
type Handler struct {
	Reg *catalog.Registry

	// ServerName / ServerVersion identify this server in initialize.
	ServerName    string
	ServerVersion string

	// Instructions are returned in initialize / server/discover.
	Instructions string

	// OnToolsListChanged, when non-nil, is invoked after the visible tool
	// set changes so the transport can emit tools/list_changed.
	OnToolsListChanged func()

	// OnServerEvent, when non-nil, receives server lifecycle events for
	// observers that are not the MCP client (the Godot editor panel:
	// activity, group changes, tasks). kind is "activity" | "groups" |
	// "task" | "elicitation".
	OnServerEvent func(kind string, payload map[string]any)

	// Tasks owns the async task records (Tasks extension).
	Tasks *tasks.Manager

	// Skills serves the Skills extension resource space.
	Skills *skills.Registry

	// EditorAsker, when set, lets ask_user route questions to the Godot
	// editor panel (panel.elicit) instead of the MCP client.
	EditorAsker func(ctx context.Context, params map[string]any) (map[string]any, error)

	// DefaultSession is the session used by the legacy HandleMessage entry
	// point (stdio keeps exactly one).
	DefaultSession *clientio.Session

	mu sync.Mutex
	// continuation token -> stored input-required state (MRTR).
	continuations map[string]*continuation
}

// continuation is the server-side half of a Multi Round-Trip Request: the
// tool that returned InputRequiredResult and the inputRequests the client
// must answer before the retry can proceed.
type continuation struct {
	Tool          string
	InputRequests map[string]any
	Created       time.Time
}

// ElicitTimeout bounds one elicitation/create round trip.
const ElicitTimeout = 90 * time.Second

// continuationTTL bounds how long a requestState stays valid.
const continuationTTL = 15 * time.Minute

// NewHandler builds a handler over a registry.
func NewHandler(reg *catalog.Registry, name, version, instructions string) *Handler {
	return &Handler{
		Reg:           reg,
		ServerName:    name,
		ServerVersion: version,
		Instructions:  instructions,
		continuations: map[string]*continuation{},
	}
}

// SetDefaultSession wires the single stdio session.
func (h *Handler) SetDefaultSession(s *clientio.Session) { h.DefaultSession = s }

// HandleMessage processes one message using the default session (stdio).
func (h *Handler) HandleMessage(raw []byte) *jsonrpc.Response {
	return h.HandleMessageFor(h.DefaultSession, raw)
}

// HandleMessageFor parses one incoming JSON-RPC message for one client
// session, dispatches it and returns the response (nil for notifications).
// It never lets a panic inside tool handlers cross the boundary.
func (h *Handler) HandleMessageFor(sess *clientio.Session, raw []byte) *jsonrpc.Response {
	if sess == nil {
		sess = clientio.NewSession()
	}
	var req jsonrpc.Request
	if err := json.Unmarshal(raw, &req); err != nil {
		return jsonrpc.NewError(nil, jsonrpc.CodeParseError, "parse error: "+err.Error(), nil)
	}
	if req.Method == "" {
		// A message with an id but no method is a client response to a
		// server→client request (elicitation/create). Route it.
		if !req.IsNotification() {
			if id, ok := parseID(req.ID); ok {
				var result map[string]any
				_ = json.Unmarshal(req.Params, &result)
				// Responses carry the payload in "result" normally; some
				// clients put it raw. Try both.
				var asObj struct {
					Result map[string]any `json:"result"`
				}
				_ = json.Unmarshal(raw, &asObj)
				if asObj.Result != nil {
					result = asObj.Result
				}
				sess.Resolve(id, result)
				return nil
			}
		}
		return jsonrpc.NewError(req.ID, jsonrpc.CodeInvalidRequest, "invalid request: missing method", nil)
	}

	// Notifications are silently acknowledged.
	if req.IsNotification() {
		if req.Method == "notifications/initialized" {
			sess.SetInitialized()
		}
		return nil
	}

	// The 2026-07-28 core is stateless: client info/capabilities may travel
	// per request in _meta. Absorb them before dispatch so every handler
	// sees up-to-date caps. The tasks opt-in is per-request and resets here.
	sess.SetTasksOptIn(false)
	h.absorbRequestMeta(sess, req.Params)

	switch req.Method {
	case "initialize":
		return h.handleInitialize(sess, &req)
	case "server/discover":
		return h.handleDiscover(&req)
	case "ping":
		return jsonrpc.NewResult(req.ID, map[string]any{})
	case "tools/list":
		return h.handleToolsList(&req)
	case "tools/call":
		return h.handleToolsCall(sess, &req)
	case "resources/list":
		return h.handleResourcesList(&req)
	case "resources/read":
		return h.handleResourcesRead(&req)
	case "resources/templates/list":
		return jsonrpc.NewResult(req.ID, map[string]any{"resourceTemplates": []any{}})
	case "resources/directory/read":
		return h.handleResourcesDirectoryRead(&req)
	case "skills/list":
		return h.handleSkillsList(&req)
	case "skills/get":
		return h.handleSkillsGet(&req)
	case "tasks/get":
		return h.handleTasksGet(&req)
	case "tasks/list":
		return h.handleTasksList(&req)
	case "tasks/result":
		return h.handleTasksResult(&req)
	case "tasks/update":
		return h.handleTasksUpdate(&req)
	case "tasks/cancel":
		return h.handleTasksCancel(&req)
	default:
		// Prompts and sampling are not supported; answer with the standard
		// method-not-found error.
		return jsonrpc.NewError(req.ID, jsonrpc.CodeMethodNotFound, "method not found: "+req.Method, nil)
	}
}

func parseID(id json.RawMessage) (int64, bool) {
	if len(id) == 0 {
		return 0, false
	}
	var f float64
	if err := json.Unmarshal(id, &f); err != nil {
		return 0, false
	}
	return int64(f), true
}

// mcpMeta is the per-request _meta of the stateless core (2026-07-28).
type mcpMeta struct {
	ClientCapabilities struct {
		Extensions map[string]json.RawMessage `json:"extensions"`
		ClientInfo struct {
			Name    string `json:"name"`
			Version string `json:"version"`
		} `json:"clientInfo"`
	} `json:"io.modelcontextprotocol/clientCapabilities"`
	RequestState   string `json:"io.modelcontextprotocol/requestState"`
	InputResponses map[string]any
}

// absorbRequestMeta reads _meta from request params and merges it into the
// session capabilities. It also captures inputResponses (MRTR answers) into
// the session so handleToolsCall can consume them.
func (h *Handler) absorbRequestMeta(sess *clientio.Session, raw json.RawMessage) {
	if len(raw) == 0 {
		return
	}
	var probe struct {
		Meta           json.RawMessage `json:"_meta"`
		InputResponses map[string]any  `json:"inputResponses"`
	}
	if err := json.Unmarshal(raw, &probe); err != nil || (len(probe.Meta) == 0 && probe.InputResponses == nil) {
		return
	}
	var meta mcpMeta
	if len(probe.Meta) > 0 {
		if err := json.Unmarshal(probe.Meta, &meta); err != nil {
			return
		}
	}
	if meta.InputResponses == nil {
		meta.InputResponses = probe.InputResponses
	}
	// Some clients place inputResponses in _meta without the reverse-DNS key.
	if meta.InputResponses == nil {
		var loose struct {
			InputResponses map[string]any `json:"inputResponses"`
		}
		if err := json.Unmarshal(probe.Meta, &loose); err == nil {
			meta.InputResponses = loose.InputResponses
		}
	}
	sess.StoreInputResponses(meta.InputResponses)
	if meta.RequestState != "" {
		sess.StoreRequestState(meta.RequestState)
	}
	caps := sess.Caps()
	if meta.ClientCapabilities.ClientInfo.Name != "" {
		caps.ClientName = meta.ClientCapabilities.ClientInfo.Name
		caps.ClientVersion = meta.ClientCapabilities.ClientInfo.Version
	}
	if ext, ok := meta.ClientCapabilities.Extensions["io.modelcontextprotocol/tasks"]; ok && len(ext) > 0 {
		caps.Tasks = true
		// Extension framing: the opt-in is per request.
		sess.SetTasksOptIn(true)
	}
	sess.SetCaps(caps)
}

// serverCapsFor builds the capabilities block matching the negotiated
// revision: old revisions must not see fields they cannot parse.
func (h *Handler) serverCapsFor(version string) mcp.ServerCaps {
	caps := mcp.ServerCaps{
		Tools:     &mcp.ToolsCaps{ListChanged: true},
		Resources: &mcp.ResourcesCaps{ListChanged: true},
	}
	if version >= mcp.V2025_11_25 {
		caps.Tasks = &mcp.TasksCaps{
			List:     true,
			Cancel:   true,
			Requests: &mcp.TasksRequestsCaps{Tools: &mcp.TasksToolsCaps{Call: true}},
		}
	}
	if version >= mcp.V2026_07_28 {
		caps.Extensions = map[string]any{
			mcp.ExtTasks:  map[string]any{},
			mcp.ExtSkills: map[string]any{"directoryRead": true},
		}
	}
	return caps
}

func (h *Handler) handleInitialize(sess *clientio.Session, req *jsonrpc.Request) *jsonrpc.Response {
	var params mcp.InitializeRequest
	if len(req.Params) > 0 {
		if err := json.Unmarshal(req.Params, &params); err != nil {
			return jsonrpc.NewError(req.ID, jsonrpc.CodeInvalidParams, "invalid initialize params", nil)
		}
	}
	version := negotiateVersion(params.ProtocolVersion)

	// Client capabilities: elicitation modes + tasks (2025-11-25 core shape).
	caps := clientio.ClientCaps{
		ClientName:      params.ClientInfo.Name,
		ClientVersion:   params.ClientInfo.Version,
		ProtocolVersion: version,
		Elicitation:     map[string]bool{},
	}
	var clientCaps struct {
		Elicitation map[string]json.RawMessage `json:"elicitation"`
		Tasks       json.RawMessage            `json:"tasks"`
	}
	if len(params.Capabilities) > 0 {
		if err := json.Unmarshal(params.Capabilities, &clientCaps); err == nil {
			if mode, ok := clientCaps.Elicitation["form"]; ok && len(mode) >= 0 {
				caps.Elicitation["form"] = true
			}
			if mode, ok := clientCaps.Elicitation["url"]; ok {
				caps.Elicitation["url"] = len(mode) >= 0
			}
			// Empty elicitation object declares form support for backwards
			// compatibility.
			if clientCaps.Elicitation != nil && len(clientCaps.Elicitation) == 0 {
				caps.Elicitation["form"] = true
			}
			if len(clientCaps.Tasks) > 0 && string(clientCaps.Tasks) != "null" {
				caps.Tasks = true
			}
		}
	}
	// 2026-style clients may also carry clientCapabilities in initialize
	// _meta; absorbRequestMeta ran before dispatch and stored them.
	prev := sess.Caps()
	if prev.Tasks {
		caps.Tasks = true
	}
	sess.SetCaps(caps)
	sess.SetInitialized()

	result := mcp.InitializeResult{
		ProtocolVersion: version,
		Capabilities:    h.serverCapsFor(version),
		ServerInfo:      mcp.Implementation{Name: h.ServerName, Version: h.ServerVersion},
		Instructions:    h.Instructions,
	}
	return jsonrpc.NewResult(req.ID, result)
}

// negotiateVersion picks the newest revision both peers speak.
func negotiateVersion(requested string) string {
	for _, v := range mcp.SUPPORTED_PROTOCOL_VERSIONS {
		if requested == v {
			return v
		}
	}
	// Unknown future revision: answer with our latest, per spec.
	return mcp.LATEST_PROTOCOL_VERSION
}

// handleDiscover implements server/discover (2026-07-28): everything a
// stateless client needs up front.
func (h *Handler) handleDiscover(req *jsonrpc.Request) *jsonrpc.Response {
	result := mcp.DiscoverResult{
		ProtocolVersion: mcp.LATEST_PROTOCOL_VERSION,
		Capabilities:    h.serverCapsFor(mcp.V2026_07_28),
		ServerInfo:      mcp.Implementation{Name: h.ServerName, Version: h.ServerVersion},
		Instructions:    h.Instructions,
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

// toolsCallParams is the decoded envelope of tools/call.
type toolsCallParams struct {
	Name      string          `json:"name"`
	Arguments json.RawMessage `json:"arguments,omitempty"`
	Task      json.RawMessage `json:"task,omitempty"` // 2025-11-25 task augmentation
}

func (h *Handler) handleToolsCall(sess *clientio.Session, req *jsonrpc.Request) *jsonrpc.Response {
	started := time.Now()
	var params toolsCallParams
	if err := json.Unmarshal(req.Params, &params); err != nil {
		return jsonrpc.NewError(req.ID, jsonrpc.CodeInvalidParams, "invalid tools/call params", nil)
	}

	clientName := sess.Caps().ClientName

	// MRTR continuation: the client re-sent the original request with the
	// opaque requestState plus the answers to our inputRequests.
	if requestState := sess.PopRequestState(); requestState != "" {
		if cont, ok := h.takeContinuation(requestState); ok && cont.Tool == params.Name {
			return h.continueToolsCall(sess, req, params, cont)
		}
		return jsonrpc.NewError(req.ID, jsonrpc.CodeInvalidRequest,
			"unknown or expired requestState (tool mismatch or timeout)", nil)
	}

	tool, ok := h.Reg.Get(params.Name)
	if !ok {
		// An unknown tool may live in a not-yet-activated group: point the
		// caller to search_tools and discover_tools instead of failing flat.
		return jsonrpc.NewError(req.ID, jsonrpc.CodeInvalidParams,
			fmt.Sprintf("unknown tool %q — use search_tools to find tools and discover_tools to activate groups", params.Name), nil)
	}

	// Interactive tools (ask_user) handle the whole call: elicitation to the
	// client, MRTR InputRequiredResult fallback, editor panel routing.
	if params.Name == "ask_user" && tool.Interactive != nil {
		result := tool.Interactive(sess, req.Params, params.Arguments)
		h.emitActivity(clientName, params.Name, params.Arguments, started, resultIsError(result))
		return jsonrpc.NewResult(req.ID, result)
	}

	// Tasks extension: run the call asynchronously when the client opted in
	// and the tool declared support.
	if taskReq := h.taskRequested(sess, params); taskReq {
		snapshot := h.startTask(sess, clientName, &params, started)
		return jsonrpc.NewResult(req.ID, mcp.CreateTaskResult{
			ResultType:     "task",
			TaskID:         snapshot.TaskID,
			Status:         snapshot.Status,
			TTLms:          snapshot.TTLms,
			PollIntervalms: snapshot.PollInterval,
		})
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
	h.emitActivity(clientName, params.Name, params.Arguments, started, resultIsError(result))
	return jsonrpc.NewResult(req.ID, result)
}

// taskRequested decides whether this call must run as an async task.
func (h *Handler) taskRequested(sess *clientio.Session, params toolsCallParams) bool {
	// 2025-11-25 core: the requestor augments params with a "task" object.
	if len(params.Task) > 0 && string(params.Task) != "null" {
		return true
	}
	// 2026-07-28 extension framing: per-request _meta tasks opt-in. The
	// session caps were updated by absorbRequestMeta.
	if sess.Caps().TasksOptIn {
		entry, ok := h.Reg.Get(params.Name)
		if ok && (entry.TaskSupport == mcp.TaskSupportOptional || entry.TaskSupport == mcp.TaskSupportRequired) {
			return true
		}
	}
	return false
}

// startTask creates the task record BEFORE returning and runs the handler
// in the background.
func (h *Handler) startTask(sess *clientio.Session, clientName string, params *toolsCallParams, started time.Time) mcp.TaskSnapshot {
	task := h.Tasks.Create(params.Name)
	tool, _ := h.Reg.Get(params.Name)
	task.Execute(func(_ tasks.CancelContext) (*mcp.CallToolResult, error) {
		defer func() {
			if r := recover(); r != nil {
				task.SetMessage(fmt.Sprintf("panic: %v", r))
			}
		}()
		res, err := tool.Handler(params.Arguments)
		h.emitTaskActivity(clientName, params.Name, started, err == nil)
		return res, err
	})
	snap := task.Snapshot()
	if h.OnServerEvent != nil {
		h.OnServerEvent("task", map[string]any{
			"task_id": snap.TaskID, "tool": params.Name, "status": snap.Status,
			"client": clientName,
		})
	}
	return snap
}

// continueToolsCall resolves a Multi Round-Trip Request retry: the client
// answered the inputRequests (elicitation) and re-sent the original call.
func (h *Handler) continueToolsCall(sess *clientio.Session, req *jsonrpc.Request, params toolsCallParams, cont *continuation) *jsonrpc.Response {
	responses := sess.PopInputResponses()
	if len(responses) == 0 {
		return jsonrpc.NewError(req.ID, jsonrpc.CodeInvalidRequest,
			"the retry carries no inputResponses — answer the inputRequests and echo requestState in _meta", nil)
	}
	started := time.Now()
	// ask_user is the only continuation producer today: build the answer
	// envelope from the elicitation response.
	if params.Name == "ask_user" {
		var args struct {
			Message string `json:"message"`
		}
		_ = json.Unmarshal(params.Arguments, &args)
		env := map[string]any{"question": args.Message, "resolved_via": "mrtr"}
		for _, v := range responses {
			switch r := v.(type) {
			case map[string]any:
				env["action"] = r["action"]
				env["answer"] = r["content"]
			default:
				env["action"] = "accept"
				env["answer"] = r
			}
			break
		}
		h.emitActivity(sess.Caps().ClientName, params.Name, params.Arguments, started, false)
		raw, _ := json.Marshal(env)
		return jsonrpc.NewResult(req.ID, mcp.TextResult(string(raw)))
	}
	return jsonrpc.NewError(req.ID, jsonrpc.CodeMethodNotFound,
		"tool "+params.Name+" does not support continuations", nil)
}

// CreateContinuationToken is the exported path used by the ask_user tool
// hooks: it stores the input-required state and returns the opaque token.
func (h *Handler) CreateContinuationToken(inputRequests map[string]any) string {
	return h.createContinuation("ask_user", inputRequests)
}

// createContinuation stores the input-required state and returns the token.
func (h *Handler) createContinuation(tool string, inputRequests map[string]any) string {
	token := fmt.Sprintf("st-%d", time.Now().UnixNano())
	h.mu.Lock()
	h.continuations[token] = &continuation{Tool: tool, InputRequests: inputRequests, Created: time.Now()}
	// Opportunistic GC.
	for k, c := range h.continuations {
		if time.Since(c.Created) > continuationTTL {
			delete(h.continuations, k)
		}
	}
	h.mu.Unlock()
	return token
}

func (h *Handler) takeContinuation(token string) (*continuation, bool) {
	h.mu.Lock()
	defer h.mu.Unlock()
	c, ok := h.continuations[token]
	if ok {
		delete(h.continuations, token)
	}
	return c, ok
}

// AskUser is the wire contract of the ask_user tool. It is registered as a
// regular tool (so it shows in tools/list) but dispatched specially.
type AskUserParams struct {
	Message     string   `json:"message"`
	Kind        string   `json:"kind"` // confirm | text | choice
	Choices     []string `json:"choices,omitempty"`
	Default     any      `json:"default,omitempty"`
	Title       string   `json:"title,omitempty"`
	Target      string   `json:"target,omitempty"` // client | editor | auto
	Description string   `json:"description,omitempty"`
}

// ElicitationToClient sends a form-mode elicitation to the MCP client and
// returns its result.
func (h *Handler) ElicitationToClient(sess *clientio.Session, params mcp.ElicitRequest) (map[string]any, error) {
	if sess.ElicitWriter() == nil {
		return nil, fmt.Errorf("no client channel")
	}
	ctx, cancel := context.WithTimeout(context.Background(), ElicitTimeout)
	defer cancel()
	if h.OnServerEvent != nil {
		h.OnServerEvent("elicitation", map[string]any{
			"target": "client", "mode": params.Mode, "message": params.Message,
		})
	}
	res, err := sess.ElicitWriter().Request(ctx, "elicitation/create", mustMap(params))
	if h.OnServerEvent != nil {
		ev := map[string]any{"target": "client", "message": params.Message}
		if err != nil {
			ev["error"] = err.Error()
		} else {
			ev["action"] = res["action"]
		}
		h.OnServerEvent("elicitation_result", ev)
	}
	return res, err
}

// AskEditor routes the question to the Godot editor panel (panel.elicit).
func (h *Handler) AskEditor(params map[string]any) (map[string]any, error) {
	if h.EditorAsker == nil {
		return nil, fmt.Errorf("editor panel not available")
	}
	ctx, cancel := context.WithTimeout(context.Background(), ElicitTimeout)
	defer cancel()
	if h.OnServerEvent != nil {
		h.OnServerEvent("elicitation", map[string]any{
			"target": "editor", "message": params["message"],
		})
	}
	return h.EditorAsker(ctx, params)
}

func mustMap(v any) map[string]any {
	raw, _ := json.Marshal(v)
	out := map[string]any{}
	_ = json.Unmarshal(raw, &out)
	return out
}

func resultIsError(r *mcp.CallToolResult) bool {
	if r == nil {
		return true
	}
	return r.IsError
}

// emitActivity reports one synchronous tool call to observers (panel feed).
func (h *Handler) emitActivity(client, tool string, args json.RawMessage, started time.Time, isErr bool) {
	if h.OnServerEvent == nil {
		return
	}
	h.OnServerEvent("activity", map[string]any{
		"client":      client,
		"tool":        tool,
		"args_bytes":  len(args),
		"duration_ms": time.Since(started).Milliseconds(),
		"ok":          !isErr,
	})
}

func (h *Handler) emitTaskActivity(client, tool string, started time.Time, ok bool) {
	if h.OnServerEvent == nil {
		return
	}
	h.OnServerEvent("activity", map[string]any{
		"client":      client,
		"tool":        tool,
		"duration_ms": time.Since(started).Milliseconds(),
		"ok":          ok,
		"task":        true,
	})
}

// ---- resources ------------------------------------------------------------

func (h *Handler) handleResourcesList(req *jsonrpc.Request) *jsonrpc.Response {
	if h.Skills == nil {
		return jsonrpc.NewResult(req.ID, map[string]any{"resources": []any{}})
	}
	out := []any{}
	for _, s := range h.Skills.List() {
		fmName, _ := s.FrontMatter["name"].(string)
		fmDesc, _ := s.FrontMatter["description"].(string)
		if fmName == "" {
			fmName = s.Name
		}
		out = append(out, mcp.Resource{
			URI:         fmt.Sprintf("skill://%s/SKILL.md", s.Name),
			Name:        fmName,
			Description: fmDesc,
			MimeType:    "text/markdown",
		})
	}
	return jsonrpc.NewResult(req.ID, map[string]any{
		"resources": out,
		"ttlMs":     h.Skills.TTLms(),
	})
}

func (h *Handler) handleResourcesRead(req *jsonrpc.Request) *jsonrpc.Response {
	var params struct {
		URI string `json:"uri"`
	}
	if err := json.Unmarshal(req.Params, &params); err != nil || params.URI == "" {
		return jsonrpc.NewError(req.ID, jsonrpc.CodeInvalidParams, "invalid resources/read params", nil)
	}
	data, err := h.Skills.Read(params.URI)
	if err != nil {
		return jsonrpc.NewError(req.ID, -32002, err.Error(), nil)
	}
	return jsonrpc.NewResult(req.ID, map[string]any{
		"resultType": "complete",
		"contents": []any{mcp.ResourceContents{
			URI:      params.URI,
			MimeType: "text/markdown",
			Text:     string(data),
		}},
		"ttlMs":      h.Skills.TTLms(),
		"cacheScope": "public",
	})
}

func (h *Handler) handleResourcesDirectoryRead(req *jsonrpc.Request) *jsonrpc.Response {
	var params struct {
		URI string `json:"uri"`
	}
	if err := json.Unmarshal(req.Params, &params); err != nil || params.URI == "" {
		return jsonrpc.NewError(req.ID, jsonrpc.CodeInvalidParams, "invalid params", nil)
	}
	files, err := h.Skills.ListDirectory(params.URI)
	if err != nil {
		return jsonrpc.NewError(req.ID, -32002, err.Error(), nil)
	}
	if files == nil {
		files = []map[string]any{}
	}
	return jsonrpc.NewResult(req.ID, map[string]any{
		"resultType": "complete",
		"resources":  files,
		"ttlMs":      h.Skills.TTLms(),
		"cacheScope": "public",
	})
}

// ---- skills ---------------------------------------------------------------

func (h *Handler) handleSkillsList(req *jsonrpc.Request) *jsonrpc.Response {
	if h.Skills == nil {
		return jsonrpc.NewResult(req.ID, mcp.SkillsListResult{
			ResultType: "complete", Skills: []mcp.SkillEntry{}, TTLms: 0, CacheScope: "public",
		})
	}
	entries := []mcp.SkillEntry{}
	for _, s := range h.Skills.List() {
		entries = append(entries, mcp.SkillEntry{
			URI:         fmt.Sprintf("skill://%s/SKILL.md", s.Name),
			Frontmatter: s.FrontMatter,
			Resources:   toMCPFiles(s.Files),
		})
	}
	return jsonrpc.NewResult(req.ID, mcp.SkillsListResult{
		ResultType: "complete",
		Skills:     entries,
		TTLms:      h.Skills.TTLms(),
		CacheScope: "public",
	})
}

func (h *Handler) handleSkillsGet(req *jsonrpc.Request) *jsonrpc.Response {
	var params struct {
		URI string `json:"uri"`
	}
	if err := json.Unmarshal(req.Params, &params); err != nil || params.URI == "" {
		return jsonrpc.NewError(req.ID, jsonrpc.CodeInvalidParams, "invalid skills/get params", nil)
	}
	// skill://<name>/SKILL.md -> find the owning skill.
	name := strings.TrimPrefix(params.URI, "skill://")
	if i := strings.Index(name, "/"); i >= 0 {
		name = name[:i]
	}
	for _, s := range h.Skills.List() {
		if s.Name != name {
			continue
		}
		return jsonrpc.NewResult(req.ID, mcp.SkillsListResult{
			ResultType: "complete",
			Skills: []mcp.SkillEntry{{
				URI:         fmt.Sprintf("skill://%s/SKILL.md", s.Name),
				Frontmatter: s.FrontMatter,
				Resources:   toMCPFiles(s.Files),
			}},
			TTLms:      h.Skills.TTLms(),
			CacheScope: "public",
		})
	}
	return jsonrpc.NewError(req.ID, -32002, "unknown skill: "+name, nil)
}

func toMCPFiles(files []skills.SkillFile) []mcp.SkillFile {
	out := make([]mcp.SkillFile, 0, len(files))
	for _, f := range files {
		out = append(out, mcp.SkillFile{URI: f.URI, Digest: f.Digest, Size: f.Size})
	}
	return out
}

// ---- tasks ----------------------------------------------------------------

func (h *Handler) handleTasksGet(req *jsonrpc.Request) *jsonrpc.Response {
	var params struct {
		TaskID string `json:"taskId"`
	}
	if err := json.Unmarshal(req.Params, &params); err != nil || params.TaskID == "" {
		return jsonrpc.NewError(req.ID, jsonrpc.CodeInvalidParams, "invalid tasks/get params", nil)
	}
	t, ok := h.Tasks.Get(params.TaskID)
	if !ok {
		return jsonrpc.NewError(req.ID, -32001, "unknown task "+params.TaskID, nil)
	}
	return jsonrpc.NewResult(req.ID, t.Snapshot())
}

func (h *Handler) handleTasksList(req *jsonrpc.Request) *jsonrpc.Response {
	return jsonrpc.NewResult(req.ID, map[string]any{"tasks": h.Tasks.List()})
}

func (h *Handler) handleTasksResult(req *jsonrpc.Request) *jsonrpc.Response {
	var params struct {
		TaskID string `json:"taskId"`
	}
	if err := json.Unmarshal(req.Params, &params); err != nil || params.TaskID == "" {
		return jsonrpc.NewError(req.ID, jsonrpc.CodeInvalidParams, "invalid tasks/result params", nil)
	}
	t, ok := h.Tasks.Get(params.TaskID)
	if !ok {
		return jsonrpc.NewError(req.ID, -32001, "unknown task "+params.TaskID, nil)
	}
	snap := t.Snapshot()
	switch snap.Status {
	case mcp.TaskCompleted:
		return jsonrpc.NewResult(req.ID, snap.Result)
	case mcp.TaskFailed:
		code := -32000
		if snap.Error != nil {
			code = snap.Error.Code
		}
		msg := "task failed"
		if snap.Error != nil {
			msg = snap.Error.Message
		}
		return jsonrpc.NewError(req.ID, code, msg, nil)
	default:
		return jsonrpc.NewError(req.ID, -32002,
			"task "+snap.Status+" — poll tasks/get until it completes", nil)
	}
}

func (h *Handler) handleTasksUpdate(req *jsonrpc.Request) *jsonrpc.Response {
	var params struct {
		TaskID         string         `json:"taskId"`
		InputResponses map[string]any `json:"inputResponses"`
	}
	if err := json.Unmarshal(req.Params, &params); err != nil || params.TaskID == "" {
		return jsonrpc.NewError(req.ID, jsonrpc.CodeInvalidParams, "invalid tasks/update params", nil)
	}
	if err := h.Tasks.Update(params.TaskID, params.InputResponses); err != nil {
		return jsonrpc.NewError(req.ID, jsonrpc.CodeInvalidParams, err.Error(), nil)
	}
	return jsonrpc.NewResult(req.ID, map[string]any{})
}

func (h *Handler) handleTasksCancel(req *jsonrpc.Request) *jsonrpc.Response {
	var params struct {
		TaskID string `json:"taskId"`
	}
	if err := json.Unmarshal(req.Params, &params); err != nil || params.TaskID == "" {
		return jsonrpc.NewError(req.ID, jsonrpc.CodeInvalidParams, "invalid tasks/cancel params", nil)
	}
	if !h.Tasks.Cancel(params.TaskID) {
		return jsonrpc.NewError(req.ID, -32001, "unknown or already-finished task "+params.TaskID, nil)
	}
	if h.OnServerEvent != nil {
		h.OnServerEvent("task", map[string]any{"task_id": params.TaskID, "status": mcp.TaskCancelled})
	}
	return jsonrpc.NewResult(req.ID, map[string]any{})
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
