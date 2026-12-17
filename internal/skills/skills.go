// Package skills implements the official MCP Skills extension
// (io.modelcontextprotocol/skills, SEP-2640): MCP servers expose Agent
// Skills — directories with a SKILL.md file and optional supporting files —
// so clients can discover and load reusable workflows.
//
// Skill sources, in exposure order:
//
//  1. Builtin skills embedded in the server binary (go:embed).
//  2. Project skills at <project>/skills/<name>/SKILL.md (checked into the
//     game project so teams can share them).
//  3. Managed skills at <project>/.godot-mcp/skills/<name>/SKILL.md
//     (installed through the editor panel or ask_user-driven flows).
//
// Every skill file is served as an MCP resource under the skill:// scheme:
// skill://<name>/SKILL.md, skill://<name>/references/foo.md, ...
package skills

import (
	"crypto/sha256"
	"embed"
	"encoding/hex"
	"fmt"
	"io/fs"
	"os"
	"path/filepath"
	"sort"
	"strings"
	"sync"
	"time"
)

//go:embed builtin
var builtinFS embed.FS

// SkillFile is one file of a skill manifest.
type SkillFile struct {
	URI    string `json:"uri"`
	Digest string `json:"digest,omitempty"`
	Size   int    `json:"size,omitempty"`
}

// Skill is one discovered Agent Skill.
type Skill struct {
	Name        string
	Dir         string
	Source      string // "builtin" | "project" | "managed"
	Files       []SkillFile
	FrontMatter map[string]any
}

// Registry resolves the skill:// resource space.
type Registry struct {
	mu       sync.RWMutex
	project  string
	lastScan time.Time
	skills   []*Skill
	byURI    map[string]*Skill // uri prefix (skill://name) -> skill
	ttlMs    int
}

// New builds a registry for a Godot project root ("" disables project
// sources).
func New(projectRoot string) *Registry {
	return &Registry{
		project: projectRoot,
		ttlMs:   300_000,
	}
}

// Rescan reloads every source. It is cheap: builtin skills are in memory and
// project skills are small directories.
func (r *Registry) Rescan() {
	r.mu.Lock()
	defer r.mu.Unlock()
	r.skills = nil
	r.byURI = map[string]*Skill{}

	r.addBuiltin()
	if r.project != "" {
		r.addDirSource(filepath.Join(r.project, "skills"), "project")
		r.addDirSource(filepath.Join(r.project, ".godot-mcp", "skills"), "managed")
	}
	r.lastScan = time.Now()
}

func (r *Registry) addBuiltin() {
	entries, err := fs.ReadDir(builtinFS, "builtin")
	if err != nil {
		return
	}
	for _, e := range entries {
		if !e.IsDir() {
			continue
		}
		if skill := r.readSkillDirFS("builtin", filepath.Join("builtin", e.Name()), e.Name(), "builtin"); skill != nil {
			r.appendSkill(skill)
		}
	}
}

func (r *Registry) addDirSource(root, source string) {
	entries, err := os.ReadDir(root)
	if err != nil {
		return
	}
	for _, e := range entries {
		if !e.IsDir() {
			continue
		}
		skill := r.readSkillDirOS(root, e.Name(), source)
		if skill != nil {
			r.appendSkill(skill)
		}
	}
}

// readSkillDirOS reads a skill directory on disk.
func (r *Registry) readSkillDirOS(root, name, source string) *Skill {
	dir := filepath.Join(root, name)
	entries, err := os.ReadDir(dir)
	if err != nil {
		return nil
	}
	skill := &Skill{Name: name, Dir: dir, Source: source, FrontMatter: map[string]any{}}
	for _, e := range entries {
		if e.IsDir() || strings.HasPrefix(e.Name(), ".") {
			continue
		}
		rel := e.Name()
		uri := fmt.Sprintf("skill://%s/%s", name, rel)
		data, err := os.ReadFile(filepath.Join(dir, rel))
		if err != nil {
			continue
		}
		sum := sha256.Sum256(data)
		skill.Files = append(skill.Files, SkillFile{
			URI:    uri,
			Digest: "sha256:" + hex.EncodeToString(sum[:]),
			Size:   len(data),
		})
	}
	if err := skill.readMetaFromDisk(dir); err != nil {
		return nil
	}
	sortSkillFiles(skill)
	return skill
}

// readSkillDirFS reads a builtin skill from the embedded FS.
func (r *Registry) readSkillDirFS(_ string, dir, name, source string) *Skill {
	entries, err := fs.ReadDir(builtinFS, dir)
	if err != nil {
		return nil
	}
	skill := &Skill{Name: name, Source: source, FrontMatter: map[string]any{}}
	for _, e := range entries {
		if e.IsDir() || strings.HasPrefix(e.Name(), ".") {
			continue
		}
		uri := fmt.Sprintf("skill://%s/%s", name, e.Name())
		data, err := fs.ReadFile(builtinFS, filepath.Join(dir, e.Name()))
		if err != nil {
			continue
		}
		sum := sha256.Sum256(data)
		skill.Files = append(skill.Files, SkillFile{
			URI:    uri,
			Digest: "sha256:" + hex.EncodeToString(sum[:]),
			Size:   len(data),
		})
	}
	skill.FrontMatter = parseFrontmatterBuiltin(builtinFS, dir)
	if fm, ok := skill.FrontMatter["name"].(string); ok && fm != "" {
		skill.Name = fm
	}
	sortSkillFiles(skill)
	return skill
}

// readMetaFromDisk parses the SKILL.md frontmatter of an on-disk skill.
func (s *Skill) readMetaFromDisk(dir string) error {
	data, err := os.ReadFile(filepath.Join(dir, "SKILL.md"))
	if err != nil {
		return err
	}
	fm := ParseFrontmatter(string(data))
	if name, ok := fm["name"].(string); ok && name != "" {
		s.Name = name
	}
	s.FrontMatter = fm
	return nil
}

func (r *Registry) appendSkill(s *Skill) {
	r.skills = append(r.skills, s)
	r.byURI[skillPrefix(s.Name)] = s
}

func skillPrefix(name string) string {
	return fmt.Sprintf("skill://%s", name)
}

func sortSkillFiles(s *Skill) {
	sort.Slice(s.Files, func(i, j int) bool { return s.Files[i].URI < s.Files[j].URI })
	// SKILL.md first so the manifest reads naturally.
	for i, f := range s.Files {
		if strings.HasSuffix(f.URI, "/SKILL.md") && i != 0 {
			s.Files[0], s.Files[i] = s.Files[i], s.Files[0]
			break
		}
	}
}

// List returns every discovered skill sorted by name.
func (r *Registry) List() []Skill {
	r.mu.RLock()
	defer r.mu.RUnlock()
	out := make([]Skill, 0, len(r.skills))
	for _, s := range r.skills {
		out = append(out, *s)
	}
	sort.Slice(out, func(i, j int) bool { return out[i].Name < out[j].Name })
	return out
}

// TTLms suggests client cache duration.
func (r *Registry) TTLms() int {
	return r.ttlMs
}

// Read returns the bytes of one skill file.
func (r *Registry) Read(uri string) ([]byte, error) {
	if !strings.HasPrefix(uri, "skill://") {
		return nil, fmt.Errorf("not a skill uri: %s", uri)
	}
	rest := strings.TrimPrefix(uri, "skill://")
	slash := strings.Index(rest, "/")
	if slash <= 0 {
		return nil, fmt.Errorf("malformed skill uri: %s", uri)
	}
	name := rest[:slash]
	rel := rest[slash+1:]
	if rel == "" || strings.Contains(rel, "..") {
		return nil, fmt.Errorf("malformed skill path: %s", uri)
	}
	r.mu.RLock()
	defer r.mu.RUnlock()
	for _, s := range r.skills {
		if s.Name != name {
			continue
		}
		if s.Source == "builtin" {
			data, err := fs.ReadFile(builtinFS, filepath.Join("builtin", name, rel))
			if err != nil {
				// The manifest may live under a folder renamed by frontmatter.
				data, err = fs.ReadFile(builtinFS, filepath.Join("builtin", rel))
			}
			if err != nil {
				return nil, err
			}
			return data, nil
		}
		return os.ReadFile(filepath.Join(s.Dir, rel))
	}
	return nil, fmt.Errorf("unknown skill: %s", name)
}

// ListDirectory lists the files of a skill folder (resources/directory/read).
func (r *Registry) ListDirectory(uri string) ([]map[string]any, error) {
	uri = strings.TrimSuffix(uri, "/")
	if !strings.HasPrefix(uri, "skill://") {
		return nil, fmt.Errorf("not a skill uri: %s", uri)
	}
	rest := strings.TrimPrefix(uri, "skill://")
	if strings.Contains(rest, "..") {
		return nil, fmt.Errorf("malformed skill uri: %s", uri)
	}
	r.mu.RLock()
	defer r.mu.RUnlock()
	var out []map[string]any
	for _, s := range r.skills {
		prefix := skillPrefix(s.Name)
		if rest != s.Name {
			continue
		}
		for _, f := range s.Files {
			rel := strings.TrimPrefix(strings.TrimPrefix(f.URI, prefix), "/")
			out = append(out, map[string]any{
				"uri":      f.URI,
				"name":     rel,
				"mimeType": mimeFor(rel),
			})
		}
		return out, nil
	}
	return nil, fmt.Errorf("unknown skill directory: %s", uri)
}

// ParseFrontmatter extracts YAML frontmatter fields from a SKILL.md body.
// It intentionally avoids a YAML dependency: skills only need the flat
// `name`/`description` (plus any simple `key: value` lines) per the Agent
// Skills spec.
func ParseFrontmatter(text string) map[string]any {
	fm := map[string]any{}
	lines := strings.Split(text, "\n")
	if len(lines) == 0 || strings.TrimSpace(lines[0]) != "---" {
		return fm
	}
	for _, line := range lines[1:] {
		trimmed := strings.TrimSpace(line)
		if trimmed == "---" {
			break
		}
		idx := strings.Index(trimmed, ":")
		if idx <= 0 {
			continue
		}
		key := strings.TrimSpace(trimmed[:idx])
		val := strings.TrimSpace(trimmed[idx+1:])
		val = strings.Trim(val, `"'`)
		if key != "" {
			fm[key] = val
		}
	}
	return fm
}

func parseFrontmatterBuiltin(f embed.FS, dir string) map[string]any {
	data, err := fs.ReadFile(f, filepath.Join(dir, "SKILL.md"))
	if err != nil {
		return map[string]any{}
	}
	return ParseFrontmatter(string(data))
}

func mimeFor(name string) string {
	switch {
	case strings.HasSuffix(name, ".md"):
		return "text/markdown"
	case strings.HasSuffix(name, ".json"):
		return "application/json"
	case strings.HasSuffix(name, ".gd"):
		return "text/x-gdscript"
	case strings.HasSuffix(name, ".py"):
		return "text/x-python"
	default:
		return "text/plain"
	}
}
