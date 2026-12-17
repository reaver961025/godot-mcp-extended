package tools

import (
	"encoding/json"
	"fmt"

	"github.com/reaver961025/godot-mcp-extended/internal/catalog"
	"github.com/reaver961025/godot-mcp-extended/internal/clientio"
	"github.com/reaver961025/godot-mcp-extended/internal/mcp"
)

// InteractiveHooks carries the collaborators ask_user needs. The handler
// owns the continuation store (MRTR) and the editor panel router.
type InteractiveHooks struct {
	// ElicitToClient sends elicitation/create to the MCP client.
	ElicitToClient func(sess *clientio.Session, params mcp.ElicitRequest) (map[string]any, error)
	// AskEditor routes the question to the Godot editor panel.
	AskEditor func(params map[string]any) (map[string]any, error)
	// CreateContinuation stores an input-required state and returns the
	// opaque requestState token for the MRTR retry.
	CreateContinuation func(inputRequests map[string]any) string
	// EditorConnected reports whether the editor panel can answer.
	EditorConnected func() bool
}

// RegisterInteractiveTools registers ask_user: the tool agents use to put a
// question to the human. Delivery order (target=auto):
//
//  1. elicitation/create to the MCP client when it declared the capability.
//  2. the Godot editor panel (panel.elicit) when the editor is connected.
//  3. Multi Round-Trip Requests: an InputRequiredResult the client answers
//     by retrying with requestState + inputResponses (MCP 2026-07-28).
//  4. a clean error explaining that no interactive surface exists.
func RegisterInteractiveTools(reg *catalog.Registry, hooks *InteractiveHooks) {
	schema := map[string]any{
		"type": "object",
		"properties": map[string]any{
			"message": map[string]any{
				"type":        "string",
				"description": "The question shown to the human. Be specific and self-contained.",
			},
			"kind": map[string]any{
				"type":        "string",
				"enum":        []any{"confirm", "text", "choice"},
				"description": "confirm = yes/no, text = free-form answer, choice = pick from choices.",
				"default":     "confirm",
			},
			"choices": map[string]any{
				"type":        "array",
				"items":       map[string]any{"type": "string"},
				"description": "Options for kind=choice (e.g. [\"scene\", \"tileset\", \"cancel\"]).",
			},
			"default": map[string]any{
				"description": "Pre-filled/default answer presented to the user.",
			},
			"title": map[string]any{
				"type":        "string",
				"description": "Short dialog title (optional).",
			},
			"target": map[string]any{
				"type":        "string",
				"enum":        []any{"auto", "client", "editor"},
				"description": "Where to ask: the MCP client (elicitation), the Godot editor panel, or auto.",
				"default":     "auto",
			},
			"description": map[string]any{
				"type":        "string",
				"description": "Extra context shown under the question.",
			},
		},
		"required": []any{"message"},
	}

	reg.MustRegister(&catalog.ToolEntry{
		Name:  "ask_user",
		Title: "Ask the user",
		Description: "Put a question to the human via MCP elicitation (form mode) or the Godot MCP editor " +
			"panel. Use before destructive actions, to disambiguate a request, or to collect a missing " +
			"decision. Answers come back as {action, answer}.",
		Schema:      schema,
		Annotations: &mcp.ToolAnnotations{Title: "Ask the user", IdempotentHint: mcp.BoolPtr(true)},
		TaskSupport: mcp.TaskSupportForbidden,
		Interactive: func(sess *clientio.Session, _fullParams, rawArgs json.RawMessage) *mcp.CallToolResult {
			return handleAskUser(sess, rawArgs, hooks)
		},
	})
}

func handleAskUser(sess *clientio.Session, rawArgs json.RawMessage, hooks *InteractiveHooks) *mcp.CallToolResult {
	var p AskUserParams
	if err := json.Unmarshal(rawArgs, &p); err != nil {
		return mcp.ErrorResult("invalid params: " + err.Error())
	}
	if p.Message == "" {
		return mcp.ErrorResult("message is required")
	}
	kind := p.Kind
	if kind == "" {
		kind = "confirm"
	}
	target := p.Target
	if target == "" {
		target = "auto"
	}

	schema := elicitSchema(kind, p)
	payload := map[string]any{
		"message": p.Message,
		"kind":    kind,
	}
	if p.Title != "" {
		payload["title"] = p.Title
	}
	if p.Description != "" {
		payload["description"] = p.Description
	}

	ask := func(where string) (map[string]any, error) {
		switch where {
		case "client":
			return hooks.ElicitToClient(sess, mcp.ElicitRequest{
				Mode:            "form",
				Message:         p.Message,
				RequestedSchema: schema,
			})
		case "editor":
			return hooks.AskEditor(payload)
		}
		return nil, fmt.Errorf("unknown target %s", where)
	}

	order := []string{}
	switch target {
	case "client":
		order = []string{"client"}
	case "editor":
		order = []string{"editor"}
	default: // auto
		if len(sess.Caps().Elicitation) > 0 {
			order = []string{"client", "editor"}
		} else {
			order = []string{"editor", "client"}
		}
	}

	var lastErr error
	for _, where := range order {
		if where == "client" && (hooks.ElicitToClient == nil || sess.ElicitWriter() == nil || len(sess.Caps().Elicitation) == 0) {
			lastErr = fmt.Errorf("client does not support elicitation")
			continue
		}
		if where == "editor" && (hooks.AskEditor == nil || (hooks.EditorConnected != nil && !hooks.EditorConnected())) {
			lastErr = fmt.Errorf("editor panel not connected")
			continue
		}
		res, err := ask(where)
		if err != nil {
			lastErr = err
			continue
		}
		return askUserEnvelope(p, where, res)
	}

	// No interactive surface accepted the question. Under the 2026-07-28
	// stateless core the correct answer is an InputRequiredResult so the
	// client can retry with answers; otherwise explain the situation.
	inputRequests := map[string]any{
		"answer": map[string]any{
			"method": "elicitation/create",
			"params": map[string]any{
				"mode":            "form",
				"message":         p.Message,
				"requestedSchema": schema,
			},
		},
	}
	if hooks.CreateContinuation != nil {
		token := hooks.CreateContinuation(inputRequests)
		raw, _ := json.Marshal(mcp.InputRequiredResult{
			ResultType:    "input_required",
			InputRequests: inputRequests,
			RequestState:  token,
		})
		// InputRequiredResult rides as structured content of a successful
		// tool result so every client can render it; 2026-aware clients
		// recognize resultType and run the MRTR flow.
		return &mcp.CallToolResult{
			Content:           []any{mcp.TextContent{Type: "text", Text: string(raw)}},
			StructuredContent: map[string]any{"resultType": "input_required", "inputRequests": inputRequests, "requestState": token},
		}
	}
	return mcp.ErrorResult(fmt.Sprintf(
		"no interactive surface available to ask the user (%v) — re-phrase and decide autonomously instead", lastErr))
}

// askUserEnvelope normalizes the elicitation answer into the tool result.
func askUserEnvelope(p AskUserParams, where string, res map[string]any) *mcp.CallToolResult {
	action, _ := res["action"].(string)
	answer := res["content"]
	if answer == nil {
		answer = res["answer"]
	}
	if action == "" && answer != nil {
		action = "accept"
	}
	env := map[string]any{
		"success":  true,
		"action":   action,
		"via":      where,
		"question": p.Message,
	}
	if answer != nil {
		env["answer"] = answer
	}
	raw, _ := json.MarshalIndent(env, "", "  ")
	return mcp.TextResult(string(raw))
}

// elicitSchema builds the flat requestedSchema for form-mode elicitation.
func elicitSchema(kind string, p AskUserParams) map[string]any {
	prop := map[string]any{}
	switch kind {
	case "choice":
		enum := p.Choices
		if len(enum) == 0 {
			enum = []string{"yes", "no"}
		}
		prop["answer"] = map[string]any{
			"type":        "string",
			"title":       orDefaultStr(p.Title, "Choice"),
			"description": p.Description,
			"enum":        enum,
		}
		if p.Default != nil {
			prop["answer"].(map[string]any)["default"] = p.Default
		}
	case "text":
		prop["answer"] = map[string]any{
			"type":        "string",
			"title":       orDefaultStr(p.Title, "Answer"),
			"description": p.Description,
		}
		if p.Default != nil {
			prop["answer"].(map[string]any)["default"] = p.Default
		}
	default: // confirm
		def := false
		if b, ok := p.Default.(bool); ok {
			def = b
		}
		prop["answer"] = map[string]any{
			"type":        "boolean",
			"title":       orDefaultStr(p.Title, "Confirm"),
			"description": p.Description,
			"default":     def,
		}
	}
	return map[string]any{
		"type":       "object",
		"properties": prop,
		"required":   []any{"answer"},
	}
}

func orDefaultStr(v, def string) string {
	if v == "" {
		return def
	}
	return v
}

// AskUserParams mirrors the tool arguments.
type AskUserParams = askUserParams

type askUserParams struct {
	Message     string   `json:"message"`
	Kind        string   `json:"kind"`
	Choices     []string `json:"choices"`
	Default     any      `json:"default"`
	Title       string   `json:"title"`
	Target      string   `json:"target"`
	Description string   `json:"description"`
}
