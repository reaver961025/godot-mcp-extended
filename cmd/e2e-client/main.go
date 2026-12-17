// e2e_client: client de prueba del puente (WebSocket JSON-RPC) del addon.
// Uso: go run ./scripts/e2e <registry_dir> <project_path> <comando> [json_params]
// Comandos: ping | tools.list | refresh | classinfo:<Class> | call:<method> '[{...}]'
package main

import (
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"time"

	"github.com/gorilla/websocket"
)

type regEntry struct {
	ProjectPath string  `json:"project_path"`
	Port        int     `json:"port"`
	TokenPath   string  `json:"token_path"`
	PID         float64 `json:"pid"`
}

func main() {
	if len(os.Args) < 4 {
		fmt.Fprintln(os.Stderr, "args: <registry_dir> <project_path> <comando>")
		os.Exit(2)
	}
	regDir, projPath, cmd := os.Args[1], os.Args[2], os.Args[3]
	params := map[string]any{}
	if len(os.Args) > 4 {
		if err := json.Unmarshal([]byte(os.Args[4]), &params); err != nil {
			fmt.Fprintln(os.Stderr, "bad params json:", err)
			os.Exit(2)
		}
	}

	// Lee el registro y localiza la instancia del proyecto.
	raw, err := os.ReadFile(filepath.Join(regDir, "projects.json"))
	if err != nil {
		fmt.Fprintln(os.Stderr, "no registry:", err)
		os.Exit(1)
	}
	var entries []regEntry
	if err := json.Unmarshal(raw, &entries); err != nil {
		fmt.Fprintln(os.Stderr, "bad registry:", err)
		os.Exit(1)
	}
	var ent *regEntry
	for i := range entries {
		if strings.TrimSuffix(entries[i].ProjectPath, "/") == strings.TrimSuffix(projPath, "/") {
			ent = &entries[i]
			break
		}
	}
	if ent == nil {
		fmt.Fprintf(os.Stderr, "project %s not in registry (%d entries)\n", projPath, len(entries))
		os.Exit(1)
	}
	token, err := os.ReadFile(ent.TokenPath)
	if err != nil {
		fmt.Fprintln(os.Stderr, "no token file:", err)
		os.Exit(1)
	}

	ws, _, err := websocket.DefaultDialer.Dial(
		fmt.Sprintf("ws://127.0.0.1:%d", ent.Port), nil)
	if err != nil {
		fmt.Fprintln(os.Stderr, "dial:", err)
		os.Exit(1)
	}
	defer ws.Close()
	_ = ws.WriteJSON(map[string]any{"auth": strings.TrimSpace(string(token)), "version": "1.0.0"})

	// Respuesta de auth (o close 1008 si el token es malo).
	ws.SetReadDeadline(time.Now().Add(30 * time.Second))
	var authed map[string]any
	if err := ws.ReadJSON(&authed); err != nil {
		fmt.Fprintln(os.Stderr, "auth read:", err)
		os.Exit(1)
	}
	fmt.Fprintf(os.Stderr, "auth: %v\n", authed)

	// Construye la petición.
	method := cmd
	payload := params
	switch {
	case cmd == "ping":
		payload = nil
	case cmd == "refresh":
		payload = nil
	case cmd == "tools.list":
		payload = map[string]any{"include_schema": true}
	case strings.HasPrefix(cmd, "call:"):
		method = strings.TrimPrefix(cmd, "call:")
	case strings.HasPrefix(cmd, "classinfo:"):
		method = "editor.get_class_info"
		payload = map[string]any{"class_name": strings.TrimPrefix(cmd, "classinfo:")}
	}

	_ = ws.WriteJSON(map[string]any{
		"jsonrpc": "2.0", "id": 1, "method": method, "params": payload,
	})

	for {
		var msg map[string]any
		if err := ws.ReadJSON(&msg); err != nil {
			fmt.Fprintln(os.Stderr, "read:", err)
			os.Exit(1)
		}
		if id, _ := msg["id"].(float64); id == 1.0 {
			out, _ := json.MarshalIndent(msg["result"], "", "  ")
			fmt.Println(string(out))
			return
		}
	}
}
