import { z } from "zod";
import { columns, formatOption, runOperation } from "./run.js";
import type { ToolDef } from "./types.js";

interface Field {
  position: number;
  name: string;
  key: boolean;
  data_element: string;
  domain: string;
  type: string;
  length: number;
  decimals: number;
  description: string;
  include: string;
  check_table: string;
}
interface Data {
  name: string;
  description: string;
  table_class: string;
  delivery_class: string;
  client_dependent: boolean;
  enhancement_cat: string;
  data_class: string;
  size_category: string;
  buffering: string;
  buffering_type: string;
  package: string;
  changed_by: string;
  changed_on: string;
  key_fields: string[];
  includes: { position: number; kind: string; name: string; group: string }[];
  fields: Field[];
}

const inputSchema = {
  table_name: z.string().regex(/^[A-Za-z0-9_/]{1,30}$/).describe("Table or structure name"),
  max: z.number().int().min(1).max(10000).optional().describe("Max fields (server default 2000)"),
  format: formatOption,
};

export const tableTool: ToolDef<typeof inputSchema> = {
  name: "sap_table_definition",
  title: "Table / structure definition",
  description:
    "Shows the DDIC definition of a table or structure: key fields, all fields with includes " +
    "expanded (data element, type, length), delivery class and technical settings. " +
    "Does not read table contents.",
  actvt: "03",
  inputSchema,
  run: (a, ctx) =>
    runOperation<Data>(
      ctx,
      "ddic.table",
      { object_name: a.table_name, max: a.max },
      a.format,
      (d) => {
        const head = [
          `${d.name} (${d.table_class}) ${d.description}`,
          `package ${d.package} · delivery ${d.delivery_class} · data class ${d.data_class || "-"} · size ${d.size_category || "-"}` +
            ` · buffering ${d.buffering || "-"}${d.buffering_type ? ` (${d.buffering_type})` : ""}` +
            ` · changed ${d.changed_on} ${d.changed_by}`,
          `key: ${d.key_fields.join(", ") || "(none)"}`,
        ];
        if (d.includes.length) head.push(`includes: ${d.includes.map((i) => `${i.kind} ${i.name}`).join(", ")}`);
        const rows = d.fields.map((f) => [
          f.key ? "K" : " ",
          f.name,
          f.data_element || "-",
          `${f.type}(${f.length}${f.decimals ? `,${f.decimals}` : ""})`,
          f.include && f.include !== d.name ? `[${f.include}]` : "",
          f.description,
        ]);
        return `${head.join("\n")}\n\nFields (${d.fields.length}):\n${columns(rows)}`;
      },
    ),
};
