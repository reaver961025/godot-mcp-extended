// Package runtimehub implements the server side of the runtime channel: a
// WebSocket listener that running games connect to via a small autoload
// agent (addons/godot_mcp_extended/runtime/runtime_agent.gd).
//
// While the editor bridge dials out to the editor, the runtime channel is
// the reverse: the game dials in. Discovery stays symmetric — the agent
// scans the same fixed band (6670-6689, pin with GODOT_MCP_RUNTIME_PORT)
// and authenticates with the per-instance token published in the shared
// machine registry, so no new registry schema is needed.
//
// Wire format mirrors the editor bridge: one JSON object per text frame,
// JSON-RPC 2.0, with the auth handshake as the first frame:
//
//	Game -> Hub:  {"auth":"<hex>","version":"1.0.0","project_path":"...","pid":123}
//	Game -> Hub:  {"jsonrpc":"2.0","id":1,"method":"get_tree","params":{}}
//	Hub -> Game:  {"jsonrpc":"2.0","id":1,"result":{"success":true,...}}
package runtimehub

import (
	"context"
	"encoding/json"
	"fmt"
	"log"
	"net"
	"net/http"
	"os"
	"path/filepath"
	"strconv"
	"sync"
	"time"

	"github.com/gorilla/websocket"

	"github.com/reaver961025/godot-mcp-extended/internal/bridge"
)

// Port band the hub listens on and the game agent scans. GODOT_MCP_RUNTIME_PORT
// pins a specific port.
const (
	portMin = 6670
	portMax = 6689
)

// authFrame is the first frame a game agent sends after dialing.
type authFrame struct {
	Auth        string `json:"auth"`
	Version     string `json:"version"`
	ProjectPath string `json:"project_path"`
	PID         int    `json:"pid"`
}

// GameConn is one attached game.
type GameConn struct {
	mu           sync.Mutex
	conn         *websocket.Conn
	projectPath  string
	godotVersion string
	pid          int
	pending      map[int64]chan *bridge.WireResponse
	nextID       int64
}

// Hub owns the listener and every attached game.
type Hub struct {
	mu      sync.Mutex
	games   map[string]*GameConn // keyed by canonical project path
	port    int
	started bool
	// statusNotify fires whenever a game connects or disconnects; the Go
	// server relays it to the editor panel (mcp.runtime_status).
	statusNotify func(map[string]any)
}

// New creates the hub. Call Start to bind the listener.
func New() *Hub {
	return &Hub{games: map[string]*GameConn{}}
}

// SetStatusNotify wires the connection-change callback (editor panel).
func (h *Hub) SetStatusNotify(fn func(map[string]any)) {
	h.mu.Lock()
	h.statusNotify = fn
	h.mu.Unlock()
}

// pushStatus reports the current runtime connection state to the listener.
func (h *Hub) pushStatus(connected bool, projectPath string, pid int) {
	h.mu.Lock()
	fn := h.statusNotify
	h.mu.Unlock()
	if fn == nil {
		return
	}
	status := map[string]any{
		"connected": connected,
		"ts":        time.Now().UnixMilli(),
	}
	if projectPath != "" {
		status["project_path"] = projectPath
	}
	if pid > 0 {
		status["pid"] = pid
	}
	fn(status)
}

// Start binds the first free port in the band (or the pinned port) and
// serves connections in the background. Non-fatal on failure: the server
// still works, runtime tools just report "hub unavailable".
func (h *Hub) Start() {
	pinned := 0
	if v := os.Getenv("GODOT_MCP_RUNTIME_PORT"); v != "" {
		if p, err := strconv.Atoi(v); err == nil && p > 0 && p < 65536 {
			pinned = p
		}
	}
	var ln net.Listener
	ports := []int{}
	if pinned > 0 {
		ports = []int{pinned}
	} else {
		for p := portMin; p <= portMax; p++ {
			ports = append(ports, p)
		}
	}
	for _, p := range ports {
		l, err := net.Listen("tcp", fmt.Sprintf("127.0.0.1:%d", p))
		if err == nil {
			ln = l
			break
		}
	}
	if ln == nil {
		log.Printf("runtimehub: no free port in band %d-%d; runtime tools disabled", portMin, portMax)
		return
	}
	h.mu.Lock()
	h.port = ln.Addr().(*net.TCPAddr).Port
	h.started = true
	h.mu.Unlock()

	upgrader := websocket.Upgrader{CheckOrigin: func(*http.Request) bool { return true }}
	srv := &http.Server{
		Handler: http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			h.serve(w, r, upgrader)
		}),
	}
	go func() { _ = srv.Serve(ln) }()
	log.Printf("runtimehub: listening on 127.0.0.1:%d", h.port)
}

// Port returns the listening port (0 when the hub did not start).
func (h *Hub) Port() int {
	h.mu.Lock()
	defer h.mu.Unlock()
	return h.port
}

// serve upgrades an HTTP request to WebSocket and runs the auth handshake.
// A bad token or unknown project is answered with close code 1008,
// mirroring the editor bridge.
func (h *Hub) serve(w http.ResponseWriter, r *http.Request, upgrader websocket.Upgrader) {
	conn, err := upgrader.Upgrade(w, r, nil)
	if err != nil {
		return
	}
	defer conn.Close()

	var frame authFrame
	if err := conn.ReadJSON(&frame); err != nil {
		return
	}
	if !h.authOK(frame) {
		_ = conn.WriteControl(websocket.CloseMessage,
			websocket.FormatCloseMessage(1008, "runtime auth rejected (unknown project or stale token)"),
			time.Now().Add(time.Second))
		return
	}
	// Auth ack: the agent waits for it, mirroring the editor bridge.
	_ = conn.WriteJSON(map[string]any{
		"authed":        true,
		"version":       "1.0.0",
		"godot_version": frame.Version,
		"project_path":  frame.ProjectPath,
	})

	game := &GameConn{
		conn:         conn,
		projectPath:  filepath.ToSlash(filepath.Clean(frame.ProjectPath)),
		godotVersion: frame.Version,
		pid:          frame.PID,
		pending:      map[int64]chan *bridge.WireResponse{},
	}
	h.mu.Lock()
	if old, ok := h.games[game.projectPath]; ok {
		old.mu.Lock()
		c := old.conn
		old.conn = nil
		old.mu.Unlock()
		if c != nil {
			c.Close() // a newer run of the same project replaces the old game
		}
	}
	h.games[game.projectPath] = game
	h.mu.Unlock()
	log.Printf("runtimehub: game attached pid=%d project=%s (godot %s)", game.pid, game.projectPath, frame.Version)
	h.pushStatus(true, game.projectPath, game.pid)

	game.readLoop(func() {
		h.mu.Lock()
		defer h.mu.Unlock()
		if h.games[game.projectPath] == game {
			delete(h.games, game.projectPath)
		}
	})
	log.Printf("runtimehub: game detached pid=%d project=%s", game.pid, game.projectPath)
	h.pushStatus(false, game.projectPath, game.pid)
}

// authOK validates the game's handshake against the shared machine registry:
// the token must match a published editor instance and the claimed project
// path must be that instance's project.
func (h *Hub) authOK(frame authFrame) bool {
	entries, err := bridge.ReadRegistry()
	if err != nil || len(entries) == 0 {
		return false
	}
	want := filepath.ToSlash(filepath.Clean(frame.ProjectPath))
	for _, e := range entries {
		if filepath.ToSlash(filepath.Clean(e.ProjectPath)) != want {
			continue
		}
		data, err := os.ReadFile(e.TokenPath)
		if err != nil {
			continue
		}
		if string(data) == frame.Auth || trimSpace(string(data)) == frame.Auth {
			return true
		}
	}
	return false
}

func trimSpace(s string) string {
	start, end := 0, len(s)
	for start < end && (s[start] == ' ' || s[start] == '\n' || s[start] == '\r' || s[start] == '\t') {
		start++
	}
	for end > start && (s[end-1] == ' ' || s[end-1] == '\n' || s[end-1] == '\r' || s[end-1] == '\t') {
		end--
	}
	return s[start:end]
}

// readLoop pumps frames from one game and dispatches responses to pending
// callers; onDisconnect cleans the registration.
func (g *GameConn) readLoop(onDisconnect func()) {
	defer onDisconnect()
	for {
		var resp bridge.WireResponse
		if err := g.conn.ReadJSON(&resp); err != nil {
			g.failAllPending("game disconnected: " + err.Error())
			return
		}
		var idf float64
		if err := json.Unmarshal(resp.ID, &idf); err != nil {
			continue
		}
		id := int64(idf)
		g.mu.Lock()
		ch, ok := g.pending[id]
		if ok {
			delete(g.pending, id)
		}
		g.mu.Unlock()
		if ok {
			select {
			case ch <- &resp:
			default:
			}
		}
	}
}

func (g *GameConn) failAllPending(msg string) {
	g.mu.Lock()
	defer g.mu.Unlock()
	for id, ch := range g.pending {
		delete(g.pending, id)
		resp := &bridge.WireResponse{
			JSONRPC: "2.0",
			ID:      json.RawMessage(strconv.FormatInt(id, 10)),
			Error:   &bridge.WireError{Code: -32000, Message: msg},
		}
		select {
		case ch <- resp:
		default:
		}
	}
}

// Call sends a JSON-RPC request to the game attached to projectPath and
// waits for the correlated response.
func (h *Hub) Call(ctx context.Context, projectPath, method string, params map[string]any) (map[string]any, error) {
	key := filepath.ToSlash(filepath.Clean(projectPath))
	h.mu.Lock()
	game, ok := h.games[key]
	h.mu.Unlock()
	if !ok {
		return nil, fmt.Errorf("no running game with the runtime agent attached for %s "+
			"(run runtime_install, then start the game)", projectPath)
	}

	game.mu.Lock()
	if game.conn == nil {
		game.mu.Unlock()
		return nil, fmt.Errorf("game connection lost (pid %d)", game.pid)
	}
	game.nextID++
	id := game.nextID
	ch := make(chan *bridge.WireResponse, 1)
	game.pending[id] = ch
	conn := game.conn
	game.mu.Unlock()

	req := struct {
		JSONRPC string         `json:"jsonrpc"`
		ID      int64          `json:"id"`
		Method  string         `json:"method"`
		Params  map[string]any `json:"params,omitempty"`
	}{JSONRPC: "2.0", ID: id, Method: method, Params: params}
	if err := conn.WriteJSON(req); err != nil {
		game.mu.Lock()
		delete(game.pending, id)
		game.mu.Unlock()
		return nil, fmt.Errorf("write to game: %w", err)
	}

	select {
	case resp := <-ch:
		if resp.Error != nil {
			return nil, &bridge.AddonError{Code: resp.Error.Code, Message: resp.Error.Message, Data: resp.Error.Data}
		}
		var result map[string]any
		if len(resp.Result) == 0 {
			return map[string]any{}, nil
		}
		if err := json.Unmarshal(resp.Result, &result); err != nil {
			return nil, fmt.Errorf("decode game result: %w", err)
		}
		return result, nil
	case <-ctx.Done():
		game.mu.Lock()
		delete(game.pending, id)
		game.mu.Unlock()
		return nil, ctx.Err()
	}
}

// Status reports attached games for get_status.
func (h *Hub) Status() map[string]any {
	h.mu.Lock()
	defer h.mu.Unlock()
	games := []map[string]any{}
	for _, g := range h.games {
		games = append(games, map[string]any{
			"project_path":  g.projectPath,
			"pid":           g.pid,
			"godot_version": g.godotVersion,
		})
	}
	return map[string]any{
		"runtime_hub_port": h.port,
		"games":            games,
	}
}
