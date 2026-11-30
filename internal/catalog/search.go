package catalog

import (
	"fmt"
	"sort"
	"strings"
)

// SearchResult is one ranked tool match.
type SearchResult struct {
	Name        string `json:"name"`
	Title       string `json:"title,omitempty"`
	Description string `json:"description,omitempty"`
	Group       string `json:"group,omitempty"`
	Score       int    `json:"-"`
	// RequiredParams lists the names of required properties of the input
	// schema, rendered into the search output so the model knows what a
	// call needs.
	RequiredParams []string `json:"required_params,omitempty"`
}

// Search ranks tools by keyword, combining the yanhuifair approach
// (word-substring matching on name+description with bonus points) with
// group-keyword matching. Words are AND-ed: every word must match somewhere.
//
// Scoring per tool:
//
//	+12  all words appear in the name
//	+4   the full keyword string appears in the description
//	+2   per word found in the name (partial credit)
//	+3   all words appear in the group name or the group keywords
//
// Results are sorted by score desc, then name asc.
func (r *Registry) Search(query string, limit int) []SearchResult {
	query = strings.ToLower(strings.TrimSpace(query))
	if query == "" {
		return nil
	}
	if limit <= 0 {
		limit = 25
	}
	words := strings.Fields(query)
	full := strings.Join(words, " ")

	r.mu.RLock()
	defer r.mu.RUnlock()

	results := []SearchResult{}
	for _, t := range r.tools {
		name := strings.ToLower(t.Name)
		desc := strings.ToLower(t.Description)
		groupName := ""
		groupKeywords := []string(nil)
		if t.Group != "" {
			if g, ok := r.groups[t.Group]; ok {
				groupName = strings.ToLower(g.Name)
				groupKeywords = g.Keywords
			}
		}

		matched := true
		score := 0
		nameHits := 0
		groupHits := 0
		for _, w := range words {
			inName := strings.Contains(name, w)
			inHay := inName || strings.Contains(desc, w)
			if !inHay {
				// A word can also match via its group's name or keywords,
				// which lets "dialogue" surface dialogic tools whose names
				// use different vocabulary.
				inGroup := strings.Contains(groupName, w)
				if !inGroup {
					for _, gk := range groupKeywords {
						if strings.Contains(strings.ToLower(gk), w) {
							inGroup = true
							break
						}
					}
				}
				if !inGroup {
					matched = false
					break
				}
				groupHits++
				continue
			}
			if inName {
				nameHits++
			}
			if inGroupHit(t.Group, r.groups, w) {
				groupHits++
			}
		}
		if !matched {
			continue
		}
		if nameHits == len(words) {
			score += 12
		}
		score += 2 * nameHits
		if groupHits > 0 {
			score += 3
		}
		if full != "" && strings.Contains(desc, full) {
			score += 4
		}

		results = append(results, SearchResult{
			Name:           t.Name,
			Title:          t.Title,
			Description:    t.Description,
			Group:          t.Group,
			Score:          score,
			RequiredParams: requiredParamsOf(t),
		})
	}

	sort.Slice(results, func(i, j int) bool {
		if results[i].Score != results[j].Score {
			return results[i].Score > results[j].Score
		}
		return results[i].Name < results[j].Name
	})
	if len(results) > limit {
		results = results[:limit]
	}
	return results
}

// inGroupHit reports whether the word matches the tool's group name or one
// of its keywords. The caller already holds the read lock.
func inGroupHit(group string, groups map[string]*GroupDef, word string) bool {
	if group == "" {
		return false
	}
	g, ok := groups[group]
	if !ok {
		return false
	}
	if strings.Contains(strings.ToLower(g.Name), word) {
		return true
	}
	for _, kw := range g.Keywords {
		if strings.Contains(strings.ToLower(kw), word) {
			return true
		}
	}
	return false
}

// requiredParamsOf extracts the required-property names from a JSON schema.
func requiredParamsOf(t *ToolEntry) []string {
	if t.Schema == nil {
		return nil
	}
	req, ok := t.Schema["required"]
	if !ok {
		return nil
	}
	arr, ok := req.([]any)
	if !ok {
		return nil
	}
	out := make([]string, 0, len(arr))
	for _, v := range arr {
		if s, ok := v.(string); ok {
			out = append(out, s)
		}
	}
	return out
}

// FormatSearchResults renders search results as the text block returned by
// the search_tools MCP tool.
func FormatSearchResults(query string, results []SearchResult, total int) string {
	var b strings.Builder
	if len(results) == 0 {
		fmt.Fprintf(&b, "No tools found for %q.\n", query)
		return b.String()
	}
	shown := len(results)
	fmt.Fprintf(&b, "Found %d tool(s) for %q (showing %d):\n", total, query, shown)
	for _, res := range results {
		sig := "(no required args)"
		if len(res.RequiredParams) > 0 {
			sig = "(" + strings.Join(res.RequiredParams, ", ") + ")"
		}
		group := ""
		if res.Group != "" {
			group = fmt.Sprintf("  [group: %s]", res.Group)
		}
		fmt.Fprintf(&b, "- %s%s — %s%s\n", res.Name, sig, res.Description, group)
	}
	b.WriteString("Tip: activate a group with `discover_tools` to load more tools on demand.\n")
	return b.String()
}
