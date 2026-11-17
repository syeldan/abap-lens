import { z } from "zod";
import { errorResult, textResult } from "../../tools/format.js";
import { objectName } from "../../tools/run.js";
import type { ToolContext, ToolDef } from "../../tools/types.js";
import { data, TYPES, type TransportObjectData } from "./common.js";

export interface GuardVerdict {
  verdict: "OK" | "OWN" | "FOREIGN";
  lines: string[];
}

/** Pure: classifies the open requests holding an object. */
export function guardVerdict(d: TransportObjectData, user: string): GuardVerdict {
  const me = user.toUpperCase();
  const open = d.open_requests;
  const foreign = open.filter((r) => r.owner.toUpperCase() !== me);
  const own = open.filter((r) => r.owner.toUpperCase() === me);
  const fmt = (r: TransportObjectData["open_requests"][number]) =>
    `${r.request}${r.parent ? ` (in ${r.parent})` : ""} · ${r.owner} · ${r.date} · ${r.text}`;
  if (foreign.length) {
    return { verdict: "FOREIGN", lines: [
      `WARNING: locked in another developer's open request — do not edit; agree with the owner first.`,
      ...foreign.map((r) => `  ${fmt(r)}`),
      ...own.map((r) => `  (also yours: ${fmt(r)})`),
    ] };
  }
  if (own.length) {
    return { verdict: "OWN", lines: ["OK: already in your own open request — use it:", ...own.map((r) => `  ${fmt(r)}`)] };
  }
  return { verdict: "OK", lines: ["OK: not in any open request; a new task will be needed when you edit."] };
}

const inputSchema = {
  object_type: z.enum(TYPES).describe("Repository object type"),
  object_name: objectName,
};

export async function runGuard(ctx: ToolContext, type: string, name: string): Promise<GuardVerdict> {
  const d = await data<TransportObjectData>(ctx, "transport.info", { object_type: type, object_name: name });
  return guardVerdict(d, ctx.profile.user);
}

export const guardTool: ToolDef<typeof inputSchema> = {
  name: "sap_foreign_transport_guard",
  title: "Foreign transport guard",
  description:
    "Before editing an object: warns if it is locked in another developer's open transport request " +
    "(or tells you which of your own requests already holds it). Read only; does not lock or create requests.",
  actvt: "03",
  inputSchema,
  run: async (a, ctx) => {
    try {
      const v = await runGuard(ctx, a.object_type, a.object_name);
      return textResult(`${a.object_type} ${a.object_name.toUpperCase()} · ${v.verdict}\n${v.lines.join("\n")}`);
    } catch (err) {
      return errorResult(err);
    }
  },
};
