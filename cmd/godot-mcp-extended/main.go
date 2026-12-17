// Command godot-mcp-extended is the MCP server for Godot 4.7+.
//
// It exposes several layers of tools to MCP clients:
//
//  1. Local file tools (project, scripts, search) that need no editor.
//  2. Meta tools: search_tools, discover_tools, refresh_tools, get_status,
//     plus the interactive ask_user tool (elicitation / editor panel / MRTR).
//  3. Editor tools forwarded over WebSocket to the godot_mcp_extended
//     addon running inside the Godot editor, including extension packs
//     (Better Terrain, Dialogic, Nexus Quest Weaver and any user pack).
//  4. Runtime tools that control the RUNNING game through a WebSocket hub
//     the game's autoload agent dials into.
//
// Protocol: negotiates 2024-11-05 through 2026-07-28 and implements the
// official Tasks and Skills extensions plus elicitation (form mode) with a
// Multi Round-Trip Request fallback for stateless clients.
//
// Transports: stdio (default) and streamable HTTP (--transport http|all).
package main

import (
	"context"
	"encoding/json"
	"flag"
	"fmt"
	"log"
	"net"
	"os"
	"os/signal"
	"path/filepath"
	"syscall"
	"time"

	"github.com/reaver961025/godot-mcp-extended/internal/bridge"
	"github.com/reaver961025/godot-mcp-extended/internal/catalog"
	"github.com/reaver961025/godot-mcp-extended/internal/godotenv"
	"github.com/reaver961025/godot-mcp-extended/internal/jsonrpc"
	"github.com/reaver961025/godot-mcp-extended/internal/mcp"
	"github.com/reaver961025/godot-mcp-extended/internal/runtimehub"
	"github.com/reaver961025/godot-mcp-extended/internal/server"
	"github.com/reaver961025/godot-mcp-extended/internal/skills"
	"github.com/reaver961025/godot-mcp-extended/internal/tasks"
	"github.com/reaver961025/godot-mcp-extended/internal/tools"
	"github.com/reaver961025/godot-mcp-extended/internal/transport"
)

// combinedStatus merges the bridge and runtime hub status into get_status.
type combinedStatus []tools.StatusProvider

func (c combinedStatus) Status() map[string]any {
	out := map[string]any{}
	for _, s := range c {
		for k, v := range s.Status() {
			out[k] = v
		}
	}
	return out
}

var version = "2.1.0"

const instructions = `Godot 4.7+ game development server (MCP 2026-07-28 with Tasks, Skills and elicitation).
- Use search_tools to find tools by keyword; tools are grouped and on-demand groups must be activated with discover_tools before their tools appear.
- File tools (list_project_files, read_file, write_file, search_in_project...) work without the editor.
- Editor tools (scene_*, node_*, script_*, tileset_*, tilemap_*, autotile_*) require the Godot editor running with the godot_mcp_extended addon enabled; call refresh_tools after starting it.
- Tiles: tileset_* edits TileSet resources, tilemap_* draws tiles on TileMapLayer nodes of the open scene, autotile_* paints with Godot terrains.
- Addon extension packs (better_terrain, dialogic, quest_weaver) come from the godot-mcp-extensions repository; detect_addons reports which are installed.
- ask_user puts a question to the human (MCP elicitation when the client supports it, otherwise the Godot editor panel, otherwise an InputRequiredResult you answer by retrying with requestState).
- Skills: skills/list + resources/read give reusable Godot workflows (scene building, tiles, runtime testing...).
- Long-running editor/runtime tools may run as MCP Tasks (poll tasks/get) when your client opted in.
- Runtime tools (runtime_*) control the running game: runtime_install once, then start the game and activate the "runtime" group with discover_tools.
- mcp_undo / mcp_redo / mcp_history roll back agent edits (file journal), and the Godot editor panel shows the live agent feed, extension manager and docs.`

func main() {
	var (
		projectPath = flag.String("project", "", "Godot project path (default: nearest project.godot upward from cwd)")
		transport_  = flag.String("transport", "stdio", "transport: stdio | http | all")
		httpAddr    = flag.String("http-addr", "127.0.0.1:8642", "HTTP listen address when transport includes http")
		httpToken   = flag.String("token", "", "HTTP bearer token (required for non-loopback bind)")
		readOnly    = flag.Bool("read-only", false, "disable all mutating tools")
		showVersion = flag.Bool("version", false, "print version and exit")
	)
	flag.Parse()

	if *showVersion {
		fmt.Println("godot-mcp-extended", version)
		return
	}

	log.SetFlags(0)
	log.SetPrefix("[godot-mcp] ")
	log.SetOutput(os.Stderr)

	// Resolve project root.
	root := *projectPath
	if root == "" {
		root = os.Getenv("GODOT_MCP_PROJECT")
	}
	if root == "" {
		if found, err := godotenv.FindProjectRoot(""); err == nil {
			root = found
		} else {
			root, _ = os.Getwd()
		}
	}
	rootAbs, err := filepath.Abs(root)
	if err != nil {
		log.Fatalf("resolve project path: %v", err)
	}

	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()

	reg := catalog.New()

	// Skills (official MCP Skills extension): builtin + project skills.
	sk := skills.New(rootAbs)
	sk.Rescan()

	// Tasks (official MCP Tasks extension).
	taskMgr := tasks.NewManager()

	// Local + meta tools.
	localCtx := &tools.LocalToolsCtx{ProjectRoot: rootAbs, ReadOnly: *readOnly}
	tools.RegisterLocalTools(reg, localCtx)
	handler := server.NewHandler(reg, "godot-mcp-extended", version, instructions)
	handler.Tasks = taskMgr
	handler.Skills = sk

	// Runtime hub: running games dial in through the autoload agent.
	rh := runtimehub.New()
	rh.Start()

	// Bridge hub: editor tools. The list-changed callback starts as a
	// no-op: EnsureCatalog runs before any transport binds the real one,
	// and a nil callback would panic inside Refresh.
	var onListChanged func() = func() {}
	hub := bridge.NewHub(reg, rootAbs, func() { onListChanged() }, sk)
	// get_godot_version falls back to the connected editor's engine version.
	localCtx.EditorVersion = hub.GodotVersion
	tools.SetRefreshHook(hub.Refresh)

	// Interactive hooks for ask_user: elicitation goes through the client
	// session (wired by transports); the editor fallback goes through the
	// bridge panel.
	handler.EditorAsker = func(c context.Context, params map[string]any) (map[string]any, error) {
		return hub.ElicitPanel(c, params)
	}
	handler.OnServerEvent = func(kind string, payload map[string]any) {
		// Relay server events (activity, groups, elicitations) to the
		// editor panel feed.
		payload["event"] = kind
		payload["ts"] = time.Now().UnixMilli()
		hub.NotifyPanel("mcp.panel_event", payload)
	}
	// Task transitions are mirrored as notifications/tasks toward MCP
	// clients through both transports.
	taskMgr.SetNotify(func(_ mcp.TaskSnapshot) { notifyTasks(taskMgr) })

	tools.RegisterMetaTools(reg, combinedStatus{hub, rh}, func() { onListChanged() })
	tools.RegisterInteractiveTools(reg, &tools.InteractiveHooks{
		ElicitToClient:     handler.ElicitationToClient,
		AskEditor:          handler.AskEditor,
		CreateContinuation: func(inputRequests map[string]any) string { return handler.CreateContinuationToken(inputRequests) },
		EditorConnected: func() bool {
			st := hub.Status()
			conn, _ := st["editor_connected"].(bool)
			return conn
		},
	})
	tools.RegisterRuntimeTools(reg, rh, rootAbs, hub)

	// get_status enrichment: interactive capabilities of this build.
	tools.SetInteractiveStatus(func() map[string]any {
		st := hub.Status()
		connected, _ := st["editor_connected"].(bool)
		skillCount := 0
		for range sk.List() {
			skillCount++
		}
		return map[string]any{
			"ask_user_targets": []string{"client", "editor"},
			"editor_panel":     connected,
			"skills":           skillCount,
		}
	})

	// Runtime status changes flow to the editor panel live.
	rh.SetStatusNotify(func(status map[string]any) { hub.PushRuntimeStatus(status) })

	// Best-effort initial catalog load (editor may not be running yet).
	hub.EnsureCatalog()
	hub.AttachPanelEvents()

	switch *transport_ {
	case "stdio":
		log.Printf("stdio transport ready (project %s)", rootAbs)
		if err := transport.RunStdio(ctx, handler); err != nil {
			log.Fatalf("stdio transport: %v", err)
		}
	case "http":
		startHTTP(ctx, handler, *httpAddr, *httpToken, true)
	case "all":
		startHTTP(ctx, handler, *httpAddr, *httpToken, false)
		log.Printf("http transport ready on %s (project %s)", *httpAddr, rootAbs)
		if err := transport.RunStdio(ctx, handler); err != nil {
			log.Fatalf("stdio transport: %v", err)
		}
	default:
		log.Fatalf("unknown transport %q (want stdio|http|all)", *transport_)
	}
}

// notifyTasks broadcasts notifications/tasks to MCP clients through both
// transports (a task may be polled from any connection).
func notifyTasks(mgr *tasks.Manager) {
	for _, snap := range mgr.List() {
		raw, err := json.Marshal(jsonrpc.Notification{
			JSONRPC: "2.0",
			Method:  "notifications/tasks",
			Params:  mustRaw(snap),
		})
		if err != nil {
			continue
		}
		transport.BroadcastStdioRaw(raw)
		if httpNotify != nil {
			httpNotify(raw)
		}
	}
}

// httpNotify is bound when the HTTP transport starts.
var httpNotify func(raw []byte)

// startHTTP validates the bind address/token combination and starts the
// HTTP server. When block is true it waits for the context to end.
func startHTTP(ctx context.Context, handler *server.Handler, addr, token string, block bool) {
	if token == "" && !isLoopback(addr) {
		log.Fatalf("refusing to bind HTTP on non-loopback %s without --token", addr)
	}
	httpServer := transport.NewHTTPServer(handler, addr, token)
	httpNotify = httpServer.NotifyAllRaw
	handler.OnToolsListChanged = httpServer.NotifyToolsListChanged
	go func() {
		if err := httpServer.Start(); err != nil {
			log.Fatalf("http transport: %v", err)
		}
	}()
	log.Printf("http transport listening on http://%s/mcp", addr)
	if block {
		<-ctx.Done()
		_ = httpServer.Shutdown(context.Background())
	}
}

func mustRaw(v any) json.RawMessage {
	raw, _ := json.Marshal(v)
	return raw
}

func isLoopback(addr string) bool {
	host, _, err := net.SplitHostPort(addr)
	if err != nil {
		return false
	}
	ip := net.ParseIP(host)
	return ip != nil && ip.IsLoopback()
}
