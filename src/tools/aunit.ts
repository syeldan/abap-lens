import { z } from "zod";
import { LONG_TIMEOUT_MS } from "../client.js";
import { formatOption, objectName, runOperation } from "./run.js";
import type { ToolDef } from "./types.js";

interface Alert {
  kind: string;
  level: string;
  message: string;
  details: string[];
  stack: string[];
}

interface Data {
  object_type: string;
  object_name: string;
  summary: { classes: number; methods: number; passed: number; failed: number; warnings: number; ok: boolean };
  alerts: Alert[];
  classes: {
    program: string;
    name: string;
    status: string;
    alerts: Alert[];
    methods: { name: string; status: string; duration_ms: number; message: string; alerts: Alert[] }[];
  }[];
}

const inputSchema = {
  object_type: z.enum(["CLAS", "PROG", "FUGR", "FUNC"]).describe("Object whose local test classes run"),
  object_name: objectName,
  format: formatOption,
};

function alertLines(alerts: Alert[], indent: string): string[] {
  const out: string[] = [];
  for (const a of alerts) {
    out.push(`${indent}${a.kind}/${a.level}: ${a.message}`);
    for (const d of a.details) out.push(`${indent}  ${d}`);
    if (a.stack.length) out.push(`${indent}  at ${a.stack[0]}`);
  }
  return out;
}

export const aunitTool: ToolDef<typeof inputSchema> = {
  name: "sap_run_unit_tests",
  title: "ABAP Unit run",
  description:
    "Runs the ABAP Unit test classes of one class, program or function group and reports each test " +
    "method (passed/failed/warning) with the failure text. Does not measure coverage, run foreign " +
    "(assigned) tests or whole packages.",
  actvt: "16",
  inputSchema,
  run: (a, ctx) =>
    runOperation<Data>(
      ctx,
      "aunit.run",
      a,
      a.format,
      (d) => {
        const s = d.summary;
        const head =
          `${s.ok ? "OK" : "FAILED"} · ${d.object_type} ${d.object_name} · ${s.classes} class(es), ` +
          `${s.methods} method(s): ${s.passed} passed, ${s.failed} failed, ${s.warnings} warning(s)`;
        const lines = [head, ...alertLines(d.alerts, "  ")];
        for (const c of d.classes) {
          lines.push(`${c.status.toUpperCase()} ${c.name}`);
          lines.push(...alertLines(c.alerts, "    "));
          for (const m of c.methods) {
            lines.push(`  ${m.status === "passed" ? "ok  " : m.status === "failed" ? "FAIL" : "warn"} ${m.name}`);
            if (m.status !== "passed") lines.push(...alertLines(m.alerts, "      "));
          }
        }
        return lines.join("\n");
      },
      { timeoutMs: LONG_TIMEOUT_MS },
    ),
};
