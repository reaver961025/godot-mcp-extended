// Package mcp implements the Model Context Protocol types used by
// godot-mcp-extended, on top of the internal/jsonrpc package.
package mcp

import "encoding/json"

// LATEST_PROTOCOL_VERSION is the MCP protocol revision this server speaks.
// It negotiates down to the version requested by the client in initialize.
const LATEST_PROTOCOL_VERSION = "2025-06-18"

// SUPPORTED_PROTOCOL_VERSIONS lists revisions the server can speak.
var SUPPORTED_PROTOCOL_VERSIONS = []string{LATEST_PROTOCOL_VERSION, "2025-03-26", "2024-11-05"}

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

// Tool is a tool definition as returned by tools/list.
type Tool struct {
	Name        string           `json:"name"`
	Title       string           `json:"title,omitempty"`
	Description string           `json:"description,omitempty"`
	InputSchema map[string]any   `json:"inputSchema"`
	Annotations *ToolAnnotations `json:"annotations,omitempty"`
}

// BoolPtr is a small helper for building optional annotation fields.
func BoolPtr(b bool) *bool { return &b }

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

// InitializeRequest is the params of the initialize request.
type InitializeRequest struct {
	ProtocolVersion string          `json:"protocolVersion"`
	Capabilities    json.RawMessage `json:"capabilities"`
	ClientInfo      Implementation  `json:"clientInfo"`
}

// InitializeResult is the result of initialize.
type InitializeResult struct {
	ProtocolVersion string          `json:"protocolVersion"`
	Capabilities    ServerCaps      `json:"capabilities"`
	ServerInfo      Implementation  `json:"serverInfo"`
	Instructions    string          `json:"instructions,omitempty"`
}

// ServerCaps advertises what the server supports.
type ServerCaps struct {
	Tools *ToolsCaps `json:"tools,omitempty"`
}

// ToolsCaps advertises tools support.
type ToolsCaps struct {
	ListChanged bool `json:"listChanged,omitempty"`
}
