import type { McpServer } from "@modelcontextprotocol/sdk/server/mcp.js";
import { isToolAllowed } from "../config.js";
import { atcTool } from "./atc.js";
import { aunitTool } from "./aunit.js";
import { cdsTool } from "./cds.js";
import { dumpDetailTool, dumpsListTool } from "./dumps.js";
import { healthTool } from "./health.js";
import { searchTool } from "./search.js";
import { sourceTool } from "./source.js";
import { structureTool } from "./structure.js";
import { syntaxTool } from "./syntax.js";
import { tableTool } from "./table.js";
import { transportTool } from "./transport.js";
import { versionsTool } from "./versions.js";
import { whereusedTool } from "./whereused.js";
import type { ToolContext, ToolDef } from "./types.js";
import { briefTool } from "../team/tools/brief.js";
import { cdsCompatTool } from "../team/tools/cdsCompat.js";
import { guardTool } from "../team/tools/guard.js";
import { impactTool } from "../team/tools/impact.js";
import { joinKeyTool } from "../team/tools/joinKey.js";
import { namingTool } from "../team/tools/naming.js";
import { transportTextTool } from "../team/tools/transportText.js";

/** All tools (one file per tool). */
// eslint-disable-next-line @typescript-eslint/no-explicit-any
export const ALL_TOOLS: ToolDef<any>[] = [
  healthTool,
  searchTool,
  sourceTool,
  structureTool,
  tableTool,
  cdsTool,
  transportTool,
  versionsTool,
  whereusedTool,
  syntaxTool,
  dumpsListTool,
  dumpDetailTool,
  atcTool,
  aunitTool,
  // Team layer — composite / pure checks, all display (03)
  impactTool,
  transportTextTool,
  namingTool,
  guardTool,
  cdsCompatTool,
  joinKeyTool,
  briefTool,
];

/** Tools visible for a system: no execute (16) tools on readOnly systems; convention tools only when configured. */
export function toolsForProfile(ctx: ToolContext): ToolDef[] {
  return ALL_TOOLS.filter(
    (t) => isToolAllowed(ctx.profile, t.actvt) && (!t.requiresConventions || Boolean(ctx.team.conventions)),
  );
}

export function registerTools(server: McpServer, ctx: ToolContext): string[] {
  const tools = toolsForProfile(ctx);
  for (const tool of tools) {
    server.registerTool(
      tool.name,
      { title: tool.title, description: tool.description, inputSchema: tool.inputSchema },
      (args: Record<string, unknown>) => tool.run(args as never, ctx),
    );
  }
  return tools.map((t) => t.name);
}
