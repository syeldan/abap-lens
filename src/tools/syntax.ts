import { z } from "zod";
import { formatOption, objectName, runOperation } from "./run.js";
import type { ToolDef } from "./types.js";

interface Data {
  object_type: string;
  object_name: string;
  main_program: string;
  include: string;
  overridden: boolean;
  ok: boolean;
  errors: number;
  warnings: number;
  messages: {
    severity: string;
    include: string;
    line: number;
    column: number;
    keyword: string;
    number: string;
    text: string;
  }[];
}

const inputSchema = {
  object_type: z.enum(["PROG", "INCL", "CLAS", "FUNC", "FUGR"]).describe("Object type"),
  object_name: objectName,
  part: z
    .string()
    .optional()
    .describe(
      "CLAS: include to replace — locals_def, locals_imp, macros, testclasses, public_section, " +
        "protected_section, private_section. FUGR: include name.",
    ),
  method: z.string().regex(/^[A-Za-z0-9_~]{1,61}$/).optional().describe("CLAS: method whose include is replaced"),
  main_program: objectName.optional().describe("INCL: main program to check in (default: first user)"),
  source_override: z
    .array(z.string())
    .max(50000)
    .optional()
    .describe("Full new text of that include; checked in memory, never saved"),
  format: formatOption,
};

export const syntaxTool: ToolDef<typeof inputSchema> = {
  name: "sap_syntax_check",
  title: "ABAP syntax check",
  description:
    "Runs the ABAP syntax check of a program, include, class, function module or group in its main " +
    "program. With source_override the given lines replace one include in memory. Does not save, " +
    "activate or run ATC.",
  actvt: "16",
  inputSchema,
  run: (a, ctx) =>
    runOperation<Data>(ctx, "syntax.check", a, a.format, (d) => {
      const what = d.overridden ? `${d.include} (override) in ${d.main_program}` : d.main_program;
      const head = `${d.ok ? "OK" : "ERRORS"} · ${d.object_type} ${d.object_name} · ${what} · ${d.errors} error(s), ${d.warnings} warning(s)`;
      const lines = d.messages.map(
        (m) => `${m.severity} ${m.include}:${m.line}${m.column ? `:${m.column}` : ""}  ${m.text}`,
      );
      return [head, ...lines].join("\n");
    }),
};
