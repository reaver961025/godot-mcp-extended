// Package bridge implements the client side of the godot-mcp-extended
// protocol: a JSON-RPC 2.0 channel over WebSocket to the Godot editor
// addon, plus discovery of running editor instances via a project registry
// file on disk.
//
// Wire format (one JSON object per WebSocket text frame):
//
//	Request:  {"jsonrpc":"2.0","id":1,"method":"scene.get_tree","params":{...}}
//	Response: {"jsonrpc":"2.0","id":1,"result":{"success":true,...}}
//	Error:    {"jsonrpc":"2.0","id":1,"error":{"code":-32601,...}}
//
// The first frame the client sends is the auth handshake carrying the
// per-instance token published in the registry.
package bridge

import (
	"context"
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"sync"
	"time"

	"github.com/gorilla/websocket"
)

// AuthTimeout is how long the server waits for the editor to accept the
// auth handshake before giving up.
const AuthTimeout = 10 * time.Second

// Handshake is the first frame sent after connecting.
type Handshake struct {
	Auth    string `json:"auth"`
	Version string `json:"version"`
}

// HandshakeAck is the editor's reply to the handshake.
type HandshakeAck struct {
	Authed       bool   `json:"authed"`
	GodotVersion string `json:"godot_version"`
	Version      string `json:"version"`
	ProjectPath  string `json:"project_path,omitempty"`
}

// Bridge maintains a single WebSocket connection to a Godot editor addon
// instance and correlates requests to responses by id.
type Bridge struct {
	mu sync.Mutex
	// conn is the live WebSocket connection; nil when disconnected.
	conn *websocket.Conn
	// token is the per-instance auth token (re-read from disk on every
	// reconnect, mirroring the reference design).
	token string
	// tokenPath is the file the addon publishes its token to.
	tokenPath string
	// addr is "127.0.0.1:port".
	addr string
	// godotVersion is the engine version reported in the handshake ack.
	godotVersion string

	// pending maps request id -> waiting caller.
	pending map[int64]chan *WireResponse
	nextID  int64

	// onNotification receives server→editor notification frames (no id):
	// panel events (activity, skills, groups, runtime status) pushed by the
	// Go server. May be nil.
	onNotification func(method string, params map[string]any)

	// readerDone is closed when the read loop exits.
	readerDone chan struct{}
	closed     bool
}

// wireResponse is the raw JSON-RPC response frame from the addon.
// Notifications (server→editor pushes) reuse this struct with an empty id
// and a Method instead.
type WireResponse struct {
	JSONRPC string          `json:"jsonrpc"`
	ID      json.RawMessage `json:"id"`
	Method  string          `json:"method,omitempty"`
	Result  json.RawMessage `json:"result"`
	Params  json.RawMessage `json:"params,omitempty"`
	Error   *WireError      `json:"error,omitempty"`
}

// wireError is a JSON-RPC error object from the addon.
type WireError struct {
	Code    int             `json:"code"`
	Message string          `json:"message"`
	Data    json.RawMessage `json:"data,omitempty"`
}

// ErrDisconnected is returned when the editor addon is not connected.
var ErrDisconnected = fmt.Errorf("godot editor addon not connected")

// New creates a bridge for the given address and token file path. It does
// not connect yet.
func New(addr string, tokenPath string) *Bridge {
	return &Bridge{
		addr:      addr,
		tokenPath: tokenPath,
		pending:   map[int64]chan *WireResponse{},
	}
}

// readToken loads the auth token from disk, trimming whitespace.
func (b *Bridge) readToken() (string, error) {
	data, err := os.ReadFile(b.tokenPath)
	if err != nil {
		return "", fmt.Errorf("read token file: %w", err)
	}
	return string(trimWhitespace(data)), nil
}

func trimWhitespace(b []byte) []byte {
	start, end := 0, len(b)
	for start < end && (b[start] == ' ' || b[start] == '\n' || b[start] == '\r' || b[start] == '\t') {
		start++
	}
	for end > start && (b[end-1] == ' ' || b[end-1] == '\n' || b[end-1] == '\r' || b[end-1] == '\t') {
		end--
	}
	return b[start:end]
}

// Connect dials the addon, performs the auth handshake and starts the read
// loop.
func (b *Bridge) Connect(ctx context.Context) error {
	token, err := b.readToken()
	if err != nil {
		return err
	}
	dialer := websocket.Dialer{HandshakeTimeout: 10 * time.Second}
	conn, _, err := dialer.DialContext(ctx, "ws://"+b.addr, nil)
	if err != nil {
		return fmt.Errorf("dial %s: %w", b.addr, err)
	}

	// Auth handshake: first frame must carry the token.
	hs := Handshake{Auth: token, Version: "1.0.0"}
	if err := conn.WriteJSON(hs); err != nil {
		conn.Close()
		return fmt.Errorf("send handshake: %w", err)
	}
	var ack HandshakeAck
	if err := conn.ReadJSON(&ack); err != nil {
		conn.Close()
		return fmt.Errorf("read handshake ack: %w", err)
	}
	if !ack.Authed {
		conn.Close()
		return fmt.Errorf("auth rejected by editor addon (token stale?)")
	}

	b.mu.Lock()
	if b.conn != nil {
		b.conn.Close() // replace stale connection
	}
	b.conn = conn
	b.token = token
	b.godotVersion = ack.GodotVersion
	b.readerDone = make(chan struct{})
	b.mu.Unlock()

	go b.readLoop(conn)
	return nil
}

// SetNotificationHandler installs the callback for notification frames.
func (b *Bridge) SetNotificationHandler(fn func(method string, params map[string]any)) {
	b.mu.Lock()
	b.onNotification = fn
	b.mu.Unlock()
}

// Notify pushes a notification frame (no id) to the editor addon: panel
// events, catalog snapshots, runtime status. It never blocks the caller on
// a slow editor: the socket write is synchronous but bounded.
func (b *Bridge) Notify(method string, params map[string]any) error {
	b.mu.Lock()
	conn := b.conn
	b.mu.Unlock()
	if conn == nil || b.closed {
		return ErrDisconnected
	}
	frame := map[string]any{"jsonrpc": "2.0", "method": method}
	if params != nil {
		frame["params"] = params
	}
	if err := conn.WriteJSON(frame); err != nil {
		return fmt.Errorf("write notification: %w", err)
	}
	return nil
}

// GodotVersion returns the engine version the editor reported in its
// handshake ack ("" when no editor is connected).
func (b *Bridge) GodotVersion() string {
	b.mu.Lock()
	defer b.mu.Unlock()
	return b.godotVersion
}

// readLoop pumps frames from the addon and dispatches them to pending
// callers.
func (b *Bridge) readLoop(conn *websocket.Conn) {
	defer close(b.readerDone)
	for {
		var resp WireResponse
		err := conn.ReadJSON(&resp)
		if err != nil {
			b.failAllPending(err)
			return
		}
		// Notification frame (method, no id): panel event from the Go side.
		if len(resp.ID) == 0 || string(resp.ID) == "null" {
			if resp.Method != "" && b.onNotification != nil {
				var params map[string]any
				if len(resp.Params) > 0 {
					_ = json.Unmarshal(resp.Params, &params)
				}
				b.onNotification(resp.Method, params)
			}
			continue
		}
		// Godot's JSON encodes every number as a float ("id":1.0), so the
		// correlated request id must be parsed as float64 and narrowed.
		var idf float64
		if err := json.Unmarshal(resp.ID, &idf); err != nil {
			continue // broadcast or malformed; ignore
		}
		id := int64(idf)
		b.mu.Lock()
		ch, ok := b.pending[id]
		if ok {
			delete(b.pending, id)
		}
		b.mu.Unlock()
		if ok {
			ch <- &resp
		}
	}
}

// failAllPending wakes every waiter with ErrDisconnected.
func (b *Bridge) failAllPending(err error) {
	b.mu.Lock()
	defer b.mu.Unlock()
	for id, ch := range b.pending {
		delete(b.pending, id)
		resp := &WireResponse{
			JSONRPC: "2.0",
			ID:      json.RawMessage(fmt.Sprintf("%d", id)),
			Error:   &WireError{Code: -32000, Message: "editor disconnected: " + err.Error()},
		}
		select {
		case ch <- resp:
		default:
		}
	}
}

// Call sends a JSON-RPC request to the addon and waits for the correlated
// response. It returns the addon's result as a generic map.
func (b *Bridge) Call(ctx context.Context, method string, params any) (map[string]any, error) {
	b.mu.Lock()
	conn := b.conn
	if conn == nil || b.closed {
		b.mu.Unlock()
		return nil, ErrDisconnected
	}
	b.nextID++
	id := b.nextID
	ch := make(chan *WireResponse, 1)
	b.pending[id] = ch
	b.mu.Unlock()

	req := struct {
		JSONRPC string `json:"jsonrpc"`
		ID      int64  `json:"id"`
		Method  string `json:"method"`
		Params  any    `json:"params,omitempty"`
	}{JSONRPC: "2.0", ID: id, Method: method, Params: params}
	if err := conn.WriteJSON(req); err != nil {
		b.mu.Lock()
		delete(b.pending, id)
		b.mu.Unlock()
		return nil, fmt.Errorf("write request: %w", err)
	}

	select {
	case resp := <-ch:
		if resp.Error != nil {
			return nil, &AddonError{Code: resp.Error.Code, Message: resp.Error.Message, Data: resp.Error.Data}
		}
		var result map[string]any
		if len(resp.Result) == 0 {
			return map[string]any{}, nil
		}
		if err := json.Unmarshal(resp.Result, &result); err != nil {
			return nil, fmt.Errorf("decode addon result: %w", err)
		}
		return result, nil
	case <-ctx.Done():
		b.mu.Lock()
		delete(b.pending, id)
		b.mu.Unlock()
		return nil, ctx.Err()
	}
}

// AddonError is a JSON-RPC error returned by the Godot addon.
type AddonError struct {
	Code    int
	Message string
	Data    json.RawMessage
}

func (e *AddonError) Error() string {
	if len(e.Data) > 0 {
		return fmt.Sprintf("addon error %d: %s (%s)", e.Code, e.Message, string(e.Data))
	}
	return fmt.Sprintf("addon error %d: %s", e.Code, e.Message)
}

// Close terminates the connection and fails pending calls.
func (b *Bridge) Close() {
	b.mu.Lock()
	defer b.mu.Unlock()
	if b.closed {
		return
	}
	b.closed = true
	if b.conn != nil {
		b.conn.Close()
		b.conn = nil
	}
	b.failAllPendingLocked(ErrDisconnected)
}

// failAllPendingLocked is failAllPending for callers holding the mutex.
func (b *Bridge) failAllPendingLocked(err error) {
	for id, ch := range b.pending {
		delete(b.pending, id)
		resp := &WireResponse{
			JSONRPC: "2.0",
			ID:      json.RawMessage(fmt.Sprintf("%d", id)),
			Error:   &WireError{Code: -32000, Message: err.Error()},
		}
		select {
		case ch <- resp:
		default:
		}
	}
}

// EnsureConnected returns ErrDisconnected when there is no live connection.
func (b *Bridge) EnsureConnected() error {
	b.mu.Lock()
	defer b.mu.Unlock()
	if b.conn == nil || b.closed {
		return ErrDisconnected
	}
	return nil
}

// RegistryEntry is one editor instance published in the registry.
type RegistryEntry struct {
	ProjectPath  string  `json:"project_path"`
	Port         int     `json:"port"`
	TokenPath    string  `json:"token_path"`
	PID          float64 `json:"pid"`
	StartedAt    int64   `json:"started_at"`
	GodotVersion string  `json:"godot_version,omitempty"`
}

// registryDir returns the machine-wide registry directory where editor
// instances publish their connection info.
func registryDir() string {
	if v := os.Getenv("GODOT_MCP_REGISTRY_DIR"); v != "" {
		return v
	}
	if v := os.Getenv("XDG_DATA_HOME"); v != "" {
		return filepath.Join(v, "godot-mcp-extended")
	}
	home, err := os.UserHomeDir()
	if err != nil {
		return filepath.Join(os.TempDir(), "godot-mcp-extended")
	}
	return filepath.Join(home, ".local", "share", "godot-mcp-extended")
}

// ReadRegistry loads all published editor instances.
func ReadRegistry() ([]RegistryEntry, error) {
	dir := registryDir()
	data, err := os.ReadFile(filepath.Join(dir, "projects.json"))
	if err != nil {
		if os.IsNotExist(err) {
			return nil, nil
		}
		return nil, err
	}
	var entries []RegistryEntry
	if err := json.Unmarshal(data, &entries); err != nil {
		return nil, fmt.Errorf("parse registry: %w", err)
	}
	return entries, nil
}

// FindEntryForProject returns the registry entry matching a project path
// (case-insensitive path comparison on canonical separators).
func FindEntryForProject(entries []RegistryEntry, projectPath string) *RegistryEntry {
	want := filepath.ToSlash(filepath.Clean(projectPath))
	for i := range entries {
		if filepath.ToSlash(filepath.Clean(entries[i].ProjectPath)) == want {
			return &entries[i]
		}
	}
	return nil
}

// ConnectToProject finds a running editor instance for the project and
// returns a connected bridge.
func ConnectToProject(ctx context.Context, projectPath string) (*Bridge, error) {
	entries, err := ReadRegistry()
	if err != nil {
		return nil, fmt.Errorf("read editor registry: %w", err)
	}
	if len(entries) == 0 {
		return nil, fmt.Errorf("no running Godot editor found (start the editor with the godot_mcp_extended addon enabled)")
	}
	entry := FindEntryForProject(entries, projectPath)
	if entry == nil {
		return nil, fmt.Errorf("no running editor for project %s (open the project in Godot with the addon enabled)", projectPath)
	}
	b := New(fmt.Sprintf("127.0.0.1:%d", entry.Port), entry.TokenPath)
	if err := b.Connect(ctx); err != nil {
		return nil, err
	}
	return b, nil
}
