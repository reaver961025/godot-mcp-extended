package test

// End-to-end test: a fake Godot addon (WebSocket server speaking the same
// protocol) is started; the bridge connects, refreshes the catalog and
// forwards a tool call through the MCP handler. Run: go test ./test/

import (
	"context"
	"encoding/json"
	"fmt"
	"net"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"github.com/gorilla/websocket"
	"github.com/reaver961025/godot-mcp-extended/internal/bridge"
	"github.com/reaver961025/godot-mcp-extended/internal/skills"
	"github.com/reaver961025/godot-mcp-extended/internal/catalog"
	"github.com/reaver961025/godot-mcp-extended/internal/server"
	"github.com/reaver961025/godot-mcp-extended/internal/tools"
)

type fakeAddon struct{ token, gotFoo string }

func (f *fakeAddon) handler(w http.ResponseWriter, r *http.Request) {
	up := websocket.Upgrader{}
	conn, err := up.Upgrade(w, r, nil)
	if err != nil {
		return
	}
	defer conn.Close()
	var hs map[string]any
	if err := conn.ReadJSON(&hs); err != nil || hs["auth"] != f.token {
		return
	}
	_ = conn.WriteJSON(map[string]any{"authed": true, "godot_version": "4.7.2", "version": "1.0.0"})
	for {
		var req map[string]any
		if err := conn.ReadJSON(&req); err != nil {
			return
		}
		method, _ := req["method"].(string)
		var result map[string]any
		switch method {
		case "tools.list":
			result = map[string]any{
				"tools": []map[string]any{{"method": "demo.echo", "description": "Echo demo tool", "group": "demo",
					"schema": map[string]any{"type": "object", "properties": map[string]any{"foo": map[string]any{"type": "string"}}}}},
				"groups": []map[string]any{{"name": "demo", "description": "Demo group", "keywords": []string{"demo"}}},
			}
		case "demo.echo":
			params, _ := req["params"].(map[string]any)
			foo, _ := params["foo"].(string)
			f.gotFoo = foo
			result = map[string]any{"success": true, "echo": foo}
		default:
			result = map[string]any{"success": false, "error": "unknown method"}
		}
		_ = conn.WriteJSON(map[string]any{"jsonrpc": "2.0", "id": req["id"], "result": result})
	}
}

type stubStatus struct{}

func (stubStatus) Status() map[string]any { return map[string]any{"editor_connected": true} }

func TestEndToEndSimulator(t *testing.T) {
	addon := &fakeAddon{token: "testtoken123"}
	wsServer := httptest.NewServer(http.HandlerFunc(addon.handler))
	defer wsServer.Close()

	reg := catalog.New()
	tools.RegisterMetaTools(reg, stubStatus{}, nil)
	handler := server.NewHandler(reg, "test", "0.0.1", "test instructions")

	host, port, _ := net.SplitHostPort(strings.TrimPrefix(wsServer.URL, "http://"))
	tokenPath := filepath.Join(t.TempDir(), "token.txt")
	if err := os.WriteFile(tokenPath, []byte("testtoken123"), 0o644); err != nil {
		t.Fatal(err)
	}
	b := bridge.New(fmt.Sprintf("%s:%s", host, port), tokenPath)
	if err := b.Connect(context.Background()); err != nil {
		t.Fatalf("bridge connect: %v", err)
	}

	hub := bridge.NewHub(reg, "/tmp/project", nil, skills.New("/tmp/project"))
	hub.InjectBridgeForTest(b)
	if err := hub.Refresh(); err != nil {
		t.Fatalf("hub refresh: %v", err)
	}

	// 1. Hidden before activation.
	resp := call(t, handler, `{"jsonrpc":"2.0","id":1,"method":"tools/list"}`)
	if !strings.Contains(resp, "search_tools") || strings.Contains(resp, "demo_echo") {
		t.Errorf("step1 tools/list wrong: %.200s", resp)
	}
	// 2. Activation.
	resp = call(t, handler, `{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"discover_tools","arguments":{"request":["demo"]}}}`)
	if !strings.Contains(resp, "Activated: demo") {
		t.Errorf("step2 discover failed: %.200s", resp)
	}
	// 3. Visible after activation.
	resp = call(t, handler, `{"jsonrpc":"2.0","id":3,"method":"tools/list"}`)
	if !strings.Contains(resp, "demo_echo") {
		t.Errorf("step3 demo_echo missing: %.200s", resp)
	}
	// 4. Search.
	resp = call(t, handler, `{"jsonrpc":"2.0","id":4,"method":"tools/call","params":{"name":"search_tools","arguments":{"query":"echo"}}}`)
	if !strings.Contains(resp, "demo_echo") {
		t.Errorf("step4 search failed: %.200s", resp)
	}
	// 5. Forwarded call.
	resp = call(t, handler, `{"jsonrpc":"2.0","id":5,"method":"tools/call","params":{"name":"demo_echo","arguments":{"foo":"bar"}}}`)
	if !strings.Contains(resp, "bar") || addon.gotFoo != "bar" {
		t.Errorf("step5 forward failed (addon got %q): %.200s", addon.gotFoo, resp)
	}
	// 6. Initialize.
	resp = call(t, handler, `{"jsonrpc":"2.0","id":6,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"t","version":"0"}}}`)
	if !strings.Contains(resp, "serverInfo") {
		t.Errorf("step6 initialize failed: %.200s", resp)
	}
}

func call(t *testing.T, h *server.Handler, line string) string {
	t.Helper()
	resp := h.HandleMessage([]byte(line))
	if resp == nil {
		t.Fatalf("no response for %s", line)
	}
	raw, err := json.Marshal(resp)
	if err != nil {
		t.Fatal(err)
	}
	return string(raw)
}
