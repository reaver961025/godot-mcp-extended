package server

import (
	"encoding/json"
	"os"
	"strings"
	"testing"
	"time"

	"github.com/reaver961025/godot-mcp-extended/internal/catalog"
	"github.com/reaver961025/godot-mcp-extended/internal/clientio"
	"github.com/reaver961025/godot-mcp-extended/internal/mcp"
	"github.com/reaver961025/godot-mcp-extended/internal/skills"
	"github.com/reaver961025/godot-mcp-extended/internal/tasks"
	"github.com/reaver961025/godot-mcp-extended/internal/tools"
)

func newTestHandler(t *testing.T, projectRoot string) (*Handler, *clientio.Session) {
	t.Helper()
	reg := catalog.New()
	tools.RegisterMetaTools(reg, &fakeStatus{}, func() {})
	h := NewHandler(reg, "test", "0.0.0", "instructions")
	tools.RegisterInteractiveTools(reg, &tools.InteractiveHooks{
		ElicitToClient:     h.ElicitationToClient,
		AskEditor:          nil,
		CreateContinuation: h.CreateContinuationToken,
		EditorConnected:    func() bool { return false },
	})
	sk := skills.New(projectRoot)
	sk.Rescan()
	h.Skills = sk
	h.Tasks = tasks.NewManager()
	sess := clientio.NewSession()
	h.SetDefaultSession(sess)
	return h, sess
}

type fakeStatus struct{}

func (f *fakeStatus) Status() map[string]any { return map[string]any{"editor_connected": false} }

func call(t *testing.T, h *Handler, sess *clientio.Session, id int, method string, params map[string]any) map[string]any {
	t.Helper()
	raw, _ := json.Marshal(map[string]any{"jsonrpc": "2.0", "id": id, "method": method, "params": params})
	resp := h.HandleMessageFor(sess, raw)
	if resp == nil {
		t.Fatalf("%s returned nil response", method)
	}
	if resp.Error != nil {
		t.Fatalf("%s failed: code=%d msg=%s data=%s", method, resp.Error.Code, resp.Error.Message, string(resp.Error.Data))
	}
	var out map[string]any
	if err := json.Unmarshal(resp.Result, &out); err != nil {
		t.Fatalf("decode result: %v", err)
	}
	return out
}

func TestInitializeNegotiatesOldRevisions(t *testing.T) {
	h, sess := newTestHandler(t, "")
	for _, tc := range []struct{ req, want string }{
		{"2025-06-18", "2025-06-18"},
		{"2025-11-25", "2025-11-25"},
		{"2026-07-28", "2026-07-28"},
		{"2999-01-01", mcp.LATEST_PROTOCOL_VERSION},
	} {
		out := call(t, h, sess, 1, "initialize", map[string]any{
			"protocolVersion": tc.req,
			"capabilities":    map[string]any{},
			"clientInfo":      map[string]any{"name": "t", "version": "1"},
		})
		if out["protocolVersion"] != tc.want {
			t.Fatalf("requested %s got %s want %s", tc.req, out["protocolVersion"], tc.want)
		}
	}
}

func TestInitializeDeclaresTasksAndSkills(t *testing.T) {
	h, sess := newTestHandler(t, "")
	out := call(t, h, sess, 1, "initialize", map[string]any{
		"protocolVersion": "2026-07-28",
		"capabilities":    map[string]any{},
		"clientInfo":      map[string]any{"name": "t", "version": "1"},
	})
	caps, _ := out["capabilities"].(map[string]any)
	if caps["extensions"] == nil {
		t.Fatalf("2026 client should see extensions: %v", caps)
	}
	ext := caps["extensions"].(map[string]any)
	if _, ok := ext[mcp.ExtTasks]; !ok {
		t.Fatalf("tasks extension missing: %v", ext)
	}
	if _, ok := ext[mcp.ExtSkills]; !ok {
		t.Fatalf("skills extension missing: %v", ext)
	}

	out = call(t, h, sess, 2, "initialize", map[string]any{
		"protocolVersion": "2025-06-18",
		"capabilities":    map[string]any{},
		"clientInfo":      map[string]any{"name": "t", "version": "1"},
	})
	caps = out["capabilities"].(map[string]any)
	if caps["extensions"] != nil {
		t.Fatalf("old client should not see extensions: %v", caps)
	}
	if caps["tasks"] != nil {
		t.Fatalf("2025-06 client should not see tasks caps: %v", caps)
	}
}

func TestServerDiscover(t *testing.T) {
	h, _ := newTestHandler(t, "")
	out := call(t, h, clientio.NewSession(), 7, "server/discover", map[string]any{})
	if out["protocolVersion"] != mcp.LATEST_PROTOCOL_VERSION {
		t.Fatalf("discover version: %v", out["protocolVersion"])
	}
}

func TestBuiltinSkillsListedAndReadable(t *testing.T) {
	h, _ := newTestHandler(t, "")
	out := call(t, h, clientio.NewSession(), 1, "skills/list", map[string]any{})
	list, _ := out["skills"].([]any)
	if len(list) < 4 {
		t.Fatalf("expected builtin skills, got %d", len(list))
	}
	first := list[0].(map[string]any)
	uri, _ := first["uri"].(string)
	if !strings.HasPrefix(uri, "skill://") || !strings.HasSuffix(uri, "/SKILL.md") {
		t.Fatalf("bad skill uri: %s", uri)
	}
	out = call(t, h, clientio.NewSession(), 2, "resources/read", map[string]any{"uri": uri})
	contents, _ := out["contents"].([]any)
	if len(contents) == 0 {
		t.Fatalf("resources/read returned no contents")
	}
	body := contents[0].(map[string]any)
	text, _ := body["text"].(string)
	if !strings.Contains(text, "name:") {
		t.Fatalf("SKILL.md content lacks frontmatter: %.80s", text)
	}
}

func TestProjectSkillPickedUp(t *testing.T) {
	dir := t.TempDir()
	name := "my-proj-skill"
	sdir := dir + "/skills/" + name
	if err := mkDirAll(sdir); err != nil {
		t.Fatal(err)
	}
	if err := writeSkill(sdir+"/SKILL.md", name, "Does something project specific."); err != nil {
		t.Fatal(err)
	}
	h, _ := newTestHandler(t, dir)
	out := call(t, h, clientio.NewSession(), 1, "skills/get", map[string]any{
		"uri": "skill://" + name + "/SKILL.md",
	})
	skillsOut := out["skills"].([]any)
	if len(skillsOut) != 1 {
		t.Fatalf("skills/get should return one entry, got %d", len(skillsOut))
	}
	entry := skillsOut[0].(map[string]any)
	fm := entry["frontmatter"].(map[string]any)
	if fm["name"] != name {
		t.Fatalf("frontmatter name: %v", fm["name"])
	}
}

// ---- tasks -----------------------------------------------------------------

func TestTaskAugmentedToolCall(t *testing.T) {
	h, sess := newTestHandler(t, "")
	// A tool that is slow and completes async.
	h.Reg.MustRegister(&catalog.ToolEntry{
		Name:        "slow_tool",
		Description: "slow",
		Schema:      map[string]any{"type": "object"},
		TaskSupport: mcp.TaskSupportOptional,
		Handler: func(raw json.RawMessage) (*mcp.CallToolResult, error) {
			return mcp.TextResult("done"), nil
		},
	})
	out := call(t, h, sess, 1, "tools/call", map[string]any{
		"name": "slow_tool",
		"arguments": map[string]any{},
		"task": map[string]any{},
	})
	if out["resultType"] != "task" {
		t.Fatalf("expected CreateTaskResult, got %v", out)
	}
	taskID, _ := out["taskId"].(string)
	if taskID == "" {
		t.Fatal("missing taskId")
	}
	// Poll until completed.
	for i := 0; i < 200; i++ {
		time.Sleep(10 * time.Millisecond)
		snap := call(t, h, sess, 2, "tasks/get", map[string]any{"taskId": taskID})
		if snap["status"] == mcp.TaskCompleted {
			res, ok := snap["result"].(map[string]any)
			if !ok {
				t.Fatalf("completed task without result: %v", snap)
			}
			content := res["content"].([]any)[0].(map[string]any)
			if content["text"] != "done" {
				t.Fatalf("task result text: %v", content["text"])
			}
			return
		}
	}
	t.Fatalf("task never completed")
}

func TestTaskCancel(t *testing.T) {
	h, sess := newTestHandler(t, "")
	h.Reg.MustRegister(&catalog.ToolEntry{
		Name:        "cancellable",
		Description: "c",
		Schema:      map[string]any{"type": "object"},
		TaskSupport: mcp.TaskSupportOptional,
		Handler: func(raw json.RawMessage) (*mcp.CallToolResult, error) {
			return mcp.TextResult("never"), nil
		},
	})
	out := call(t, h, sess, 1, "tools/call", map[string]any{
		"name": "cancellable", "arguments": map[string]any{}, "task": map[string]any{},
	})
	taskID := out["taskId"].(string)
	call(t, h, sess, 2, "tasks/cancel", map[string]any{"taskId": taskID})
	snap := call(t, h, sess, 3, "tasks/get", map[string]any{"taskId": taskID})
	if snap["status"] != mcp.TaskCancelled {
		t.Fatalf("expected cancelled, got %v", snap["status"])
	}
}

// ---- ask_user: MRTR fallback ----------------------------------------------

func TestAskUserMRTRFallbackAndRetry(t *testing.T) {
	h, sess := newTestHandler(t, "")
	out := call(t, h, sess, 1, "tools/call", map[string]any{
		"name": "ask_user",
		"arguments": map[string]any{
			"message": "Delete the level?",
			"kind":    "confirm",
		},
	})
	sc, _ := out["structuredContent"].(map[string]any)
	if sc == nil || sc["resultType"] != "input_required" {
		t.Fatalf("expected InputRequiredResult, got %v", out)
	}
	token := sc["requestState"].(string)
	reqs := sc["inputRequests"].(map[string]any)
	if _, ok := reqs["answer"]; !ok {
		t.Fatalf("inputRequests must contain 'answer': %v", reqs)
	}

	// Retry with requestState + inputResponses (echoing the opaque token).
	out = call(t, h, sess, 2, "tools/call", map[string]any{
		"name":        "ask_user",
		"arguments":   map[string]any{"message": "Delete the level?", "kind": "confirm"},
		"inputResponses": map[string]any{
			"answer": map[string]any{"action": "accept", "content": map[string]any{"answer": true}},
		},
		"_meta": map[string]any{"io.modelcontextprotocol/requestState": token},
	})
	text := out["content"].([]any)[0].(map[string]any)["text"].(string)
	if !strings.Contains(text, `"action":"accept"`) {
		t.Fatalf("retry should carry the accepted answer: %s", text)
	}
}

// ---- ask_user with a client that supports elicitation ----------------------

// autoAnswerWriter answers elicitation/create synchronously, as a compliant
// MCP client would, resolving the pending request on the session.
type autoAnswerWriter struct {
	sess *clientio.Session
}

func (w *autoAnswerWriter) WriteRequest(id int64, method string, params map[string]any) error {
	if method == "elicitation/create" {
		w.sess.Resolve(id, map[string]any{
			"action": "accept", "content": map[string]any{"answer": true},
		})
	}
	return nil
}

func TestAskUserClientElicitation(t *testing.T) {
	h, sess := newTestHandler(t, "")
	w := &autoAnswerWriter{sess: sess}
	sess.SetWriter(w)
	sess.SetCaps(clientio.ClientCaps{Elicitation: map[string]bool{"form": true}})
	out := call(t, h, sess, 1, "tools/call", map[string]any{
		"name": "ask_user",
		"arguments": map[string]any{
			"message": "Proceed?",
			"kind":    "confirm",
		},
	})
	text := out["content"].([]any)[0].(map[string]any)["text"].(string)
	if !strings.Contains(text, `"via": "client"`) {
		t.Fatalf("elicitation should resolve via client: %s", text)
	}
}

func mkDirAll(path string) error { return os.MkdirAll(path, 0o755) }

func writeSkill(path, name, desc string) error {
	return os.WriteFile(path, []byte("---\nname: "+name+"\ndescription: "+desc+"\n---\n\n# "+name+"\n\nBody.\n"), 0o644)
}
