import { z } from "zod";
import { errorResult, textResult } from "../../tools/format.js";
import type { ToolDef } from "../../tools/types.js";
import { data } from "./common.js";

interface TableData { name: string; key_fields: string[]; fields: { name: string; key: boolean }[] }

export interface JoinKeyResult {
  verdict: "FULL_KEY" | "PARTIAL_KEY" | "NO_KEY" | "UNKNOWN_FIELDS";
  inKey: string[];
  notInKey: string[];
  unknown: string[];
  missingKey: string[];
}

/** Pure: join fields vs DDIC primary key. Client field (MANDT/CLIENT) counts as covered. */
export function joinKeyCheck(t: TableData, fields: string[]): JoinKeyResult {
  const names = new Set(t.fields.map((f) => f.name.toUpperCase()));
  const key = t.key_fields.map((k) => k.toUpperCase());
  const given = [...new Set(fields.map((f) => f.toUpperCase().trim()).filter(Boolean))];
  const unknown = given.filter((f) => !names.has(f));
  const inKey = given.filter((f) => key.includes(f));
  const notInKey = given.filter((f) => names.has(f) && !key.includes(f));
  const isClient = (k: string) => k === "MANDT" || k === "CLIENT" || k === "RCLNT";
  const missingKey = key.filter((k) => !given.includes(k) && !isClient(k));
  const verdict = unknown.length ? "UNKNOWN_FIELDS" : missingKey.length === 0 ? "FULL_KEY" : inKey.filter((k) => !isClient(k)).length ? "PARTIAL_KEY" : "NO_KEY";
  return { verdict, inKey, notInKey, unknown, missingKey };
}

const inputSchema = {
  table_name: z.string().regex(/^[A-Za-z0-9_/]{1,30}$/).describe("Joined table"),
  fields: z.array(z.string().regex(/^[A-Za-z0-9_/]{1,30}$/)).min(1).max(30).describe("Fields used in the ON condition for this table"),
};

export const joinKeyTool: ToolDef<typeof inputSchema> = {
  name: "sap_join_key_check",
  title: "Join key check",
  description:
    "Given a table and the fields used in a join, reports which are part of the DDIC primary key and which key fields " +
    "are missing (partial-key joins multiply rows). Reads only the DDIC definition; does not read table contents.",
  actvt: "03",
  inputSchema,
  run: async (a, ctx) => {
    try {
      const t = await data<TableData>(ctx, "ddic.table", { object_name: a.table_name });
      const r = joinKeyCheck(t, a.fields);
      const msg = {
        FULL_KEY: "OK: the join covers the full primary key (at most one row per left row).",
        PARTIAL_KEY: "WARNING: partial key — the join can return several rows per left row.",
        NO_KEY: "WARNING: no key field used — expect row multiplication; check the join.",
        UNKNOWN_FIELDS: "ERROR: some fields do not exist in the table (check names, includes are expanded).",
      }[r.verdict];
      return textResult([
        `${t.name} · key ${t.key_fields.join(", ")} · ${r.verdict}`,
        msg,
        r.inKey.length ? `in key: ${r.inKey.join(", ")}` : "",
        r.notInKey.length ? `not in key: ${r.notInKey.join(", ")}` : "",
        r.missingKey.length ? `key fields not joined: ${r.missingKey.join(", ")}` : "",
        r.unknown.length ? `unknown: ${r.unknown.join(", ")}` : "",
      ].filter(Boolean).join("\n"));
    } catch (err) {
      return errorResult(err);
    }
  },
};
