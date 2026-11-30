// Package jsonrpc implements a minimal, allocation-conscious JSON-RPC 2.0
// message model as defined by https://www.jsonrpc.org/specification.
//
// The MCP protocol layers on top of JSON-RPC 2.0, so this package is the
// shared vocabulary of every transport (stdio and HTTP) in this project.
package jsonrpc

import "encoding/json"

// Standard JSON-RPC 2.0 error codes plus the MCP-specific range.
const (
	CodeParseError     = -32700
	CodeInvalidRequest = -32600
	CodeMethodNotFound = -32601
	CodeInvalidParams  = -32602
	CodeInternalError  = -32603

	// CodeMCPError is the start of the server-defined range reserved by the
	// MCP specification for implementation-defined server errors.
	CodeMCPError = -32000
)

// Request is an incoming JSON-RPC request or notification.
// ID is nil for notifications (a JSON-RPC notification carries no id).
type Request struct {
	JSONRPC string          `json:"jsonrpc"`
	ID      json.RawMessage `json:"id,omitempty"`
	Method  string          `json:"method"`
	Params  json.RawMessage `json:"params,omitempty"`
}

// IsNotification reports whether the request has no id and therefore expects
// no response.
func (r *Request) IsNotification() bool {
	return len(r.ID) == 0 || string(r.ID) == "null"
}

// Response is an outgoing JSON-RPC response. Exactly one of Result and Error
// must be set.
type Response struct {
	JSONRPC string          `json:"jsonrpc"`
	ID      json.RawMessage `json:"id"`
	Result  json.RawMessage `json:"result,omitempty"`
	Error   *Error          `json:"error,omitempty"`
}

// Error is a JSON-RPC error object.
type Error struct {
	Code    int             `json:"code"`
	Message string          `json:"message"`
	Data    json.RawMessage `json:"data,omitempty"`
}

// NewResult builds a success response echoing the request id.
func NewResult(id json.RawMessage, result any) *Response {
	raw, err := json.Marshal(result)
	if err != nil {
		return NewError(id, CodeInternalError, "failed to marshal result: "+err.Error(), nil)
	}
	return &Response{JSONRPC: "2.0", ID: id, Result: raw}
}

// NewError builds an error response echoing the request id.
func NewError(id json.RawMessage, code int, message string, data any) *Response {
	var dataRaw json.RawMessage
	if data != nil {
		raw, err := json.Marshal(data)
		if err != nil {
			return &Response{
				JSONRPC: "2.0",
				ID:      id,
				Error:   &Error{Code: CodeInternalError, Message: "failed to marshal error data"},
			}
		}
		dataRaw = raw
	}
	return &Response{
		JSONRPC: "2.0",
		ID:      id,
		Error:   &Error{Code: code, Message: message, Data: dataRaw},
	}
}

// Notification is an outgoing server-initiated notification (no id).
type Notification struct {
	JSONRPC string          `json:"jsonrpc"`
	Method  string          `json:"method"`
	Params  json.RawMessage `json:"params,omitempty"`
}

// NewNotification builds a server notification.
func NewNotification(method string, params any) (*Notification, error) {
	n := &Notification{JSONRPC: "2.0", Method: method}
	if params != nil {
		raw, err := json.Marshal(params)
		if err != nil {
			return nil, err
		}
		n.Params = raw
	}
	return n, nil
}
