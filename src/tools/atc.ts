import { z } from "zod";
import { LONG_TIMEOUT_MS } from "../client.js";
import { formatOption, objectName, runOperation } from "./run.js";
import type { ToolDef } from "./types.js";

interface Data {
  object_type: string;
  object_name: string;
  check_variant: string;
  result_id: string;
  summary: { total: number; priority_1: number; priority_2: number; priority_3: number; exempted: number };
  findings: {
    priority: number;
    check: string;
    check_title: string;
    code: string;
    message: string;
    object_type: string;
    object_name: string;
    include: string;
    line: number;
    column: number;
  }[];
}

const inputSchema = {
  object_type: z
    .enum(["PROG", "INCL", "CLAS", "INTF", "FUGR", "FUNC", "DDLS", "TABL", "DTEL", "DOMA", "TTYP", "VIEW"])
    .describe("Repository object type (FUNC is checked as its function group)"),
  object_name: objectName,
  check_variant: z
    .string()
    .regex(/^[A-Za-z0-9_/]{1,30}$/)
    .optional()
    .describe("ATC/Code Inspector check variant; default: the system default from ATC customizing"),
  max: z.number().int().min(1).max(5000).optional().describe("Max findings returned (default 500)"),
  format: formatOption,
};

export const atcTool: ToolDef<typeof inputSchema> = {
  name: "sap_run_atc",
  title: "ATC check",
  description:
    "Runs the ABAP Test Cockpit on one object and lists the findings (priority, check, message, " +
    "include:line). Exempted findings are only counted. Does not fix code, create exemptions or check " +
    "whole packages/transports.",
  actvt: "16",
  inputSchema,
  run: (a, ctx) =>
    runOperation<Data>(
      ctx,
      "atc.run",
      a,
      a.format,
      (d) => {
        const s = d.summary;
        const variant = d.check_variant || "default variant";
        const head =
          `ATC · ${d.object_type} ${d.object_name} · ${variant} · ${s.total} finding(s): ` +
          `P1 ${s.priority_1}, P2 ${s.priority_2}, P3 ${s.priority_3}` +
          (s.exempted ? ` · ${s.exempted} exempted` : "");
        const lines = d.findings.map((f) => {
          const where = f.include ? `${f.include}:${f.line}` : `${f.object_type} ${f.object_name}`;
          return `P${f.priority} ${where}  ${f.message}  [${f.check_title || f.check} ${f.code}]`;
        });
        return [head, ...lines].join("\n");
      },
      { timeoutMs: LONG_TIMEOUT_MS },
    ),
};
