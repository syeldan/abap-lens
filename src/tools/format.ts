import { ZdevapiError } from "../client.js";
import type { ToolResult } from "./types.js";

export function textResult(text: string): ToolResult {
  return { content: [{ type: "text", text }] };
}

export function jsonResult(value: unknown): ToolResult {
  return textResult(JSON.stringify(value, null, 2));
}

/** One-line error for the model; ids allow lookup in ZDEVAPI_LOG. */
export function errorResult(err: unknown): ToolResult {
  if (err instanceof ZdevapiError) {
    const ids = [
      err.httpStatus ? `http ${err.httpStatus}` : "",
      err.serverRequestId ? `log ${err.serverRequestId}` : "",
      err.clientRequestId ? `req ${err.clientRequestId}` : "",
    ]
      .filter(Boolean)
      .join(", ");
    return {
      content: [{ type: "text", text: `ERROR ${err.code}: ${err.message}${ids ? ` [${ids}]` : ""}` }],
      isError: true,
    };
  }
  return {
    content: [{ type: "text", text: `ERROR INTERNAL: ${(err as Error)?.message ?? String(err)}` }],
    isError: true,
  };
}
