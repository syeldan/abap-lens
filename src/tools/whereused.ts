import { z } from "zod";
import { columns, formatOption, objectName, runOperation } from "./run.js";
import type { ToolDef } from "./types.js";

interface Data {
  object_type: string;
  object_name: string;
  hits: {
    using_type: string;
    using_name: string;
    part: string;
    include: string;
    main_program: string;
    package: string;
  }[];
  index_rows: number;
  hidden_unauthorized: number;
  index_note: string;
}

const inputSchema = {
  object_type: z
    .enum(["CLAS", "INTF", "FUNC", "PROG", "INCL", "TABL", "VIEW", "DTEL", "DOMA", "TTYP", "DDLS"])
    .describe("Object type (FUGR: use FUNC)"),
  object_name: objectName,
  max: z.number().int().min(1).max(5000).optional().describe("Max hits (server default 200)"),
  format: formatOption,
};

export const whereusedTool: ToolDef<typeof inputSchema> = {
  name: "sap_where_used",
  title: "Where-used list",
  description:
    "Lists the programs, classes (with method), function modules and DDIC objects that use an object, " +
    "from the where-used index. Does not read sources; dynamic calls and unindexed code are not found " +
    "(see the index note).",
  actvt: "03",
  inputSchema,
  run: (a, ctx) =>
    runOperation<Data>(ctx, "whereused", a, a.format, (d) => {
      const head = `${d.object_type} ${d.object_name} · ${d.hits.length} hit(s)`;
      const hidden = d.hidden_unauthorized ? ` · ${d.hidden_unauthorized} hidden (no display authorization)` : "";
      const rows = d.hits.map((h) => [
        h.using_type,
        h.using_name,
        h.part,
        h.include === h.using_name ? "" : h.include,
        h.main_program ? `main ${h.main_program}` : "",
        h.package,
      ]);
      return `${head}${hidden}\n${columns(rows)}\nNote: ${d.index_note}`;
    }),
};
