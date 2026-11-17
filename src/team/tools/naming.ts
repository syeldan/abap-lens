import { z } from "zod";
import { errorResult, textResult } from "../../tools/format.js";
import { objectName } from "../../tools/run.js";
import type { ToolDef } from "../../tools/types.js";
import { applyEnforcement, checkNaming } from "../naming.js";
import { loadConventions } from "../resources.js";
import { findObject, TYPES } from "./common.js";

const inputSchema = {
  object_name: objectName,
  object_type: z.enum(TYPES).optional().describe("Narrows the package lookup"),
  package: z.string().regex(/^[A-Za-z0-9_/]{1,30}$/).optional().describe("Package; looked up in SAP when omitted (new objects: give it)"),
};

export const namingTool: ToolDef<typeof inputSchema> = {
  name: "sap_naming_check",
  title: "Naming convention check",
  description:
    "Checks an object name against the package naming rule (rules in abap-lens://conventions, e.g. ZMM_034 → ZMM_034_*). " +
    "Only new objects are enforced; objects created before naming.enforce_from are GRANDFATHERED. " +
    "Looks up the package if not given. Read only; does not rename anything.",
  actvt: "03",
  requiresConventions: true,
  inputSchema,
  run: async (a, ctx) => {
    try {
      const hit = await findObject(ctx, a.object_name, a.object_type);
      const pkg = a.package?.toUpperCase() ?? hit?.package;
      if (!pkg) return textResult(`ERROR NOT_FOUND: ${a.object_name.toUpperCase()} not found — give package for a new object`);
      const conv = loadConventions(ctx.team);
      // existing object: its creation date decides; not in SAP yet = new → checked
      const r = applyEnforcement(checkNaming(a.object_name, pkg, conv), hit?.created_on || undefined, conv);
      return textResult(`${r.verdict.toUpperCase()} · ${r.message}${r.rule ? ` · rule ${r.rule}` : ""}`);
    } catch (err) {
      return errorResult(err);
    }
  },
};
