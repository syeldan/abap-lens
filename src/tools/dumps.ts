import { z } from "zod";
import { columns, formatOption, objectName, runOperation } from "./run.js";
import type { ToolDef } from "./types.js";

const isoDate = z.string().regex(/^\d{4}-?\d{2}-?\d{2}$/, "YYYY-MM-DD");

interface ListData {
  from_date: string;
  to_date: string;
  all_clients: boolean;
  total: number;
  dumps: {
    date: string;
    time: string;
    user: string;
    client: string;
    error_id: string;
    exception: string;
    program: string;
    include: string;
    line: number;
    host: string;
    dump_key: string;
  }[];
}

const listSchema = {
  from_date: isoDate.describe("First day, YYYY-MM-DD"),
  to_date: isoDate.optional().describe("Last day (default: from_date)"),
  user: z.string().regex(/^[A-Za-z0-9_.@-]{1,12}$/).optional(),
  program: objectName.optional().describe("Program or include where the dump occurred"),
  max: z.number().int().min(1).max(5000).optional().describe("Max dumps (server default 100)"),
  format: formatOption,
};

export const dumpsListTool: ToolDef<typeof listSchema> = {
  name: "sap_list_dumps",
  title: "List runtime errors (ST22)",
  description:
    "Lists ABAP runtime errors (ST22) for a date range: time, user, error id, program/include/line and " +
    "the dump_key for sap_dump_detail. Same authorization as ST22. Does not show variable values.",
  actvt: "03",
  inputSchema: listSchema,
  run: (a, ctx) =>
    runOperation<ListData>(ctx, "dumps.list", a, a.format, (d) => {
      const range = d.from_date === d.to_date ? d.from_date : `${d.from_date}..${d.to_date}`;
      const head = `${d.total} dump(s) ${range}${d.all_clients ? " · all clients" : ""}${
        d.dumps.length < d.total ? ` · showing ${d.dumps.length}` : ""
      }`;
      const rows = d.dumps.map((x) => [
        `${x.date} ${x.time}`,
        x.user,
        x.client,
        x.error_id,
        `${x.include || x.program}:${x.line}`,
        x.dump_key,
      ]);
      return `${head}\n${columns(rows)}`;
    }),
};

interface DetailData {
  dump_key: string;
  date: string;
  time: string;
  user: string;
  client: string;
  host: string;
  error_id: string;
  exception: string;
  program: string;
  include: string;
  line: number;
  short_text: string;
  stack_depth: number;
  call_stack: {
    index: number;
    program: string;
    include: string;
    line: number;
    event_type: string;
    event: string;
    class: string;
  }[];
}

const detailSchema = {
  dump_key: z
    .string()
    .regex(/^\d{14}\|\d+\|\d{3}\|[^|]{1,12}\|[^|]{1,32}$/, "dump_key from sap_list_dumps")
    .describe("dump_key from sap_list_dumps"),
  max_stack: z.number().int().min(1).max(500).optional().describe("Call stack frames (default 50)"),
  format: formatOption,
};

export const dumpDetailTool: ToolDef<typeof detailSchema> = {
  name: "sap_dump_detail",
  title: "Runtime error detail (ST22)",
  description:
    "Shows one runtime error: error id, exception class, program/include/line, the generic short text " +
    "and the ABAP call stack. Does not return variable contents or other dump chapters.",
  actvt: "03",
  inputSchema: detailSchema,
  run: (a, ctx) =>
    runOperation<DetailData>(ctx, "dumps.detail", a, a.format, (d) => {
      const head = [
        `${d.error_id}${d.exception ? ` (${d.exception})` : ""} · ${d.date} ${d.time} · ${d.user} · client ${d.client}`,
        `at ${d.include || d.program}:${d.line}${d.include && d.include !== d.program ? ` (${d.program})` : ""}`,
      ];
      if (d.short_text) head.push(`Short text: ${d.short_text}`);
      const frames = d.call_stack.map((f) => [
        String(f.index),
        `${f.event_type} ${f.class ? `${f.class}=>` : ""}${f.event}`.trim(),
        `${f.include}:${f.line}`,
      ]);
      const more = d.call_stack.length < d.stack_depth ? `\n… ${d.stack_depth - d.call_stack.length} more frame(s)` : "";
      return `${head.join("\n")}\nCall stack (${d.stack_depth}):\n${columns(frames)}${more}`;
    }),
};
