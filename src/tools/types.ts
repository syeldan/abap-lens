import type { z } from "zod";
import type { ZdevapiClient } from "../client.js";
import type { Actvt, Profile, TeamConfig } from "../config.js";

export interface ToolResult {
  [key: string]: unknown;
  content: { type: "text"; text: string }[];
  isError?: boolean;
}

export interface ToolContext {
  client: ZdevapiClient;
  profile: Profile;
  team: TeamConfig;
}

/** One MCP tool = one ZDEVAPI operation (or a composite / pure check). */
export interface ToolDef<Shape extends z.ZodRawShape = z.ZodRawShape> {
  name: string;
  title: string;
  /** Short; must say what the tool does NOT do. */
  description: string;
  /** 03 or 16 — 16 tools are not registered on readOnly systems. */
  actvt: Actvt;
  /** Registered only when the config has team.conventions */
  requiresConventions?: boolean;
  inputSchema: Shape;
  run(args: z.infer<z.ZodObject<Shape>>, ctx: ToolContext): Promise<ToolResult>;
}
