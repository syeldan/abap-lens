import { z } from "zod";
import { errorResult, jsonResult, textResult } from "./format.js";
import type { ToolDef } from "./types.js";

const inputSchema = {
  format: z.enum(["text", "json"]).optional().describe("text (default, compact) or json"),
};

export const healthTool: ToolDef<typeof inputSchema> = {
  name: "sap_health",
  title: "ZDEVAPI health",
  description:
    "Shows which SAP system the ZDEVAPI service answers from, its version and the operations " +
    "enabled and authorized for this user. Does not read source, tables or business data.",
  actvt: "03",
  inputSchema,
  async run(args, { client, profile }) {
    try {
      const h = await client.health();
      if (args.format === "json") return jsonResult({ system_key: profile.name, ...h });
      const ops = h.operations.length ? h.operations.join(", ") : "(none enabled)";
      return textResult(
        `System ${h.system} · ZDEVAPI ${h.version} · system ${profile.name}` +
          `${profile.allowExecute ? "" : " (display only)"}\n` +
          `Operations (${h.operations.length}): ${ops}`,
      );
    } catch (err) {
      return errorResult(err);
    }
  },
};
