// Package transport implements the MCP transports: stdio for local
// clients and streamable HTTP for remote ones, sharing one server handler.
//
// Both transports are bidirectional: besides answering client requests they
// can push server→client requests (elicitation/create for the ask_user
// tool) and notifications (tools/list_changed, notifications/tasks).
package transport

import (
	"bufio"
	"context"
	"encoding/json"
	"fmt"
	"io"
	"os"
	"strconv"
	"sync"

	"github.com/reaver961025/godot-mcp-extended/internal/clientio"
	"github.com/reaver961025/godot-mcp-extended/internal/jsonrpc"
	"github.com/reaver961025/godot-mcp-extended/internal/server"
)

// stdioWriter is the RequestWriter side of the stdio session: it pushes
// JSON-RPC requests toward the MCP client.
type stdioWriter struct {
	write func(v any) error
}

// WriteRequest implements clientio.RequestWriter.
func (w *stdioWriter) WriteRequest(id int64, method string, params map[string]any) error {
	req := map[string]any{"jsonrpc": "2.0", "id": id, "method": method}
	if params != nil {
		req["params"] = params
	}
	return w.write(req)
}

// RunStdio serves MCP over stdin/stdout, one JSON-RPC message per line.
// It blocks until stdin closes or the context is canceled. Logs go to
// stderr only (stdout is reserved for the protocol).
//
// Concurrency model: inbound requests run on a goroutine each (a long tool
// call must not block elicitation requests pushed to the client); outbound
// writes are serialized by a mutex.
func RunStdio(ctx context.Context, h *server.Handler) error {
	reader := bufio.NewReader(os.Stdin)
	writer := bufio.NewWriter(os.Stdout)
	var wmu sync.Mutex

	writeMessage := func(v any) error {
		raw, err := json.Marshal(v)
		if err != nil {
			return err
		}
		wmu.Lock()
		defer wmu.Unlock()
		if _, err := writer.Write(append(raw, '\n')); err != nil {
			return err
		}
		return writer.Flush()
	}

	sess := clientio.NewSession()
	h.SetDefaultSession(sess)
	sess.SetWriter(&stdioWriter{write: writeMessage})
	stdioBroadcast = func(raw []byte) { _ = writeMessage(raw) }

	var wg sync.WaitGroup
	defer wg.Wait()

	// Wire tools/list_changed notifications to stdout.
	h.OnToolsListChanged = func() {
		n, err := jsonrpc.NewNotification("notifications/tools/list_changed", nil)
		if err == nil {
			_ = writeMessage(n)
		}
	}

	for {
		select {
		case <-ctx.Done():
			return ctx.Err()
		default:
		}
		line, err := reader.ReadBytes('\n')
		if err != nil {
			if err == io.EOF {
				return nil
			}
			return err
		}
		if len(trimSpaceBytes(line)) == 0 {
			continue
		}

		// A client RESPONSE to a server→client request: resolve the pending
		// waiter without touching the dispatcher.
		if routeClientResponse(sess, line) {
			continue
		}

		wg.Add(1)
		go func(line []byte) {
			defer wg.Done()
			resp := h.HandleMessageFor(sess, line)
			if resp != nil {
				_ = writeMessage(resp)
			}
		}(append([]byte(nil), line...))
	}
}

// routeClientResponse detects replies to server→client requests (an id and
// no method) and hands them to the session. Returns true when consumed.
func routeClientResponse(sess *clientio.Session, line []byte) bool {
	var probe struct {
		ID     json.RawMessage `json:"id"`
		Method string          `json:"method"`
	}
	if err := json.Unmarshal(line, &probe); err != nil || probe.Method != "" {
		return false
	}
	if len(probe.ID) == 0 {
		return false
	}
	var idf float64
	if err := json.Unmarshal(probe.ID, &idf); err != nil {
		return false
	}
	var envelope struct {
		Result map[string]any `json:"result"`
	}
	_ = json.Unmarshal(line, &envelope)
	if envelope.Result == nil {
		envelope.Result = map[string]any{}
	}
	sess.Resolve(int64(idf), envelope.Result)
	return true
}

// stdioSessionID identifies the single stdio session in diagnostics.
const stdioSessionID = "stdio"

// stdioBroadcast receives pre-marshaled JSON-RPC messages that must reach
// the stdio client (notifications/tasks). It is set by RunStdio and stays
// valid across reconnects within the process lifetime.
var stdioBroadcast func(raw []byte)

// BroadcastStdioRaw pushes one raw JSON-RPC message to the stdio client.
// No-op before the stdio transport started.
func BroadcastStdioRaw(raw []byte) {
	if stdioBroadcast != nil {
		stdioBroadcast(append([]byte(nil), raw...))
	}
}

var _ = strconv.Itoa

func trimSpaceBytes(b []byte) []byte {
	start, end := 0, len(b)
	for start < end && (b[start] == ' ' || b[start] == '\t' || b[start] == '\r' || b[start] == '\n') {
		start++
	}
	for end > start && (b[end-1] == ' ' || b[end-1] == '\t' || b[end-1] == '\r' || b[end-1] == '\n') {
		end--
	}
	return b[start:end]
}

// session is one HTTP client session.
type session struct {
	id      string
	handler *server.Handler
	// notify is the channel over which notifications AND server→client
	// requests are pushed to the SSE stream of the session.
	notify chan []byte
	caps   clientio.Session
}

// newSession builds one HTTP session.
func newSession(id string, proto *server.Handler) *session {
	s := &session{id: id, handler: proto, notify: make(chan []byte, 32)}
	s.caps.SetWriter(&sseWriter{sess: s})
	return s
}

// sseWriter is the RequestWriter side of an HTTP session: requests travel
// on the GET /mcp SSE stream as `event: message` frames.
type sseWriter struct {
	sess *session
}

// WriteRequest implements clientio.RequestWriter.
func (w *sseWriter) WriteRequest(id int64, method string, params map[string]any) error {
	req := map[string]any{"jsonrpc": "2.0", "id": id, "method": method}
	if params != nil {
		req["params"] = params
	}
	raw, err := json.Marshal(req)
	if err != nil {
		return err
	}
	select {
	case w.sess.notify <- raw:
		return nil
	default:
		return fmt.Errorf("sse stream backlog full")
	}
}

// sessionManager tracks HTTP sessions.
type sessionManager struct {
	mu       sync.Mutex
	sessions map[string]*session
}

func newSessionManager() *sessionManager {
	return &sessionManager{sessions: map[string]*session{}}
}

func (m *sessionManager) newSession(id string, proto *server.Handler) *session {
	s := newSession(id, proto)
	m.mu.Lock()
	m.sessions[id] = s
	m.mu.Unlock()
	return s
}

func (m *sessionManager) get(id string) (*session, bool) {
	m.mu.Lock()
	defer m.mu.Unlock()
	s, ok := m.sessions[id]
	return s, ok
}

func (m *sessionManager) remove(id string) {
	m.mu.Lock()
	delete(m.sessions, id)
	m.mu.Unlock()
}

// sessionCount reports the number of live sessions (diagnostics).
func (m *sessionManager) sessionCount() int {
	m.mu.Lock()
	defer m.mu.Unlock()
	return len(m.sessions)
}
