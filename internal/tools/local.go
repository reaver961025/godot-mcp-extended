package tools

import (
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"regexp"
	"sort"
	"strings"

	"github.com/reaver961025/godot-mcp-extended/internal/catalog"
	"github.com/reaver961025/godot-mcp-extended/internal/godotenv"
	"github.com/reaver961025/godot-mcp-extended/internal/mcp"
)

// LocalToolsCtx carries what the local (editor-less) tools need.
type LocalToolsCtx struct {
	// ProjectRoot is the resolved Godot project directory.
	ProjectRoot string
	// ReadOnly disables every mutating local tool.
	ReadOnly bool
	// EditorVersion, when set, reports the engine version of the connected
	// editor ("" when unknown); get_godot_version falls back to it when no
	// Godot binary is configured on the machine.
	EditorVersion func() string
}

// projectPath resolves a res:// or relative path against the project root
// and verifies it stays inside the project.
func (c *LocalToolsCtx) projectPath(p string) (string, error) {
	if p == "" {
		return "", fmt.Errorf("empty path")
	}
	var rel string
	switch {
	case strings.HasPrefix(p, "res://"):
		rel = strings.TrimPrefix(p, "res://")
	case filepath.IsAbs(p):
		abs, err := filepath.Abs(p)
		if err != nil {
			return "", err
		}
		// Absolute paths must still be inside the project.
		root, err := filepath.Abs(c.ProjectRoot)
		if err != nil {
			return "", err
		}
		if abs != root && !strings.HasPrefix(abs, root+string(filepath.Separator)) {
			return "", fmt.Errorf("path %s is outside the project", p)
		}
		return abs, nil
	default:
		rel = p
	}
	abs := filepath.Join(c.ProjectRoot, filepath.FromSlash(rel))
	// Reject traversal attempts.
	cleanRoot, _ := filepath.Abs(c.ProjectRoot)
	if abs != cleanRoot && !strings.HasPrefix(abs, cleanRoot+string(filepath.Separator)) {
		return "", fmt.Errorf("path %s escapes the project root", p)
	}
	return abs, nil
}

// denyReadOnly returns an error result when the server runs in read-only
// mode.
func (c *LocalToolsCtx) denyReadOnly() (*mcp.CallToolResult, bool) {
	if c.ReadOnly {
		return mcp.ErrorResult("server is running in read-only mode"), true
	}
	return nil, false
}

// reservedPath reports whether a path is protected from deletion.
var reservedSegments = []string{".git", ".godot"}

func reservedPath(abs string) bool {
	for _, seg := range strings.Split(filepath.ToSlash(abs), "/") {
		for _, r := range reservedSegments {
			if seg == r {
				return true
			}
		}
	}
	if strings.HasSuffix(abs, "project.godot") {
		return true
	}
	return false
}

// RegisterLocalTools registers the editor-less file tools. Every mutating
// tool carries destructiveHint; all are eager (no group).
func RegisterLocalTools(reg *catalog.Registry, ctx *LocalToolsCtx) {
	listFiles(reg, ctx)
	readFile(reg, ctx)
	writeFile(reg, ctx)
	deleteFile(reg, ctx)
	searchProject(reg, ctx)
	readProjectConfig(reg, ctx)
	detectAddons(reg, ctx)
	godotVersion(reg, ctx)
}

// ---- helpers -----------------------------------------------------------

func mustSchema(props map[string]any, required ...string) map[string]any {
	s := map[string]any{
		"type":       "object",
		"properties": props,
	}
	if len(required) > 0 {
		req := make([]any, len(required))
		for i, r := range required {
			req[i] = r
		}
		s["required"] = req
	}
	return s
}

func strProp(desc string) map[string]any {
	return map[string]any{"type": "string", "description": desc}
}

func intProp(desc string) map[string]any {
	return map[string]any{"type": "integer", "description": desc}
}

func boolProp(desc string) map[string]any {
	return map[string]any{"type": "boolean", "description": desc}
}

func parseArgs(raw json.RawMessage, into any) error {
	if len(raw) == 0 {
		return nil
	}
	return json.Unmarshal(raw, into)
}

func result(data any) *mcp.CallToolResult {
	raw, err := json.MarshalIndent(data, "", "  ")
	if err != nil {
		return mcp.ErrorResult("marshal: " + err.Error())
	}
	return mcp.TextResult(string(raw))
}

func orDefault(v, def string) string {
	if v == "" {
		return def
	}
	return v
}

func relRes(ctx *LocalToolsCtx, abs string) string {
	rel, err := filepath.Rel(ctx.ProjectRoot, abs)
	if err != nil {
		return abs
	}
	return "res://" + filepath.ToSlash(rel)
}

// ---- list_project_files -------------------------------------------------

func listFiles(reg *catalog.Registry, ctx *LocalToolsCtx) {
	reg.MustRegister(&catalog.ToolEntry{
		Name:        "list_project_files",
		Title:       "List project files",
		Description: "List files and directories under a project path (default res://). Optional shell-style glob pattern, e.g. \"*.tscn\".",
		Schema: mustSchema(map[string]any{
			"path":      strProp("Directory to list, res:// or relative (default res://)"),
			"pattern":   strProp("Optional glob filter matched against file names"),
			"recursive": boolProp("Recurse into subdirectories (default false)"),
		}),
		Annotations: &mcp.ToolAnnotations{ReadOnlyHint: mcp.BoolPtr(true)},
		Handler: func(raw json.RawMessage) (*mcp.CallToolResult, error) {
			var p struct {
				Path      string `json:"path"`
				Pattern   string `json:"pattern"`
				Recursive bool   `json:"recursive"`
			}
			if err := parseArgs(raw, &p); err != nil {
				return mcp.ErrorResult("invalid params: " + err.Error()), nil
			}
			base, err := ctx.projectPath(orDefault(p.Path, "res://"))
			if err != nil {
				return mcp.ErrorResult(err.Error()), nil
			}
			entries, err := os.ReadDir(base)
			if err != nil {
				return mcp.ErrorResult("read dir: " + err.Error()), nil
			}
			var files []string
			var dirs []string
			if p.Recursive {
				err := filepath.WalkDir(base, func(path string, d os.DirEntry, err error) error {
					if err != nil {
						return nil // skip unreadable
					}
					if d.IsDir() {
						if d.Name() == ".git" || d.Name() == ".godot" {
							return filepath.SkipDir
						}
						return nil
					}
					files = append(files, relRes(ctx, path))
					return nil
				})
				if err != nil {
					return mcp.ErrorResult("walk: " + err.Error()), nil
				}
			} else {
				for _, e := range entries {
					name := e.Name()
					if e.IsDir() {
						dirs = append(dirs, name+"/")
					} else {
						files = append(files, name)
					}
				}
			}
			if p.Pattern != "" {
				var filtered []string
				for _, f := range files {
					ok, _ := filepath.Match(p.Pattern, filepath.Base(f))
					if ok {
						filtered = append(filtered, f)
					}
				}
				files = filtered
			}
			sort.Strings(files)
			sort.Strings(dirs)
			if files == nil {
				files = []string{}
			}
			if dirs == nil {
				dirs = []string{}
			}
			return result(map[string]any{"files": files, "directories": dirs}), nil
		},
	})
}

// ---- read_file -----------------------------------------------------------

func readFile(reg *catalog.Registry, ctx *LocalToolsCtx) {
	reg.MustRegister(&catalog.ToolEntry{
		Name:        "read_file",
		Title:       "Read a text file",
		Description: "Read a text file from the project (scripts, scenes, resources, configs). Use line_start/line_count for paging long files.",
		Schema: mustSchema(map[string]any{
			"path":       strProp("File path, res:// or project-relative"),
			"line_start": intProp("1-based first line to return (default 1)"),
			"line_count": intProp("Number of lines to return (default 400)"),
		}, "path"),
		Annotations: &mcp.ToolAnnotations{ReadOnlyHint: mcp.BoolPtr(true)},
		Handler: func(raw json.RawMessage) (*mcp.CallToolResult, error) {
			var p struct {
				Path      string `json:"path"`
				LineStart int    `json:"line_start"`
				LineCount int    `json:"line_count"`
			}
			if err := parseArgs(raw, &p); err != nil {
				return mcp.ErrorResult("invalid params: " + err.Error()), nil
			}
			abs, err := ctx.projectPath(p.Path)
			if err != nil {
				return mcp.ErrorResult(err.Error()), nil
			}
			data, err := os.ReadFile(abs)
			if err != nil {
				return mcp.ErrorResult("read: " + err.Error()), nil
			}
			lines := strings.Split(string(data), "\n")
			start := clampInt(p.LineStart, 1, len(lines))
			if p.LineStart == 0 {
				start = 1
			}
			count := p.LineCount
			if count <= 0 {
				count = 400
			}
			end := start - 1 + count
			if end > len(lines) {
				end = len(lines)
			}
			var b strings.Builder
			for i := start - 1; i < end; i++ {
				fmt.Fprintf(&b, "%d\t%s\n", i+1, lines[i])
			}
			return mcp.TextResult(fmt.Sprintf("%s (%d/%d lines):\n%s", p.Path, end-start+1, len(lines), b.String())), nil
		},
	})
}

func clampInt(v, lo, hi int) int {
	if v < lo {
		return lo
	}
	if v > hi {
		return hi
	}
	return v
}

// ---- write_file ----------------------------------------------------------

func writeFile(reg *catalog.Registry, ctx *LocalToolsCtx) {
	reg.MustRegister(&catalog.ToolEntry{
		Name:        "write_file",
		Title:       "Write a text file",
		Description: "Write (create or overwrite) a text file in the project. Parent directories are created as needed. Intended for scripts, shaders and configs.",
		Schema: mustSchema(map[string]any{
			"path":    strProp("File path, res:// or project-relative"),
			"content": strProp("Full file content"),
		}, "path", "content"),
		Annotations: &mcp.ToolAnnotations{IdempotentHint: mcp.BoolPtr(true)},
		Handler: func(raw json.RawMessage) (*mcp.CallToolResult, error) {
			if r, blocked := ctx.denyReadOnly(); blocked {
				return r, nil
			}
			var p struct {
				Path    string `json:"path"`
				Content string `json:"content"`
			}
			if err := parseArgs(raw, &p); err != nil {
				return mcp.ErrorResult("invalid params: " + err.Error()), nil
			}
			abs, err := ctx.projectPath(p.Path)
			if err != nil {
				return mcp.ErrorResult(err.Error()), nil
			}
			if strings.HasSuffix(abs, "project.godot") {
				return mcp.ErrorResult("refusing to overwrite project.godot; use editor tools"), nil
			}
			if err := os.MkdirAll(filepath.Dir(abs), 0o755); err != nil {
				return mcp.ErrorResult("mkdir: " + err.Error()), nil
			}
			if err := os.WriteFile(abs, []byte(p.Content), 0o644); err != nil {
				return mcp.ErrorResult("write: " + err.Error()), nil
			}
			return result(map[string]any{"written": relRes(ctx, abs), "bytes": len(p.Content)}), nil
		},
	})
}

// ---- delete_file ---------------------------------------------------------

func deleteFile(reg *catalog.Registry, ctx *LocalToolsCtx) {
	reg.MustRegister(&catalog.ToolEntry{
		Name:        "delete_file",
		Title:       "Delete a file",
		Description: "Delete a file from the project (scripts, scenes, resources). Protected paths (.git, .godot, project.godot) are refused.",
		Schema: mustSchema(map[string]any{
			"path": strProp("File path, res:// or project-relative"),
		}, "path"),
		Annotations: &mcp.ToolAnnotations{DestructiveHint: mcp.BoolPtr(true)},
		Handler: func(raw json.RawMessage) (*mcp.CallToolResult, error) {
			if r, blocked := ctx.denyReadOnly(); blocked {
				return r, nil
			}
			var p struct {
				Path string `json:"path"`
			}
			if err := parseArgs(raw, &p); err != nil {
				return mcp.ErrorResult("invalid params: " + err.Error()), nil
			}
			abs, err := ctx.projectPath(p.Path)
			if err != nil {
				return mcp.ErrorResult(err.Error()), nil
			}
			if reservedPath(abs) {
				return mcp.ErrorResult("refusing to delete protected path"), nil
			}
			if err := os.Remove(abs); err != nil {
				return mcp.ErrorResult("delete: " + err.Error()), nil
			}
			return result(map[string]any{"deleted": relRes(ctx, abs)}), nil
		},
	})
}

// ---- search_in_project ---------------------------------------------------

func searchProject(reg *catalog.Registry, ctx *LocalToolsCtx) {
	reg.MustRegister(&catalog.ToolEntry{
		Name:        "search_in_project",
		Title:       "Search text in project files",
		Description: "Regex or literal search across project text files. Skips .git, .godot and binary files.",
		Schema: mustSchema(map[string]any{
			"query":       strProp("Text or regular expression to find"),
			"pattern":     strProp("Optional glob limiting which files are searched, e.g. \"*.gd\""),
			"is_regex":    boolProp("Treat query as regex (default true)"),
			"max_results": intProp("Stop after this many matches (default 100)"),
		}, "query"),
		Annotations: &mcp.ToolAnnotations{ReadOnlyHint: mcp.BoolPtr(true)},
		Handler: func(raw json.RawMessage) (*mcp.CallToolResult, error) {
			var p struct {
				Query      string `json:"query"`
				Pattern    string `json:"pattern"`
				IsRegex    *bool  `json:"is_regex"`
				MaxResults int    `json:"max_results"`
			}
			if err := parseArgs(raw, &p); err != nil {
				return mcp.ErrorResult("invalid params: " + err.Error()), nil
			}
			if p.MaxResults <= 0 {
				p.MaxResults = 100
			}
			isRegex := true
			if p.IsRegex != nil {
				isRegex = *p.IsRegex
			}
			var re *regexp.Regexp
			var needle string
			if isRegex {
				var err error
				re, err = regexp.Compile(p.Query)
				if err != nil {
					return mcp.ErrorResult("bad regex: " + err.Error()), nil
				}
			} else {
				needle = p.Query
			}
			limit := p.MaxResults
			matches := []map[string]any{}
			err := filepath.WalkDir(ctx.ProjectRoot, func(path string, d os.DirEntry, err error) error {
				if err != nil {
					return nil
				}
				if d.IsDir() {
					if d.Name() == ".git" || d.Name() == ".godot" {
						return filepath.SkipDir
					}
					return nil
				}
				if limit <= 0 {
					return filepath.SkipAll
				}
				if p.Pattern != "" {
					if ok, _ := filepath.Match(p.Pattern, filepath.Base(path)); !ok {
						return nil
					}
				}
				data, err := os.ReadFile(path)
				if err != nil || !looksTexty(data) {
					return nil
				}
				lines := strings.Split(string(data), "\n")
				for i, line := range lines {
					hit := false
					if re != nil {
						hit = re.MatchString(line)
					} else {
						hit = strings.Contains(line, needle)
					}
					if hit {
						matches = append(matches, map[string]any{
							"file": relRes(ctx, path),
							"line": i + 1,
							"text": strings.TrimSpace(line),
						})
						limit--
						if limit <= 0 {
							return filepath.SkipAll
						}
					}
				}
				return nil
			})
			if err != nil {
				return mcp.ErrorResult("walk: " + err.Error()), nil
			}
			return result(map[string]any{"matches": matches, "count": len(matches)}), nil
		},
	})
}

func looksTexty(data []byte) bool {
	if len(data) == 0 {
		return true
	}
	if strings.HasPrefix(string(data[:min(4, len(data))]), "\x00\x01\x00\x00") {
		return false // Godot binary resource
	}
	nul := 0
	for _, b := range data[:min(2048, len(data))] {
		if b == 0 {
			nul++
		}
	}
	return nul < 2
}

func min(a, b int) int {
	if a < b {
		return a
	}
	return b
}

// ---- read_project_config ---------------------------------------------------

func readProjectConfig(reg *catalog.Registry, ctx *LocalToolsCtx) {
	reg.MustRegister(&catalog.ToolEntry{
		Name:        "read_project_config",
		Title:       "Read project.godot",
		Description: "Read the project.godot config file with its sections (autoloads, display, physics layers, editor plugins...).",
		Schema:      mustSchema(map[string]any{}),
		Annotations: &mcp.ToolAnnotations{ReadOnlyHint: mcp.BoolPtr(true)},
		Handler: func(raw json.RawMessage) (*mcp.CallToolResult, error) {
			abs := filepath.Join(ctx.ProjectRoot, "project.godot")
			data, err := os.ReadFile(abs)
			if err != nil {
				return mcp.ErrorResult("read project.godot: " + err.Error()), nil
			}
			return mcp.TextResult(string(data)), nil
		},
	})
}

// ---- detect_addons ----------------------------------------------------------

func detectAddons(reg *catalog.Registry, ctx *LocalToolsCtx) {
	reg.MustRegister(&catalog.ToolEntry{
		Name:        "detect_addons",
		Title:       "Detect installed addons",
		Description: "Report which addon extension suites (Better Terrain, Dialogic, Nexus Quest Weaver, and any user pack under addons/*/mcp_extensions) are installed in the project, and which tool groups they unlock. Missing packs live in the godot-mcp-extensions repository.",
		Schema:      mustSchema(map[string]any{}),
		Annotations: &mcp.ToolAnnotations{ReadOnlyHint: mcp.BoolPtr(true)},
		Handler: func(raw json.RawMessage) (*mcp.CallToolResult, error) {
			detected := godotenv.DetectAddons(ctx.ProjectRoot)
			return result(map[string]any{
				"addons": detected,
				"hint":   "Activate the matching group with discover_tools to load its tools.",
			}), nil
		},
	})
}

// ---- get_godot_version -------------------------------------------------------

func godotVersion(reg *catalog.Registry, ctx *LocalToolsCtx) {
	reg.MustRegister(&catalog.ToolEntry{
		Name:        "get_godot_version",
		Title:       "Godot version",
		Description: "Return the version of the Godot binary this server will use (from GODOT_BIN or PATH), or of the connected editor when no binary is configured.",
		Schema:      mustSchema(map[string]any{}),
		Annotations: &mcp.ToolAnnotations{ReadOnlyHint: mcp.BoolPtr(true)},
		Handler: func(raw json.RawMessage) (*mcp.CallToolResult, error) {
			bin, err := godotenv.FindGodotBinary()
			if err != nil {
				// No binary on this machine: fall back to the version the
				// connected editor reported in its handshake ack.
				if ctx != nil && ctx.EditorVersion != nil {
					if v := ctx.EditorVersion(); v != "" {
						return result(map[string]any{
							"binary": "editor (bridge)", "version": v,
							"source": "editor",
						}), nil
					}
				}
				return mcp.ErrorResult(err.Error()), nil
			}
			ver, err := godotenv.GodotVersion(bin)
			if err != nil {
				return mcp.ErrorResult(err.Error()), nil
			}
			return result(map[string]any{"binary": bin, "version": ver}), nil
		},
	})
}
