# Client configuration

Copy-paste configs for the MCP clients we verified against. `godot-mcp-extended` is the server binary; adjust the path if you built it yourself. Run it from your game's root to omit `--project`.


> **Protocolo**: el servidor negocia `2024-11-05` → `2026-07-28`. Con clientes que declaran la capacidad `elicitation`, la herramienta `ask_user` pregunta directamente por `elicitation/create`; en el resto de casos pregunta en el panel de Godot o usa `InputRequiredResult` (MRTR). Las extensiones `io.modelcontextprotocol/tasks` y `io.modelcontextprotocol/skills` se anuncian en `initialize`/`server/discover` cuando la versión del cliente las soporta.

## OpenCode

Docs: <https://opencode.ai/docs/mcp-servers> · Config: `opencode.json` (project) or `~/.config/opencode/opencode.json`

```json
{
  "$schema": "https://opencode.ai/config.json",
  "mcp": {
    "servers": {
      "godot": {
        "type": "local",
        "command": ["godot-mcp-extended", "--project", "."],
        "environment": {
          "GODOT_BIN": "/usr/local/bin/godot"
        }
      }
    }
  }
}
```

Notes: `command` is executable + args in one array; the env field is `environment` (not `env`); there is no `enabled` field — use `"disabled": true` to turn a server off. CLI equivalent:

```bash
opencode mcp add godot --env GODOT_BIN=/usr/local/bin/godot -- godot-mcp-extended --project .
```

Remote (run the server with `--transport http --http-addr 127.0.0.1:8642 --token <token>`):

```json
{
  "mcp": {
    "servers": {
      "godot": {
        "type": "remote",
        "url": "http://127.0.0.1:8642/mcp",
        "headers": { "Authorization": "Bearer <token>" }
      }
    }
  }
}
```

## pi

Docs: <https://pi.dev/docs> (package `@earendil-works/pi-coding-agent`) · Config: `~/.pi/agent/mcp.json` (user) or `.pi/mcp.json` (project)

```json
{
  "mcpServers": {
    "godot": {
      "command": "godot-mcp-extended",
      "args": ["--project", "."],
      "env": {
        "GODOT_BIN": "/usr/local/bin/godot"
      }
    }
  }
}
```

CLI equivalent:

```bash
pi mcp add godot --env GODOT_BIN=/usr/local/bin/godot -- godot-mcp-extended --project .
pi mcp list   # verify the connection
```

pi supports stdio and streamable HTTP (no SSE):

```json
{
  "mcpServers": {
    "godot": {
      "url": "http://127.0.0.1:8642/mcp",
      "bearerTokenEnvVar": "GODOT_MCP_TOKEN"
    }
  }
}
```

Project config (`.pi/mcp.json`) is only read after project trust is granted; a project entry with the same name replaces the user-level one. Use `/mcp` inside a session to inspect and reconnect; `/reload` after editing the file.

## Claude Desktop

Config: `claude_desktop_config.json` — macOS `~/Library/Application Support/Claude/claude_desktop_config.json`, Windows `%APPDATA%\Claude\claude_desktop_config.json`, Linux `~/.config/Claude/claude_desktop_config.json`

```json
{
  "mcpServers": {
    "godot": {
      "command": "godot-mcp-extended",
      "args": ["--project", "/path/to/your/game"]
    }
  }
}
```

## Claude Code

Config: `.mcp.json` in the project root (or `~/.claude.json` for user scope)

```json
{
  "mcpServers": {
    "godot": {
      "command": "godot-mcp-extended",
      "args": ["--project", "."],
      "env": {
        "GODOT_BIN": "/usr/local/bin/godot"
      }
    }
  }
}
```

CLI equivalent:

```bash
claude mcp add godot --env GODOT_BIN=/usr/local/bin/godot -- godot-mcp-extended --project .
```

## Cursor

Config: `.cursor/mcp.json` in the project root

```json
{
  "mcpServers": {
    "godot": {
      "command": "godot-mcp-extended",
      "args": ["--project", "."]
    }
  }
}
```

## VS Code (GitHub Copilot)

Config: `.mcp.json` in the workspace root (portable format) or `~/.copilot/mcp-config.json` (global)

```json
{
  "servers": {
    "godot": {
      "command": "godot-mcp-extended",
      "args": ["--project", "."],
      "env": {
        "GODOT_BIN": "/usr/local/bin/godot"
      }
    }
  }
}
```

For remote:

```json
{
  "servers": {
    "godot": {
      "url": "http://127.0.0.1:8642/mcp",
      "headers": { "Authorization": "Bearer <token>" }
    }
  }
}
```

## Zed

Config: `settings.json` → Settings → AI → MCP Servers → Add Server (writes the `context_servers` key)

```json
{
  "context_servers": {
    "godot": {
      "command": "godot-mcp-extended",
      "args": ["--project", "."],
      "env": {}
    }
  }
}
```

Zed handles `notifications/tools/list_changed` natively, so `discover_tools` updates the tool list live.

## Cline

Config: `~/.cline/data/settings/cline_mcp_settings.json` (CLI, override with `CLINE_MCP_SETTINGS_PATH`) or the VS Code extension's **MCP Servers → Configure** tab

```json
{
  "mcpServers": {
    "godot": {
      "command": "godot-mcp-extended",
      "args": ["--project", "."],
      "env": {
        "GODOT_BIN": "/usr/local/bin/godot"
      },
      "disabled": false,
      "autoApprove": []
    }
  }
}
```

## Windsurf (Cascade)

Config: `~/.config/devin/mcp_config.json` (the file Cascade edits via **Add Server → Open MCP config file**)

```json
{
  "mcpServers": {
    "godot": {
      "command": "godot-mcp-extended",
      "args": ["--project", "."]
    }
  }
}
```

Remote:

```json
{
  "mcpServers": {
    "godot": {
      "url": "http://127.0.0.1:8642/mcp",
      "headers": { "Authorization": "Bearer <token>" }
    }
  }
}
```

Press the refresh button in the MCP panel after adding.

## Continue

Config: `~/.continue/config.yaml`

```yaml
experimental:
  modelContextProtocolServers:
    - command: godot-mcp-extended
      args: ["--project", "."]
      env:
        GODOT_BIN: /usr/local/bin/godot
```

## Gemini CLI

Config: `~/.gemini/settings.json`

```json
{
  "mcpServers": {
    "godot": {
      "command": "godot-mcp-extended",
      "args": ["--project", "."]
    }
  }
}
```

CLI equivalent: `gemini mcp add godot -- godot-mcp-extended --project .`

---

### Verifying any client

After connecting, ask the model to run `get_status`. Expected: `"editor_connected": true`, `"total_tools": 68` or more (meta + local + editor + suites), and your project path. If `editor_connected` is false, open the project in Godot with the addon enabled and run `refresh_tools`.
