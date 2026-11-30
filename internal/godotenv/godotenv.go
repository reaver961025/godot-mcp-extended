// Package godotenv locates Godot installations and projects on this
// machine, mirroring the detection order of the reference MCP servers:
// explicit flag/env first, then well-known install paths.
package godotenv

import (
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"strings"
)

// FindGodotBinary locates the Godot editor binary.
//
// Order:
//  1. GODOT_BIN environment variable
//  2. godot / Godot on PATH
//  3. well-known install locations per OS
func FindGodotBinary() (string, error) {
	if v := os.Getenv("GODOT_BIN"); v != "" {
		if fileExists(v) {
			return v, nil
		}
		// A bare command name: let PATH resolve it.
		if p, err := exec.LookPath(v); err == nil {
			return p, nil
		}
		return "", fmt.Errorf("GODOT_BIN=%s does not exist", v)
	}

	for _, name := range []string{"godot", "Godot"} {
		if p, err := exec.LookPath(name); err == nil {
			return p, nil
		}
	}

	for _, candidate := range wellKnownPaths() {
		if fileExists(candidate) {
			return candidate, nil
		}
	}
	return "", fmt.Errorf("godot binary not found; set GODOT_BIN")
}

func wellKnownPaths() []string {
	home, _ := os.UserHomeDir()
	switch runtime.GOOS {
	case "darwin":
		paths := []string{"/Applications/Godot.app/Contents/MacOS/Godot"}
		for minor := 0; minor <= 10; minor++ {
			paths = append(paths, fmt.Sprintf("/Applications/Godot_4.%d.app/Contents/MacOS/Godot", minor))
		}
		if home != "" {
			paths = append(paths, filepath.Join(home, "Applications/Godot.app/Contents/MacOS/Godot"))
		}
		return paths
	case "windows":
		paths := []string{
			`C:\Program Files\Godot\Godot.exe`,
			`C:\Program Files (x86)\Godot\Godot.exe`,
		}
		if local := os.Getenv("LOCALAPPDATA"); local != "" {
			paths = append(paths, filepath.Join(local, "Programs", "Godot", "Godot.exe"))
		}
		return paths
	default: // linux and the BSDs
		return []string{
			"/snap/bin/godot",
			"/var/lib/flatpak/exports/bin/org.godotengine.Godot",
			"/usr/local/bin/godot",
			"/usr/bin/godot",
		}
	}
}

func fileExists(p string) bool {
	info, err := os.Stat(p)
	return err == nil && !info.IsDir()
}

// FindProjectRoot walks up from dir (or the process working directory)
// looking for project.godot.
func FindProjectRoot(start string) (string, error) {
	if start == "" {
		cwd, err := os.Getwd()
		if err != nil {
			return "", err
		}
		start = cwd
	}
	abs, err := filepath.Abs(start)
	if err != nil {
		return "", err
	}
	dir := abs
	for {
		if fileExists(filepath.Join(dir, "project.godot")) {
			return dir, nil
		}
		parent := filepath.Dir(dir)
		if parent == dir {
			return "", fmt.Errorf("no project.godot found upward from %s", abs)
		}
		dir = parent
	}
}

// DetectAddons reports which of the supported companion addons are present
// in the project by looking for their plugin.cfg.
//
// The keys of the returned map are the addon group names used by the tool
// catalog (better_terrain, dialogic, quest_weaver).
func DetectAddons(projectRoot string) map[string]bool {
	detected := map[string]bool{}
	for group, rel := range map[string]string{
		"better_terrain": "addons/better-terrain/plugin.cfg",
		"dialogic":       "addons/dialogic/plugin.cfg",
		"quest_weaver":   "addons/quest_weaver/plugin.cfg",
	} {
		detected[group] = fileExists(filepath.Join(projectRoot, rel))
	}
	return detected
}

// GodotVersion runs `godot --version` and returns the trimmed output.
func GodotVersion(godotBin string) (string, error) {
	cmd := exec.Command(godotBin, "--version")
	out, err := cmd.Output()
	if err != nil {
		return "", fmt.Errorf("godot --version failed: %w", err)
	}
	return strings.TrimSpace(string(out)), nil
}
