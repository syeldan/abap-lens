/**
 * MCP prompts: reusable workflows, invoked by name from the client.
 */
import type { McpServer } from "@modelcontextprotocol/sdk/server/mcp.js";
import { z } from "zod";

const objType = z.string().describe("Object type, e.g. PROG, CLAS, FUNC, DDLS");
const objName = z.string().describe("Object name");

export interface PromptDef {
  name: string;
  title: string;
  description: string;
  args: z.ZodRawShape;
  text: (a: Record<string, string | undefined>) => string;
}

export const PROMPTS: PromptDef[] = [
  {
    name: "analyze-z-report",
    title: "Analyze a Z report",
    description: "Brief → main source → where-used → open questions; analyst language first, technical annex second",
    args: { object_type: objType.optional(), object_name: objName },
    text: (a) => `Analyze the SAP object ${a.object_type ?? "PROG"} ${a.object_name}.
1. sap_object_brief for a cheap overview (package, size, open transports).
2. Read the main source with sap_read_source (page with start_line if long); for classes use sap_object_structure first and read only relevant methods.
3. sap_where_used: who calls or uses it (keep the index note in mind).
4. Never guess table or field names: verify them with sap_table_definition. If the team configured lesson documents (abap-lens://team/...), read them first.
Answer in the user's language:
- First, in analyst language: what the report does, inputs, outputs, business rules, risks.
- Then "Open questions": what cannot be decided from the code.
- Then a technical annex: main tables, key routines with include:line references.`,
  },
  {
    name: "prepare-change",
    title: "Prepare a change",
    description: "Foreign-transport guard → impact check → paste-ready target code with anchors → transport text",
    args: {
      object_type: objType,
      object_name: objName,
      change: z.string().describe("What should change (business wording)"),
      module: z.string().optional().describe("Module for the transport text, e.g. PP"),
    },
    text: (a) => `Prepare this change in the development system: ${a.change}
Object: ${a.object_type} ${a.object_name}
1. sap_foreign_transport_guard — if FOREIGN, stop and report the owner/request; do not continue.
2. sap_impact_check — where-used, open transports, versions, syntax and ATC baseline.
3. For every NEW object you propose (if sap_naming_check is available): check the name against its package (existing objects keep their names).
   Read the affected source (sap_read_source / sap_object_structure). Verify every table/field with sap_table_definition and every join with sap_join_key_check; CDS: sap_cds_compat_check.
4. Produce the target code as paste-ready source with anchors (the exact existing lines before/after the change, include name and line numbers). Do not write to SAP.
5. If sap_transport_text is available: use it with module ${a.module ?? "<module>"} and a short description; show the text and confirm it is VALID.
6. List the test steps for the quality system. The user releases and imports.`,
  },
  {
    name: "review-cds",
    title: "Review a CDS view",
    description: "ddic.cds → release compatibility → join key check for every join → findings",
    args: { ddl_name: z.string().describe("DDL source name") },
    text: (a) => `Review the CDS view ${a.ddl_name}.
1. sap_cds_source to read it.
2. sap_cds_compat_check with ddl_name ${a.ddl_name}.
3. For every join / association: sap_join_key_check with the joined table and the fields of its ON condition. Partial keys must be justified (aggregation, filter) or fixed.
4. Check: no lpad()/functions on join keys (index use), no renaming of elements that consumers already use.
Report findings as a list: severity, line, problem, suggested fix.`,
  },
  {
    name: "dump-triage",
    title: "Dump triage",
    description: "dumps.list → group by error id / program → details for the top items → link to source lines",
    args: {
      from_date: z.string().describe("YYYY-MM-DD"),
      to_date: z.string().optional().describe("YYYY-MM-DD, default from_date"),
    },
    text: (a) => `Triage short dumps from ${a.from_date} to ${a.to_date ?? a.from_date}.
1. sap_list_dumps for the range.
2. Group by error id + program; count and list users.
3. For the top 3 groups: sap_dump_detail, then sap_read_source around the failing include:line.
4. For each group: likely cause, whether it is a Z-code bug or data/customizing, and a suggested fix. Note dumps in SAP standard separately.`,
  },
];

export function registerPrompts(server: McpServer): string[] {
  for (const p of PROMPTS) {
    server.registerPrompt(p.name, { title: p.title, description: p.description, argsSchema: p.args }, (args: Record<string, unknown>) => ({
      messages: [{ role: "user" as const, content: { type: "text" as const, text: p.text(args as Record<string, string | undefined>) } }],
    }));
  }
  return PROMPTS.map((p) => p.name);
}
