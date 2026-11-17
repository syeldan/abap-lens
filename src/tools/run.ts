import { z } from "zod";
import type { CallOptions, OperationSuccess } from "../client.js";
import { errorResult, jsonResult, textResult } from "./format.js";
import type { ToolContext, ToolResult } from "./types.js";

/** Shared `format` option (compact text by default, JSON behind an option). */
export const formatOption = z
  .enum(["text", "json"])
  .optional()
  .describe("text (default, compact) or json (full structured response)");

/** Object types accepted by the service (service allow-list). */
export const objectType = z
  .enum(["PROG", "INCL", "CLAS", "INTF", "FUGR", "FUNC", "DDLS", "TABL", "DTEL", "DOMA", "TTYP", "VIEW"])
  .describe("Repository object type");

/** Repository name as the service validates it (the service upper-cases it). */
export const objectName = z
  .string()
  .regex(/^[A-Za-z0-9_/]{1,40}$/, "allowed: A-Z 0-9 _ /, max 40")
  .describe("Object name, e.g. ZCL_FOO");

/**
 * Calls one ZDEVAPI operation and renders it.
 * Errors become the one-line ERROR text; json format returns the whole envelope.
 */
export async function runOperation<T>(
  ctx: ToolContext,
  operation: string,
  params: Record<string, unknown>,
  format: "text" | "json" | undefined,
  render: (data: T, res: OperationSuccess<T>) => string,
  options?: CallOptions,
): Promise<ToolResult> {
  try {
    const res = options
      ? await ctx.client.call<T>(operation, dropUndefined(params), options)
      : await ctx.client.call<T>(operation, dropUndefined(params));
    if (format === "json") return jsonResult(res);
    let text = render(res.data, res);
    if (res.truncated && !/truncated|more:/i.test(text)) text += "\n(truncated — narrow the request)";
    return textResult(text);
  } catch (err) {
    return errorResult(err);
  }
}

function dropUndefined(params: Record<string, unknown>): Record<string, unknown> {
  // "format" is a client-side option, never sent to SAP
  return Object.fromEntries(
    Object.entries(params).filter(([k, v]) => k !== "format" && v !== undefined && v !== ""),
  );
}

/** Source lines with right-aligned line numbers. */
export function numbered(lines: string[], startLine: number): string {
  const width = String(startLine + lines.length - 1).length;
  return lines.map((l, i) => `${String(startLine + i).padStart(width, " ")}  ${l}`).join("\n");
}

/** Simple aligned columns (no wrapping). */
export function columns(rows: string[][]): string {
  if (rows.length === 0) return "";
  const widths: number[] = [];
  for (const r of rows) r.forEach((c, i) => (widths[i] = Math.max(widths[i] ?? 0, c.length)));
  return rows
    .map((r) => r.map((c, i) => (i === r.length - 1 ? c : c.padEnd(widths[i] ?? 0))).join("  ").trimEnd())
    .join("\n");
}
