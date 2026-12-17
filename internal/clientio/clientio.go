// Package clientio abstracts the server-to-client request channel that the
// MCP protocol needs for elicitation/create. stdio and streamable HTTP each
// provide one implementation; tool handlers only see the interface.
//
// The channel also reports what the client declared in initialize so the
// server can degrade gracefully: when the client cannot take elicitation
// requests, interactive tools fall back to Multi Round-Trip Requests
// (InputRequiredResult, MCP 2026-07-28) or a clean error.
package clientio

import (
	"context"
	"fmt"
	"sync"
	"time"
)

// ClientChannel is one client session's reverse direction (server → client).
type ClientChannel interface {
	// Request sends a JSON-RPC request to the client and waits for its
	// correlated response. The result is the decoded response result.
	Request(ctx context.Context, method string, params map[string]any) (map[string]any, error)
}

// ClientCaps records what the client declared during initialize (plus the
// per-request _meta capabilities of the stateless 2026-07-28 core).
type ClientCaps struct {
	// Elicitation modes the client declared: "form", "url" (empty when the
	// client did not declare the capability).
	Elicitation map[string]bool
	// Tasks is true when the client declared the tasks capability
	// (2025-11-25 core) or the tasks extension (2026 framing).
	Tasks bool
	// TasksOptIn is the per-request tasks opt-in of the extension framing
	// (io.modelcontextprotocol/tasks in _meta). It resets after each
	// request that consumed it.
	TasksOptIn bool
	// ClientName/ClientVersion identify the client for activity feeds.
	ClientName    string
	ClientVersion string
	// ProtocolVersion negotiated ("" for stateless requests without
	// initialize).
	ProtocolVersion string
}

// SupportsElicitation reports whether the client accepts the given mode.
func (c ClientCaps) SupportsElicitation(mode string) bool {
	if mode == "" {
		mode = "form"
	}
	return c.Elicitation[mode]
}

// Session is the concrete per-connection state shared by transports:
// pending server→client requests correlated by id, the client caps, and the
// per-request state consumed by the dispatcher (MRTR continuation tokens
// and inputResponses).
type Session struct {
	mu      sync.Mutex
	pending map[int64]chan map[string]any
	nextID  int64
	caps    ClientCaps
	// writer pushes server→client requests onto the wire (elicitation).
	writer RequestWriter
	// initialized becomes true after initialize/initialized.
	initialized bool
	// per-request MRTR state.
	inputResponses map[string]any
	requestState   string
}

// NewSession builds an empty session.
func NewSession() *Session {
	return &Session{pending: map[int64]chan map[string]any{}}
}

// SetWriter installs the transport-side request writer so the session can
// send server→client requests (elicitation/create).
func (s *Session) SetWriter(w RequestWriter) {
	s.mu.Lock()
	defer s.mu.Unlock()
	s.writer = w
}

// ElicitWriter returns the installed writer, or nil.
func (s *Session) ElicitWriter() ClientChannel {
	s.mu.Lock()
	w := s.writer
	s.mu.Unlock()
	if w == nil {
		return nil
	}
	return SessionChannel{Session: s, Writer: w}
}

// SetInitialized marks the handshake as complete.
func (s *Session) SetInitialized() {
	s.mu.Lock()
	s.initialized = true
	s.mu.Unlock()
}

// Initialized reports whether initialize/initialized ran.
func (s *Session) Initialized() bool {
	s.mu.Lock()
	defer s.mu.Unlock()
	return s.initialized
}

// StoreInputResponses parks the MRTR answers of the current request until
// the dispatcher consumes them.
func (s *Session) StoreInputResponses(responses map[string]any) {
	s.mu.Lock()
	s.inputResponses = responses
	s.mu.Unlock()
}

// PopInputResponses returns and clears the parked inputResponses.
func (s *Session) PopInputResponses() map[string]any {
	s.mu.Lock()
	defer s.mu.Unlock()
	res := s.inputResponses
	s.inputResponses = nil
	return res
}

// StoreRequestState parks the MRTR continuation token of the current
// request.
func (s *Session) StoreRequestState(token string) {
	s.mu.Lock()
	s.requestState = token
	s.mu.Unlock()
}

// PopRequestState returns and clears the parked continuation token.
func (s *Session) PopRequestState() string {
	s.mu.Lock()
	defer s.mu.Unlock()
	tok := s.requestState
	s.requestState = ""
	return tok
}

// SetTasksOptIn flags the per-request tasks extension opt-in.
func (s *Session) SetTasksOptIn(v bool) {
	s.mu.Lock()
	s.caps.TasksOptIn = v
	s.mu.Unlock()
}

// Caps returns the client capabilities.
func (s *Session) Caps() ClientCaps {
	s.mu.Lock()
	defer s.mu.Unlock()
	return s.caps
}

// SetCaps replaces the client capabilities (initialize and the 2026-07-28
// per-request _meta both flow through here).
func (s *Session) SetCaps(c ClientCaps) {
	s.mu.Lock()
	defer s.mu.Unlock()
	if c.ClientName == "" {
		c.ClientName = s.caps.ClientName
	}
	if c.ProtocolVersion == "" {
		c.ProtocolVersion = s.caps.ProtocolVersion
	}
	if c.Elicitation == nil {
		c.Elicitation = s.caps.Elicitation
	}
	if !c.Tasks {
		c.Tasks = s.caps.Tasks
	}
	s.caps = c
}

// nextRequestID allocates a request id. Godot-bridge ids live in a
// different space; this id only travels to the MCP client.
func (s *Session) nextRequestID() int64 {
	s.mu.Lock()
	defer s.mu.Unlock()
	s.nextID++
	return s.nextID
}

// SendRequest writes a JSON-RPC request via the supplied writer and waits
// for the correlated client response.
func (s *Session) SendRequest(ctx context.Context, w RequestWriter, method string, params map[string]any) (map[string]any, error) {
	id := s.nextRequestID()
	ch := make(chan map[string]any, 1)
	s.mu.Lock()
	s.pending[id] = ch
	s.mu.Unlock()

	if err := w.WriteRequest(id, method, params); err != nil {
		s.mu.Lock()
		delete(s.pending, id)
		s.mu.Unlock()
		return nil, fmt.Errorf("write %s request: %w", method, err)
	}

	timer := time.NewTimer(120 * time.Second)
	defer timer.Stop()
	select {
	case res := <-ch:
		return res, nil
	case <-ctx.Done():
		s.mu.Lock()
		delete(s.pending, id)
		s.mu.Unlock()
		return nil, ctx.Err()
	case <-timer.C:
		s.mu.Lock()
		delete(s.pending, id)
		s.mu.Unlock()
		return nil, fmt.Errorf("%s timed out after 120s", method)
	}
}

// Resolve routes a client response (an incoming message that carries an id
// but no method) to the waiting Request call. It returns false when no
// request is waiting for that id.
func (s *Session) Resolve(id int64, result map[string]any) bool {
	s.mu.Lock()
	ch, ok := s.pending[id]
	if ok {
		delete(s.pending, id)
	}
	s.mu.Unlock()
	if !ok {
		return false
	}
	select {
	case ch <- result:
	default:
	}
	return true
}

// PendingCount reports how many server→client requests are in flight
// (diagnostics).
func (s *Session) PendingCount() int {
	s.mu.Lock()
	defer s.mu.Unlock()
	return len(s.pending)
}

// RequestWriter is what a transport provides to push raw JSON-RPC requests
// onto the wire toward the client.
type RequestWriter interface {
	WriteRequest(id int64, method string, params map[string]any) error
}

// SessionChannel adapts a Session + RequestWriter into the ClientChannel
// interface used by tool handlers.
type SessionChannel struct {
	Session *Session
	Writer  RequestWriter
}

// Request implements ClientChannel.
func (c SessionChannel) Request(ctx context.Context, method string, params map[string]any) (map[string]any, error) {
	return c.Session.SendRequest(ctx, c.Writer, method, params)
}
