import type { McpServer } from "@modelcontextprotocol/sdk/server/mcp.js";
import type { TeamConfig } from "../config.js";
import { readText, resourcesFor } from "./resources.js";

export function registerResources(server: McpServer, team: TeamConfig): string[] {
  const list = resourcesFor(team);
  for (const r of list) {
    // only files named in the config — never a path from the client
    server.registerResource(r.name, r.uri, { title: r.title, description: r.description, mimeType: r.mimeType }, async (uri) => ({
      contents: [{ uri: uri.href, mimeType: r.mimeType, text: readText(r.file) }],
    }));
  }
  return list.map((r) => r.uri);
}
