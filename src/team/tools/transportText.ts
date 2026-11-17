import { z } from "zod";
import { textResult } from "../../tools/format.js";
import type { ToolDef } from "../../tools/types.js";
import { loadConventions } from "../resources.js";
import { buildTransportText, validateTransportText } from "../transportText.js";

const inputSchema = {
  text: z.string().max(200).optional().describe("Validate this existing text instead of building one"),
  module: z.string().max(4).optional().describe("Module, e.g. PP, SD, MM, BC (list: abap-lens://conventions)"),
  description: z.string().max(200).optional().describe("Short description; shortened to fit 60 characters"),
  date: z.string().regex(/^\d{4}-\d{2}-\d{2}$/).optional().describe("YYYY-MM-DD, default today"),
  initials: z.string().max(3).optional().describe("Developer initials, default from conventions"),
  nn: z.string().max(2).optional().describe("Running number of the change topic, default 01"),
};

export const transportTextTool: ToolDef<typeof inputSchema> = {
  name: "sap_transport_text",
  title: "Transport text (build / validate)",
  description:
    "Builds or validates a transport text in the team convention (abap-lens://conventions, e.g. `MOD | DESCRIPTION | YYMMDD | xx | NN`) " +
    "(max 60 characters, E07T limit). No SAP call; does not create or change transport requests.",
  actvt: "03",
  requiresConventions: true,
  inputSchema,
  run: async (a, ctx) => {
    const conv = loadConventions(ctx.team);
    if (a.text !== undefined) {
      const issues = validateTransportText(a.text, conv);
      const head = issues.some((i) => i.severity === "error") ? "INVALID" : issues.length ? "VALID (warnings)" : "VALID";
      return textResult([`${head} · ${a.text.length}/${conv.transport_text.max_length} · ${a.text}`,
        ...issues.map((i) => `${i.severity}: ${i.message}`)].join("\n"));
    }
    if (!a.module || !a.description) return textResult("ERROR BAD_INPUT: give either text, or module + description");
    const r = buildTransportText({ module: a.module, description: a.description, date: a.date, initials: a.initials, nn: a.nn }, conv);
    const bad = r.issues.some((i) => i.severity === "error");
    return textResult([`${bad ? "INVALID" : "OK"} · ${r.text.length}/${conv.transport_text.max_length}`, r.text,
      ...r.issues.map((i) => `${i.severity}: ${i.message}`)].join("\n"));
  },
};
