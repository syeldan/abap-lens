# Connecting AI clients

ABAP Lens is a standard **stdio MCP server**. Every client needs the same two things:

- **command:** `npx`
- **args:** `-y abap-lens --system <name>` (add `--config <file>` if your config is not in the default place)

No environment variables are needed. All settings live in the config file
(`~/.config/abap-lens/config.json`, on Windows `%USERPROFILE%\AppData\Roaming\abap-lens\config.json`).

One server entry = one SAP system. Register `abap-lens-dev`, `abap-lens-qas`, … as separate entries.

> Before the package is on npm, run it from a local clone instead:
> command `node`, args `/path/to/abap-lens/dist/index.js --system dev` (after `npm ci && npm run build`).

---

## Claude Code

```bash
claude mcp add -s user abap-lens-dev -- npx -y abap-lens --system dev
```

## Claude Desktop

`claude_desktop_config.json` (Settings → Developer → Edit Config):

```json
{
  "mcpServers": {
    "abap-lens-dev": { "command": "npx", "args": ["-y", "abap-lens", "--system", "dev"] }
  }
}
```

## Cursor

`~/.cursor/mcp.json` (global) or `.cursor/mcp.json` (project):

```json
{
  "mcpServers": {
    "abap-lens-dev": { "command": "npx", "args": ["-y", "abap-lens", "--system", "dev"] }
  }
}
```

## VS Code (GitHub Copilot agent mode)

`.vscode/mcp.json`:

```json
{
  "servers": {
    "abap-lens-dev": { "type": "stdio", "command": "npx", "args": ["-y", "abap-lens", "--system", "dev"] }
  }
}
```

## Windsurf

`~/.codeium/windsurf/mcp_config.json`:

```json
{
  "mcpServers": {
    "abap-lens-dev": { "command": "npx", "args": ["-y", "abap-lens", "--system", "dev"] }
  }
}
```

## Gemini CLI

```bash
gemini mcp add -s user abap-lens-dev npx -y abap-lens --system dev
```

## OpenAI Codex CLI

```bash
codex mcp add abap-lens-dev -- npx -y abap-lens --system dev
```

## opencode

`opencode.json`:

```json
{
  "$schema": "https://opencode.ai/config.json",
  "mcp": {
    "abap-lens-dev": { "type": "local", "command": ["npx", "-y", "abap-lens", "--system", "dev"], "enabled": true }
  }
}
```

## Any other MCP client

Use a stdio server with the command and args at the top of this page.

---

## Check

Ask the assistant: *"Call sap_health."* The answer shows the SAP system ID, the ZDEVAPI version and the
operations enabled for your user. If it fails:

| Message | Fix |
|---|---|
| `Config file not found` | Create the config file, or pass `--config` |
| `UNAUTHENTICATED` (401) | User or password wrong; check `passwordCommand` in a terminal |
| `NOT_AUTHORIZED` (403) | Your SAP user lacks the `ZDEVAPI` authorization object (see `abap/INSTALL.md`) |
| `DISABLED` (503) | The operation has no `ENABLED = X` row in `ZDEVAPI_CFG` |
| `NETWORK (…CERT…)` | Point `caFile` at the server certificate (STRUST → export as PEM) |
| `response is not JSON` | The ICF node is not active, or `servicePath` is wrong |
