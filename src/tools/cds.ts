import { z } from "zod";
import { formatOption, numbered, runOperation } from "./run.js";
import type { ToolDef } from "./types.js";

interface Data {
  ddl_name: string;
  sql_view: string;
  state: string;
  source_of: string;
  package: string;
  changed_by: string;
  changed_on: string;
  total_lines: number;
  start_line: number;
  lines: string[];
}

const inputSchema = {
  ddl_name: z.string().regex(/^[A-Za-z0-9_/]{1,40}$/).describe("DDL source name (DDLS)"),
  start_line: z.number().int().min(1).optional(),
  max_lines: z.number().int().min(1).max(20000).optional(),
  format: formatOption,
};

export const cdsTool: ToolDef<typeof inputSchema> = {
  name: "sap_cds_source",
  title: "CDS view source",
  description:
    "Reads a CDS DDL source with its SQL view name and activation state (active / inactive changes). " +
    "Does not preview data or read the underlying tables.",
  actvt: "03",
  inputSchema,
  run: (a, ctx) =>
    runOperation<Data>(
      ctx,
      "ddic.cds",
      { object_name: a.ddl_name, start_line: a.start_line, max_lines: a.max_lines },
      a.format,
      (d, res) => {
        const last = d.start_line + d.lines.length - 1;
        const head =
          `DDLS ${d.ddl_name} · SQL view ${d.sql_view || "-"} · ${d.state}` +
          `${d.source_of === "inactive" ? " (showing INACTIVE source)" : ""}` +
          ` · package ${d.package} · changed ${d.changed_on} ${d.changed_by} · lines ${d.start_line}-${last} of ${d.total_lines}`;
        const more = res.truncated ? `\n… more: call again with start_line=${last + 1}` : "";
        return `${head}\n${numbered(d.lines, d.start_line)}${more}`;
      },
    ),
};
