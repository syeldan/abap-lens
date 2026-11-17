/**
 * sap_cds_compat_check core (pure): DDL text vs abap-lens://cds-rules.
 */
import type { CdsLimits } from "./resources.js";

export interface CdsFinding {
  id: string;
  severity: "error" | "warning";
  line: number;
  message: string;
  snippet: string;
}

/** Replaces comments with spaces, keeping line numbers and string literals. */
export function stripComments(ddl: string): string {
  let out = "";
  let i = 0;
  while (i < ddl.length) {
    const c = ddl[i]!;
    const n = ddl[i + 1];
    if (c === "'") {
      const end = ddl.indexOf("'", i + 1);
      const stop = end < 0 ? ddl.length : end + 1;
      out += ddl.slice(i, stop);
      i = stop;
    } else if (c === "/" && n === "*") {
      const end = ddl.indexOf("*/", i + 2);
      const stop = end < 0 ? ddl.length : end + 2;
      out += ddl.slice(i, stop).replace(/[^\n]/g, " ");
      i = stop;
    } else if ((c === "/" && n === "/") || (c === "-" && n === "-")) {
      const end = ddl.indexOf("\n", i);
      const stop = end < 0 ? ddl.length : end;
      out += " ".repeat(stop - i);
      i = stop;
    } else {
      out += c;
      i++;
    }
  }
  return out;
}

function lineOf(text: string, index: number): number {
  let line = 1;
  for (let i = 0; i < index; i++) if (text.charCodeAt(i) === 10) line++;
  return line;
}

export function checkCdsCompat(ddl: string, limits: CdsLimits): CdsFinding[] {
  const clean = stripComments(ddl);
  const lines = ddl.split("\n");
  const findings: CdsFinding[] = [];
  for (const rule of limits.rules) {
    const re = new RegExp(rule.pattern, "gi");
    for (const m of clean.matchAll(re)) {
      const line = lineOf(clean, m.index ?? 0);
      findings.push({ id: rule.id, severity: rule.severity, line, message: rule.message, snippet: (lines[line - 1] ?? "").trim() });
    }
  }
  for (const req of limits.required) {
    const when = new RegExp(req.when, "i").exec(clean);
    if (when && !new RegExp(req.pattern, "i").test(clean)) {
      const line = lineOf(clean, when.index);
      findings.push({ id: req.id, severity: req.severity, line, message: req.message, snippet: (lines[line - 1] ?? "").trim() });
    }
  }
  return findings.sort((a, b) => a.line - b.line || a.id.localeCompare(b.id));
}
