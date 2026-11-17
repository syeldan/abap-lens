import { z } from "zod";
import { formatOption, numbered, objectName, runOperation } from "./run.js";
import type { ToolDef } from "./types.js";

interface Data {
  object_type: string;
  object_name: string;
  part: string;
  include_name: string;
  total_lines: number;
  start_line: number;
  lines: string[];
}

const inputSchema = {
  object_type: z.enum(["PROG", "INCL", "CLAS", "INTF", "FUGR", "FUNC", "DDLS"]).describe("Object type"),
  object_name: objectName,
  part: z
    .string()
    .optional()
    .describe(
      "CLAS: main (default), definition, implementation, locals_def, locals_imp, macros, testclasses. " +
        "FUGR: include name (default: main program).",
    ),
  start_line: z.number().int().min(1).optional().describe("First line (1-based) for paging"),
  max_lines: z.number().int().min(1).max(20000).optional().describe("Lines per page (server default 5000)"),
  format: formatOption,
};

export const sourceTool: ToolDef<typeof inputSchema> = {
  name: "sap_read_source",
  title: "Read ABAP source",
  description:
    "Reads the active source of a program, include, class, interface, function group/module or CDS " +
    "view, with line numbers and paging (start_line, max_lines). Read only: does not save, activate " +
    "or show inactive versions.",
  actvt: "03",
  inputSchema,
  run: (a, ctx) =>
    runOperation<Data>(ctx, "source.read", a, a.format, (d, res) => {
      const last = d.start_line + d.lines.length - 1;
      const range = d.lines.length ? `lines ${d.start_line}-${last} of ${d.total_lines}` : `0 of ${d.total_lines} lines`;
      const head = `${d.object_type} ${d.object_name}${d.part ? ` [${d.part}]` : ""} · ${d.include_name} · ${range}`;
      const more = res.truncated ? `\n… more: call again with start_line=${last + 1}` : "";
      return `${head}\n${numbered(d.lines, d.start_line)}${more}`;
    }),
};
