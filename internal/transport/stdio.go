// Package transport implements the MCP transports: stdio for local
// clients and streamable HTTP for remote ones, sharing one server handler.
package transport

import (
	"bufio"
	"context"
	"encoding/json"
	"fmt"
	"io"
	"os"
	"sync"

	"github.com/reaver961025/godot-mcp-extended/internal/jsonrpc"
	"github.com/reaver961025/godot-mcp-extended/internal/server"
)

// RunStdio serves MCP over stdin/stdout, one JSON-RPC message per line.
// It blocks until stdin closes or the context is canceled. Logs go to
// stderr only (stdout is reserved for the protocol).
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
		if len(line) == 0 {
			continue
		}
		// Blank or whitespace-only lines are skipped.
		if string(trimSpaceBytes(line)) == "" {
			continue
		}
		resp := h.HandleMessage(line)
		if resp != nil {
			if err := writeMessage(resp); err != nil {
				return err
			}
		}
	}
}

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
	// notify is the channel over which tools/list_changed notifications
	// are pushed to the SSE stream of the session.
	notify chan jsonrpc.Notification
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
	s := &session{id: id, handler: proto, notify: make(chan jsonrpc.Notification, 16)}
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

var _ = fmt.Sprintf
