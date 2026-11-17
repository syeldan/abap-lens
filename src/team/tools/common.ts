import { LONG_TIMEOUT_MS } from "../../client.js";
import { errorResult } from "../../tools/format.js";
import type { ToolContext } from "../../tools/types.js";

/** Calls one operation and returns its data (throws ZdevapiError). */
export async function data<T>(ctx: ToolContext, operation: string, params: Record<string, unknown>, long = false): Promise<T> {
  const clean = Object.fromEntries(Object.entries(params).filter(([, v]) => v !== undefined && v !== ""));
  const res = long
    ? await ctx.client.call<T>(operation, clean, { timeoutMs: LONG_TIMEOUT_MS })
    : await ctx.client.call<T>(operation, clean);
  return res.data;
}

/** One section of a composite result: its text, or the one-line error. */
export async function section(title: string, fn: () => Promise<string>): Promise<string> {
  try {
    return `## ${title}\n${await fn()}`;
  } catch (err) {
    return `## ${title}\n${errorResult(err).content[0]?.text ?? "ERROR"}`;
  }
}

export interface Hit { type: string; name: string; package: string; author: string; created_on: string; changed_on: string }

/** Exact repository lookup via object.search (pattern = the name itself). */
export async function findObject(ctx: ToolContext, name: string, type?: string): Promise<Hit | undefined> {
  const d = await data<{ hits: Hit[] }>(ctx, "object.search", { pattern: name.toUpperCase(), object_type: type, max: 20 });
  return d.hits.find((h) => h.name === name.toUpperCase() && (!type || h.type === type || (type === "FUNC" && h.type === "FUGR")));
}

export interface TransportHeader { request: string; parent: string; type: string; status: string; owner: string; date: string; time: string; target: string; text: string }
export interface TransportObjectData {
  objects: { request: string; pgmid: string; object: string; obj_name: string; lockflag: string }[];
  open_requests: TransportHeader[];
}

export const TYPES = ["PROG", "INCL", "CLAS", "INTF", "FUGR", "FUNC", "DDLS", "TABL", "DTEL", "DOMA", "TTYP", "VIEW"] as const;
export const WHEREUSED_TYPES = new Set(["CLAS", "INTF", "FUNC", "PROG", "INCL", "TABL", "VIEW", "DTEL", "DOMA", "TTYP", "DDLS"]);
export const VERSION_TYPES = new Set(["PROG", "INCL", "CLAS", "INTF", "FUNC", "DDLS", "TABL", "DTEL", "DOMA", "VIEW", "TTYP"]);
export const SYNTAX_TYPES = new Set(["PROG", "INCL", "CLAS", "FUNC", "FUGR"]);
export const SOURCE_TYPES = new Set(["PROG", "INCL", "CLAS", "INTF", "FUGR", "FUNC", "DDLS"]);
export const STRUCTURE_TYPES = new Set(["CLAS", "INTF", "FUGR", "PROG"]);
