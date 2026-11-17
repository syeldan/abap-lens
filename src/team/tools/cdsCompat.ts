import { z } from "zod";
import { errorResult, textResult } from "../../tools/format.js";
import type { ToolDef } from "../../tools/types.js";
import { checkCdsCompat } from "../cdsCompat.js";
import { loadCdsLimits } from "../resources.js";
import { data, section } from "./common.js";

const inputSchema = {
  ddl_name: z.string().regex(/^[A-Za-z0-9_/]{1,40}$/).optional().describe("DDL source to read from SAP"),
  ddl_source: z.string().max(200_000).optional().describe("DDL text to check (e.g. a draft not yet in SAP)"),
  run_atc: z.boolean().optional().describe("Also run ATC on ddl_name (not on readOnly systems)"),
};

export const cdsCompatTool: ToolDef<typeof inputSchema> = {
  name: "sap_cds_compat_check",
  title: "CDS 7.53 compatibility check",
  description:
    "Static check of a DDL source for features not available on NW 7.53 classic CDS (view entities, RAP, new date types, " +
    "missing sqlViewName, lpad in joins). Rules in abap-lens://cds-rules. Does not activate or change the DDL.",
  actvt: "03",
  inputSchema,
  run: async (a, ctx) => {
    try {
      if (!a.ddl_name && !a.ddl_source) return textResult("ERROR BAD_INPUT: give ddl_name or ddl_source");
      let source = a.ddl_source;
      let head = "DDL text";
      if (!source) {
        const d = await data<{ ddl_name: string; state: string; lines: string[]; total_lines: number }>(ctx, "ddic.cds", { ddl_name: a.ddl_name, max_lines: 20000 });
        source = d.lines.join("\n");
        head = `DDLS ${d.ddl_name} (${d.state}, ${d.total_lines} lines)`;
      }
      const limits = loadCdsLimits(ctx.team);
      const f = checkCdsCompat(source, limits);
      const errors = f.filter((x) => x.severity === "error").length;
      const out = [`${head} · ${errors ? "INCOMPATIBLE" : "OK"} for ${limits.release} · ${errors} error(s), ${f.length - errors} warning(s)`,
        ...f.map((x) => `${x.severity} ${x.id} line ${x.line}: ${x.message}\n    ${x.snippet}`)];
      if (a.run_atc && a.ddl_name) {
        out.push(ctx.profile.allowExecute
          ? await section("ATC", async () => {
              const r = await data<{ summary: { total: number; priority_1: number; priority_2: number; priority_3: number } }>(
                ctx, "atc.run", { object_type: "DDLS", object_name: a.ddl_name }, true);
              return `P1 ${r.summary.priority_1} · P2 ${r.summary.priority_2} · P3 ${r.summary.priority_3}`;
            })
          : "## ATC\nskipped: not allowed on this system (readOnly)");
      }
      return textResult(out.join("\n"));
    } catch (err) {
      return errorResult(err);
    }
  },
};
