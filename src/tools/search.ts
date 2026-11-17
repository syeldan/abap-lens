import { z } from "zod";
import { columns, formatOption, objectType, runOperation } from "./run.js";
import type { ToolDef } from "./types.js";

interface Hit {
  type: string;
  name: string;
  package: string;
  author: string;
  created_on: string;
  changed_on: string;
}
interface Data {
  hits: Hit[];
  skipped_unauthorized: number;
}

const inputSchema = {
  pattern: z.string().regex(/^[A-Za-z0-9_/*]{1,40}$/).describe("Name pattern, * as wildcard, e.g. ZCL_SD*"),
  object_type: objectType.optional(),
  package: z.string().regex(/^[A-Za-z0-9_/*]{1,30}$/).optional().describe("Package, * allowed"),
  max: z.number().int().min(1).max(5000).optional().describe("Max hits (server default 500)"),
  format: formatOption,
};

export const searchTool: ToolDef<typeof inputSchema> = {
  name: "sap_search_objects",
  title: "Search repository objects",
  description:
    "Finds ABAP repository objects (programs, includes, classes, interfaces, function groups/modules, " +
    "CDS, DDIC) by name pattern in TADIR/TFDIR. Returns names and metadata only; does not read source " +
    "or table contents. Objects without S_DEVELOP display authorization are left out.",
  actvt: "03",
  inputSchema,
  run: (a, ctx) =>
    runOperation<Data>(ctx, "object.search", a, a.format, (d, res) => {
      const head =
        `${d.hits.length} hit(s)${res.truncated ? " (truncated, raise max or narrow the pattern)" : ""}` +
        (d.skipped_unauthorized ? `, ${d.skipped_unauthorized} hidden (no authorization)` : "");
      return [head, columns(d.hits.map((h) => [h.type, h.name, h.package, h.author, h.changed_on]))]
        .filter(Boolean)
        .join("\n");
    }),
};
