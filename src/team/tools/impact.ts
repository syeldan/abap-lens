import { z } from "zod";
import { textResult } from "../../tools/format.js";
import { columns, objectName } from "../../tools/run.js";
import type { ToolDef } from "../../tools/types.js";
import { guardVerdict } from "./guard.js";
import { data, section, SYNTAX_TYPES, TYPES, type TransportObjectData, VERSION_TYPES, WHEREUSED_TYPES } from "./common.js";

interface WhereUsed {
  hits: { using_type: string; using_name: string; part: string; include: string; main_program: string; package: string }[];
  hidden_unauthorized: number;
  index_note: string;
}
interface Versions { versions: { version_no: string; current: boolean; request: string; author: string; date: string; time: string; part: string }[] }

const ATC_TYPES = new Set(TYPES);

const inputSchema = {
  object_type: z.enum(TYPES).describe("Repository object type"),
  object_name: objectName,
  top: z.number().int().min(1).max(200).optional().describe("Where-used rows shown (default 20)"),
};

export const impactTool: ToolDef<typeof inputSchema> = {
  name: "sap_impact_check",
  title: "Change impact check",
  description:
    "One call before changing an object: where-used (top N, with index note), open transport requests holding it, " +
    "last 5 versions, syntax status and ATC summary (syntax/ATC not on readOnly systems). Read/check only: does not change, lock or transport anything.",
  actvt: "03",
  inputSchema,
  run: async (a, ctx) => {
    const type = a.object_type;
    const name = a.object_name.toUpperCase();
    const top = a.top ?? 20;
    const exec = ctx.profile.allowExecute;
    const parts = await Promise.all([
      section("Where-used", async () => {
        if (!WHEREUSED_TYPES.has(type)) return `not available for ${type}`;
        const w = await data<WhereUsed>(ctx, "whereused", { object_type: type, object_name: name, max: 500 });
        const users = [...new Map(w.hits.map((h) => [`${h.using_type} ${h.using_name}`, h])).values()];
        const shown = users.slice(0, top).map((h) => [h.using_type, h.using_name, h.package, h.main_program ? `main ${h.main_program}` : ""]);
        return [`${users.length} using object(s), ${w.hits.length} hit(s)${w.hidden_unauthorized ? `, ${w.hidden_unauthorized} hidden` : ""}` +
          (users.length > top ? ` — showing ${top}` : ""), columns(shown), `Note: ${w.index_note}`].filter(Boolean).join("\n");
      }),
      section("Open transports", async () => {
        const d = await data<TransportObjectData>(ctx, "transport.info", { object_type: type, object_name: name });
        return guardVerdict(d, ctx.profile.user).lines.join("\n");
      }),
      section("Versions (last 5)", async () => {
        if (!VERSION_TYPES.has(type)) return `not available for ${type}`;
        const v = await data<Versions>(ctx, "object.versions", { object_type: type, object_name: name, max: 50 });
        const rows = [...v.versions]
          .sort((x, y) => `${y.date}${y.time}`.localeCompare(`${x.date}${x.time}`))
          .slice(0, 5)
          .map((x) => [x.date, x.time, x.current ? "current" : x.version_no, x.request, x.author, x.part]);
        return rows.length ? columns(rows) : "no versions";
      }),
      section("Syntax", async () => {
        if (!exec) return "skipped: not allowed on this system (readOnly)";
        if (!SYNTAX_TYPES.has(type)) return `not available for ${type}`;
        const s = await data<{ ok: boolean; errors: number; warnings: number; messages: { severity: string; include: string; line: number; text: string }[] }>(
          ctx, "syntax.check", { object_type: type, object_name: name }, true);
        return [`${s.ok ? "OK" : "ERRORS"} · ${s.errors} error(s), ${s.warnings} warning(s)`,
          ...s.messages.slice(0, 5).map((m) => `${m.severity} ${m.include}:${m.line} ${m.text}`)].join("\n");
      }),
      section("ATC", async () => {
        if (!exec) return "skipped: not allowed on this system (readOnly)";
        if (!ATC_TYPES.has(type)) return `not available for ${type}`;
        const r = await data<{ summary: { total: number; priority_1: number; priority_2: number; priority_3: number; exempted: number };
          findings: { priority: number; check_title: string; message: string; include: string; line: number }[] }>(
          ctx, "atc.run", { object_type: type, object_name: name, max: 50 }, true);
        const s = r.summary;
        return [`P1 ${s.priority_1} · P2 ${s.priority_2} · P3 ${s.priority_3}${s.exempted ? ` · exempted ${s.exempted}` : ""}`,
          ...r.findings.filter((f) => f.priority <= 2).slice(0, 5).map((f) => `P${f.priority} ${f.include}:${f.line} ${f.message}`)].join("\n");
      }),
    ]);
    return textResult([`# Impact · ${type} ${name} · ${ctx.profile.name.toUpperCase()}`, ...parts].join("\n\n"));
  },
};
