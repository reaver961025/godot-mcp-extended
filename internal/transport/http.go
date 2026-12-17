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

	"github.com/reaver961025/godot-mcp-extended/internal/clientio"
	"github.com/reaver961025/godot-mcp-extended/internal/jsonrpc"
	"github.com/reaver961025/godot-mcp-extended/internal/server"
)

// HTTPServer serves MCP over streamable HTTP with session management.
//
// Endpoints:
//
//	POST /mcp    JSON-RPC message (Accept: application/json, text/event-stream)
//	GET  /mcp    SSE stream of server notifications and server→client requests
//	             (elicitation/create for ask_user, notifications/tasks, ...)
//	DELETE /mcp  End a session
//	GET  /health Liveness probe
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
func (s *HTTPServer) NotifyToolsListChanged() {
	n, err := jsonrpc.NewNotification("notifications/tools/list_changed", nil)
	if err == nil {
		raw, _ := json.Marshal(n)
		s.broadcastRaw(raw)
	}
}

// NotifyAllRaw pushes one pre-marshaled JSON-RPC message (notification or
// server→client request, e.g. notifications/tasks) to every session stream.
func (s *HTTPServer) NotifyAllRaw(raw []byte) {
	s.broadcastRaw(raw)
}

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

	// A response to a server→client request (elicitation/create): route it
	// to the pending waiter; it is not a dispatcher message.
	if routeSessionResponse(sess, body) {
		w.WriteHeader(http.StatusAccepted)
		return
	}

	resp := s.handler.HandleMessageFor(sessSession(sess), body)

	// initialize mints a new session.
	if resp != nil && resp.Result != nil && strings.Contains(string(body), "\"initialize\"") {
		id, err := randomSessionID()
		if err == nil {
			if sess == nil {
				sess = s.sessions.newSession(id, s.handler)
				w.Header().Set("Mcp-Session-Id", id)
			}
		}
	}

	// The client may accept either JSON or SSE. We answer JSON unless the
	// client only accepts SSE, in which case we open an event stream that
	// carries this response and stays open for notifications.
	accept := r.Header.Get("Accept")
	if strings.Contains(accept, "text/event-stream") && !strings.Contains(accept, "application/json") {
		s.sseRespond(w, r, resp, sess)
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

// routeSessionResponse detects a client reply to a server→client request.
func routeSessionResponse(sess *session, body []byte) bool {
	if sess == nil {
		return false
	}
	var probe struct {
		ID     json.RawMessage `json:"id"`
		Method string          `json:"method"`
	}
	if err := json.Unmarshal(body, &probe); err != nil || probe.Method != "" || len(probe.ID) == 0 {
		return false
	}
	var envelope struct {
		Result map[string]any `json:"result"`
	}
	_ = json.Unmarshal(body, &envelope)
	if envelope.Result == nil {
		envelope.Result = map[string]any{}
	}
	var idf float64
	if err := json.Unmarshal(probe.ID, &idf); err != nil {
		return false
	}
	return sess.caps.Resolve(int64(idf), envelope.Result)
}

// sessSession adapts the HTTP session to the dispatcher's session type.
func sessSession(s *session) *clientio.Session {
	if s == nil {
		return nil
	}
	return &s.caps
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
		case raw := <-sess.notify:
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
func (s *HTTPServer) sseRespond(w http.ResponseWriter, r *http.Request, resp *jsonrpc.Response, sess *session) {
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
	done := r.Context().Done()
	for {
		select {
		case raw := <-sess.notify:
			fmt.Fprintf(w, "event: message\ndata: %s\n\n", raw)
			flusher.Flush()
		case <-done:
			return
		}
	}
}

// broadcastRaw pushes one pre-marshaled JSON-RPC message to every live
// session stream.
func (s *HTTPServer) broadcastRaw(raw []byte) {
	s.sessions.mu.Lock()
	defer s.sessions.mu.Unlock()
	for _, sess := range s.sessions.sessions {
		select {
		case sess.notify <- append([]byte(nil), raw...):
		default: // slow consumer; drop rather than block
		}
	}
}

// broadcastToClientCaps applies a cap update to every session (single
// server handler shared across sessions; caps are per session).
var _ = sync.Mutex{}

func randomSessionID() (string, error) {
	buf := make([]byte, 16)
	if _, err := rand.Read(buf); err != nil {
		return "", err
	}
	return hex.EncodeToString(buf), nil
}

// ensure clientio stays referenced (session caps use it).
var _ = clientio.NewSession
