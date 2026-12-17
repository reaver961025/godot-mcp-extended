// Package mcp implements the Model Context Protocol types used by
// godot-mcp-extended, on top of the internal/jsonrpc package.
//
// The server negotiates every released protocol revision (2024-11-05 through
// 2026-07-28) and layers the official extensions — Tasks
// (io.modelcontextprotocol/tasks), Skills (io.modelcontextprotocol/skills) —
// plus elicitation (form and URL mode) on top, adapting to what each client
// declared during initialize.
package mcp

import "encoding/json"

// Protocol revisions this server can speak, newest first.
const (
	// V2026_07_28 makes the core stateless: no initialize handshake is
	// required, and server-to-client input flows through Multi Round-Trip
	// Requests (InputRequiredResult) instead of server-initiated calls.
	V2026_07_28 = "2026-07-28"
	// V2025_11_25 introduced experimental core Tasks and URL-mode
	// elicitation; this server also accepts the Tasks/Skills extensions in
	// their extension framing on this revision.
	V2025_11_25 = "2025-11-25"
	// V2025_06_18 introduced structured tool output and form elicitation.
	V2025_06_18 = "2025-06-18"
	// V2025_03_26 introduced streamable HTTP.
	V2025_03_26 = "2025-03-26"
	// V2024_11_05 is the original revision.
	V2024_11_05 = "2024-11-05"
)

// LATEST_PROTOCOL_VERSION is the newest revision this server speaks.
const LATEST_PROTOCOL_VERSION = V2026_07_28

// SUPPORTED_PROTOCOL_VERSIONS lists revisions the server can speak.
var SUPPORTED_PROTOCOL_VERSIONS = []string{
	V2026_07_28, V2025_11_25, V2025_06_18, V2025_03_26, V2024_11_05,
}

// Extension identifiers (reverse-DNS per the 2026-07-28 extensions framework).
const (
	ExtTasks  = "io.modelcontextprotocol/tasks"
	ExtSkills = "io.modelcontextprotocol/skills"
	// ExtClientCapabilities carries client info/capabilities per request on
	// the stateless 2026-07-28 core.
	ExtClientCapabilities = "io.modelcontextprotocol/clientCapabilities"
)

// Implementation identifies a client or server peer.
type Implementation struct {
	Name    string `json:"name"`
	Version string `json:"version"`
}

// ToolAnnotations are MCP hints about tool behavior. All fields are
// optional; omitempty keeps the wire payload small.
type ToolAnnotations struct {
	Title           string `json:"title,omitempty"`
	ReadOnlyHint    *bool  `json:"readOnlyHint,omitempty"`
	DestructiveHint *bool  `json:"destructiveHint,omitempty"`
	IdempotentHint  *bool  `json:"idempotentHint,omitempty"`
	OpenWorldHint   *bool  `json:"openWorldHint,omitempty"`
}

// ToolExecution declares tool-level task augmentation support
// (MCP 2025-11-25 / the Tasks extension). TaskSupport is one of
// "required", "optional" or "forbidden".
type ToolExecution struct {
	TaskSupport string `json:"taskSupport,omitempty"`
}

// Tool is a tool definition as returned by tools/list.
type Tool struct {
	Name        string           `json:"name"`
	Title       string           `json:"title,omitempty"`
	Description string           `json:"description,omitempty"`
	InputSchema map[string]any   `json:"inputSchema"`
	Annotations *ToolAnnotations `json:"annotations,omitempty"`
	Execution   *ToolExecution   `json:"execution,omitempty"`
}

// BoolPtr is a small helper for building optional annotation fields.
func BoolPtr(b bool) *bool { return &b }

// TaskSupportOption values for ToolExecution.TaskSupport.
const (
	TaskSupportRequired  = "required"
	TaskSupportOptional  = "optional"
	TaskSupportForbidden = "forbidden"
)

// TextContent is plain text output.
type TextContent struct {
	Type string `json:"type"`
	Text string `json:"text"`
}

// ImageContent is base64 image output (used by screenshot tools).
type ImageContent struct {
	Type string `json:"type"`
	Data string `json:"data"`
	// MimeType is one of image/png, image/jpeg, image/gif, image/webp.
	MimeType string `json:"mimeType"`
}

// ResourceLinkContent links to an MCP resource.
type ResourceLinkContent struct {
	Type string `json:"type"`
	URI  string `json:"uri"`
	Name string `json:"name"`
}

// CallToolResult is the payload of a tools/call response result.
type CallToolResult struct {
	// Content is the list of content blocks to show the model.
	Content []any `json:"content"`
	// StructuredContent carries optional structured output (MCP 2025-06-18).
	StructuredContent any `json:"structuredContent,omitempty"`
	// IsError marks the result as an error condition without being a
	// protocol-level error.
	IsError bool `json:"isError,omitempty"`
}

// TextResult builds a single-text-block result.
func TextResult(text string) *CallToolResult {
	return &CallToolResult{Content: []any{TextContent{Type: "text", Text: text}}}
}

// ErrorResult builds a single-text-block result flagged as an error.
func ErrorResult(text string) *CallToolResult {
	return &CallToolResult{Content: []any{TextContent{Type: "text", Text: text}}, IsError: true}
}

// InputRequiredResult is the Multi Round-Trip Request answer (MCP
// 2026-07-28): the call cannot finish yet and the server needs input. The
// client re-sends the original request with the opaque requestState echoed
// back and the answers for the inputRequests.
type InputRequiredResult struct {
	// ResultType is always "input_required".
	ResultType string `json:"resultType"`
	// InputRequests maps server-assigned ids to JSON-RPC requests the client
	// should fulfill (typically elicitation/create).
	InputRequests map[string]any `json:"inputRequests,omitempty"`
	// RequestState is an opaque continuation token owned by the server.
	RequestState string `json:"requestState,omitempty"`
}

// Task statuses (Tasks extension).
const (
	TaskWorking     = "working"
	TaskInputNeeded = "input_required"
	TaskCompleted   = "completed"
	TaskFailed      = "failed"
	TaskCancelled   = "cancelled"
)

// CreateTaskResult is returned by tools/call when the server decides the
// call runs as an async task. The client polls tasks/get with the taskId.
type CreateTaskResult struct {
	// ResultType is always "task".
	ResultType string `json:"resultType"`
	TaskID     string `json:"taskId"`
	Status     string `json:"status"`
	// TTLms bounds how long the task record survives after it finishes.
	TTLms int `json:"ttlMs"`
	// PollIntervalms is the suggested polling interval.
	PollIntervalms int `json:"pollIntervalMs"`
}

// TaskSnapshot is the tasks/get / tasks/list payload of one task.
type TaskSnapshot struct {
	TaskID        string         `json:"taskId"`
	Status        string         `json:"status"`
	StatusMessage string         `json:"statusMessage,omitempty"`
	CreatedAt     string         `json:"createdAt,omitempty"`
	TTLms         int            `json:"ttlMs,omitempty"`
	PollInterval  int            `json:"pollIntervalMs,omitempty"`
	InputRequests map[string]any `json:"inputRequests,omitempty"`
	Result        any            `json:"result,omitempty"`
	Error         *JSONRPCError  `json:"error,omitempty"`
}

// JSONRPCError mirrors a JSON-RPC error object inside task results.
type JSONRPCError struct {
	Code    int    `json:"code"`
	Message string `json:"message"`
	Data    any    `json:"data,omitempty"`
}

// ElicitRequest is the params of a server-to-client elicitation/create
// request (form mode and URL mode, MCP 2025-11-25).
type ElicitRequest struct {
	// Mode is "form" (default) or "url".
	Mode string `json:"mode,omitempty"`
	// Message explains to the user why the interaction is needed.
	Message string `json:"message"`
	// RequestedSchema is a flat JSON schema (form mode only).
	RequestedSchema map[string]any `json:"requestedSchema,omitempty"`
	// URL is where the user should complete the interaction (url mode only).
	URL string `json:"url,omitempty"`
	// ElicitationId identifies the url-mode elicitation.
	ElicitationID string `json:"elicitationId,omitempty"`
}

// ElicitResult is the client's answer to elicitation/create.
type ElicitResult struct {
	// Action is "accept", "decline" or "cancel".
	Action  string         `json:"action"`
	Content map[string]any `json:"content,omitempty"`
}

// Resource is one resource in resources/list.
type Resource struct {
	URI         string `json:"uri"`
	Name        string `json:"name"`
	Title       string `json:"title,omitempty"`
	Description string `json:"description,omitempty"`
	MimeType    string `json:"mimeType,omitempty"`
}

// ResourceContents is one entry of resources/read.
type ResourceContents struct {
	URI      string `json:"uri"`
	MimeType string `json:"mimeType,omitempty"`
	Text     string `json:"text,omitempty"`
	// Blob carries base64 content when the resource is binary.
	Blob string `json:"blob,omitempty"`
}

// SkillEntry is one skill in skills/list (Skills extension,
// io.modelcontextprotocol/skills).
type SkillEntry struct {
	// URI points at the skill's SKILL.md resource.
	URI string `json:"uri"`
	// Frontmatter carries the SKILL.md YAML frontmatter fields unchanged.
	Frontmatter map[string]any `json:"frontmatter"`
	// Resources is the complete file manifest of the skill.
	Resources []SkillFile `json:"resources"`
}

// SkillFile is one file in a skill's manifest.
type SkillFile struct {
	URI    string `json:"uri"`
	Digest string `json:"digest,omitempty"`
	Size   int    `json:"size,omitempty"`
}

// SkillsListResult is the envelope of skills/list and skills/get.
type SkillsListResult struct {
	ResultType string       `json:"resultType"`
	Skills     []SkillEntry `json:"skills"`
	// TTLms suggests how long clients may cache the listing.
	TTLms int `json:"ttlMs"`
	// CacheScope is "public" (stable content).
	CacheScope string `json:"cacheScope"`
	// NextCursor, when set, paginates the listing.
	NextCursor string `json:"nextCursor,omitempty"`
}

// InitializeRequest is the params of the initialize request.
type InitializeRequest struct {
	ProtocolVersion string          `json:"protocolVersion"`
	Capabilities    json.RawMessage `json:"capabilities"`
	ClientInfo      Implementation  `json:"clientInfo"`
}

// InitializeResult is the result of initialize.
type InitializeResult struct {
	ProtocolVersion string         `json:"protocolVersion"`
	Capabilities    ServerCaps     `json:"capabilities"`
	ServerInfo      Implementation `json:"serverInfo"`
	Instructions    string         `json:"instructions,omitempty"`
}

// ServerCaps advertises what the server supports.
type ServerCaps struct {
	Tools     *ToolsCaps     `json:"tools,omitempty"`
	Resources *ResourcesCaps `json:"resources,omitempty"`
	// Tasks is the 2025-11-25 core tasks capability shape.
	Tasks *TasksCaps `json:"tasks,omitempty"`
	// Extensions declares the official extensions (2026-07-28 framing and
	// extension clients on older revisions).
	Extensions map[string]any `json:"extensions,omitempty"`
}

// ToolsCaps advertises tools support.
type ToolsCaps struct {
	ListChanged bool `json:"listChanged,omitempty"`
}

// ResourcesCaps advertises resources support (serves the Skills extension
// files and MCP resource surface).
type ResourcesCaps struct {
	Subscribe   bool `json:"subscribe,omitempty"`
	ListChanged bool `json:"listChanged,omitempty"`
}

// TasksCaps advertises task operations (2025-11-25 core shape).
type TasksCaps struct {
	List     bool               `json:"list,omitempty"`
	Cancel   bool               `json:"cancel,omitempty"`
	Requests *TasksRequestsCaps `json:"requests,omitempty"`
}

// TasksRequestsCaps declares which request types can be task-augmented.
type TasksRequestsCaps struct {
	Tools *TasksToolsCaps `json:"tools,omitempty"`
}

// TasksToolsCaps marks tools/call as task-augmentable.
type TasksToolsCaps struct {
	Call bool `json:"call,omitempty"`
}

// DiscoverResult is the payload of server/discover (2026-07-28): the
// capabilities a client needs up front, without a session.
type DiscoverResult struct {
	ProtocolVersion string         `json:"protocolVersion"`
	Capabilities    ServerCaps     `json:"capabilities"`
	ServerInfo      Implementation `json:"serverInfo"`
	Instructions    string         `json:"instructions,omitempty"`
}
