package transport

import (
	"context"
	"crypto/rand"
	"crypto/subtle"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"strings"
	"sync"
	"time"

	"github.com/reaver961025/godot-mcp-extended/internal/jsonrpc"
	"github.com/reaver961025/godot-mcp-extended/internal/server"
)

// HTTPServer serves MCP over streamable HTTP with session management.
//
// Endpoints:
//
//	POST /mcp           JSON-RPC message (Accept: application/json, text/event-stream)
//	GET  /mcp           SSE stream of server notifications (tools/list_changed)
//	DELETE /mcp         End a session
//	GET  /health        Liveness probe
//
// Every /mcp request must carry a bearer token when one was configured.
type HTTPServer struct {
	handler  *server.Handler
	addr     string
	token    string
	sessions *sessionManager
	http     *http.Server
}

// NewHTTPServer builds the server. A non-empty token requires
// Authorization: Bearer <token> on /mcp requests.
func NewHTTPServer(h *server.Handler, addr string, token string) *HTTPServer {
	s := &HTTPServer{handler: h, addr: addr, token: token, sessions: newSessionManager()}
	mux := http.NewServeMux()
	mux.HandleFunc("/mcp", s.handleMCP)
	mux.HandleFunc("/health", s.handleHealth)
	s.http = &http.Server{Addr: addr, Handler: mux}
	return s
}

// Start begins serving; it returns when the server stops.
func (s *HTTPServer) Start() error {
	err := s.http.ListenAndServe()
	if err == http.ErrServerClosed {
		return nil
	}
	return err
}

// Shutdown gracefully stops the server.
func (s *HTTPServer) Shutdown(ctx context.Context) error {
	return s.http.Shutdown(ctx)
}

// Addr returns the configured listen address.
func (s *HTTPServer) Addr() string { return s.addr }

// NotifyToolsListChanged pushes a tools/list_changed notification to every
// live session stream.
func (s *HTTPServer) NotifyToolsListChanged() { s.broadcastListChanged() }

func (s *HTTPServer) handleHealth(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Content-Type", "application/json")
	fmt.Fprintf(w, `{"status":"ok","sessions":%d}`, s.sessions.sessionCount())
}

// authorize validates the bearer token when one is configured.
func (s *HTTPServer) authorize(r *http.Request) bool {
	if s.token == "" {
		return true
	}
	auth := r.Header.Get("Authorization")
	const prefix = "Bearer "
	if !strings.HasPrefix(auth, prefix) {
		return false
	}
	got := strings.TrimSpace(auth[len(prefix):])
	return subtle.ConstantTimeCompare([]byte(got), []byte(s.token)) == 1
}

// handleMCP implements the streamable HTTP transport.
func (s *HTTPServer) handleMCP(w http.ResponseWriter, r *http.Request) {
	if !s.authorize(r) {
		http.Error(w, "unauthorized", http.StatusUnauthorized)
		return
	}
	switch r.Method {
	case http.MethodPost:
		s.handlePost(w, r)
	case http.MethodGet:
		s.handleGet(w, r)
	case http.MethodDelete:
		s.handleDelete(w, r)
	default:
		w.Header().Set("Allow", "POST, GET, DELETE")
		http.Error(w, "method not allowed", http.StatusMethodNotAllowed)
	}
}

// sessionIDOf extracts the Mcp-Session-Id header.
func sessionIDOf(r *http.Request) string {
	return r.Header.Get("Mcp-Session-Id")
}

// handlePost processes one JSON-RPC message. The first message must be
// initialize, which mints the session id.
func (s *HTTPServer) handlePost(w http.ResponseWriter, r *http.Request) {
	body, err := io.ReadAll(io.LimitReader(r.Body, 4<<20))
	if err != nil {
		http.Error(w, "read body", http.StatusBadRequest)
		return
	}

	sid := sessionIDOf(r)
	var sess *session
	if sid != "" {
		var ok bool
		sess, ok = s.sessions.get(sid)
		if !ok {
			http.Error(w, "session not found", http.StatusNotFound)
			return
		}
	}

	resp := s.handler.HandleMessage(body)

	// initialize mints a new session.
	if resp != nil && resp.Result != nil && strings.Contains(string(body), "\"initialize\"") {
		id, err := randomSessionID()
		if err == nil {
			if sess == nil {
				sess = s.sessions.newSession(id, s.handler)
				w.Header().Set("Mcp-Session-Id", id)
				// Route future list-changed notifications to all sessions.
				sess.handler.OnToolsListChanged = s.NotifyToolsListChanged
			}
		}
	}

	// The client may accept either JSON or SSE. We answer JSON unless the
	// client only accepts SSE, in which case we open an event stream that
	// carries this response and stays open for notifications.
	accept := r.Header.Get("Accept")
	if strings.Contains(accept, "text/event-stream") && !strings.Contains(accept, "application/json") {
		s.sseRespond(w, resp, sess)
		return
	}

	w.Header().Set("Content-Type", "application/json")
	if resp == nil {
		// Notification from the client: 202 Accepted with no body.
		w.WriteHeader(http.StatusAccepted)
		return
	}
	enc := json.NewEncoder(w)
	_ = enc.Encode(resp)
}

// handleGet opens the SSE notification stream for a session.
func (s *HTTPServer) handleGet(w http.ResponseWriter, r *http.Request) {
	sid := sessionIDOf(r)
	sess, ok := s.sessions.get(sid)
	if !ok {
		http.Error(w, "session not found", http.StatusNotFound)
		return
	}
	flusher, ok := w.(http.Flusher)
	if !ok {
		http.Error(w, "streaming unsupported", http.StatusInternalServerError)
		return
	}
	w.Header().Set("Content-Type", "text/event-stream")
	w.Header().Set("Cache-Control", "no-cache")
	fmt.Fprint(w, ": stream open\n\n")
	flusher.Flush()

	for {
		select {
		case n := <-sess.notify:
			raw, err := json.Marshal(n)
			if err != nil {
				continue
			}
			fmt.Fprintf(w, "event: message\ndata: %s\n\n", raw)
			flusher.Flush()
		case <-r.Context().Done():
			return
		case <-time.After(30 * time.Second):
			fmt.Fprint(w, ": keepalive\n\n")
			flusher.Flush()
		}
	}
}

// handleDelete terminates a session.
func (s *HTTPServer) handleDelete(w http.ResponseWriter, r *http.Request) {
	sid := sessionIDOf(r)
	if sid == "" {
		http.Error(w, "missing session id", http.StatusBadRequest)
		return
	}
	s.sessions.remove(sid)
	w.WriteHeader(http.StatusOK)
}

// sseRespond writes the response as a single SSE event and keeps the stream
// open for notifications (streamable HTTP, SSE-responses variant).
func (s *HTTPServer) sseRespond(w http.ResponseWriter, resp *jsonrpc.Response, sess *session) {
	flusher, ok := w.(http.Flusher)
	if !ok {
		http.Error(w, "streaming unsupported", http.StatusInternalServerError)
		return
	}
	w.Header().Set("Content-Type", "text/event-stream")
	w.Header().Set("Cache-Control", "no-cache")
	if resp != nil {
		raw, _ := json.Marshal(resp)
		fmt.Fprintf(w, "event: message\ndata: %s\n\n", raw)
		flusher.Flush()
	}
	if sess == nil {
		return
	}
	for {
		select {
		case n := <-sess.notify:
			raw, err := json.Marshal(n)
			if err != nil {
				continue
			}
			fmt.Fprintf(w, "event: message\ndata: %s\n\n", raw)
			flusher.Flush()
		case <-w.(interface{ Done() <-chan struct{} }).Done():
			return
		}
	}
}

// broadcastListChanged pushes a tools/list_changed notification to every
// live session stream.
func (s *HTTPServer) broadcastListChanged() {
	n, err := jsonrpc.NewNotification("notifications/tools/list_changed", nil)
	if err != nil {
		return
	}
	s.sessions.mu.Lock()
	defer s.sessions.mu.Unlock()
	for _, sess := range s.sessions.sessions {
		select {
		case sess.notify <- *n:
		default: // slow consumer; drop rather than block
		}
	}
}

func randomSessionID() (string, error) {
	buf := make([]byte, 16)
	if _, err := rand.Read(buf); err != nil {
		return "", err
	}
	return hex.EncodeToString(buf), nil
}

// compile-time guard: sessions map stays behind the mutex.
var _ sync.Mutex
