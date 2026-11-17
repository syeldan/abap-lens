import { z } from "zod";
import { columns, formatOption, objectName, runOperation } from "./run.js";
import type { ToolDef } from "./types.js";

interface Data {
  object_type: string;
  object_name: string;
  package: string;
  main_program: string;
  superclass: string;
  interfaces: string[];
  includes: { name: string; kind: string }[];
  methods: { name: string; include: string; kind: string; visibility: string; level: string; abstract: boolean }[];
  functions: { name: string; include: string }[];
}

const inputSchema = {
  object_type: z.enum(["CLAS", "INTF", "FUGR", "PROG"]).describe("Object type"),
  object_name: objectName,
  format: formatOption,
};

export const structureTool: ToolDef<typeof inputSchema> = {
  name: "sap_object_structure",
  title: "Object structure",
  description:
    "Lists the parts of a class (includes, methods with include names, superclass, interfaces), " +
    "interface (methods), function group (includes, function modules) or program (includes). " +
    "Does not return source code.",
  actvt: "03",
  inputSchema,
  run: (a, ctx) =>
    runOperation<Data>(ctx, "object.structure", a, a.format, (d) => {
      const out = [`${d.object_type} ${d.object_name} · package ${d.package} · main ${d.main_program}`];
      if (d.superclass) out.push(`superclass ${d.superclass}`);
      if (d.interfaces.length) out.push(`interfaces ${d.interfaces.join(", ")}`);
      if (d.methods.length) {
        out.push(`\nMethods (${d.methods.length}):`);
        out.push(
          columns(
            d.methods.map((m) => [
              m.name,
              [m.kind, m.visibility, m.level, m.abstract ? "abstract" : ""].filter(Boolean).join(" "),
              m.include,
            ]),
          ),
        );
      }
      if (d.functions.length) {
        out.push(`\nFunction modules (${d.functions.length}):`);
        out.push(columns(d.functions.map((f) => [f.name, f.include])));
      }
      out.push(`\nIncludes (${d.includes.length}):`);
      out.push(columns(d.includes.map((i) => [i.name, i.kind])));
      return out.join("\n");
    }),
};
