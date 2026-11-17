import { z } from "zod";
import { textResult } from "../../tools/format.js";
import { objectName } from "../../tools/run.js";
import type { ToolDef } from "../../tools/types.js";
import { guardVerdict } from "./guard.js";
import { data, findObject, section, SOURCE_TYPES, STRUCTURE_TYPES, TYPES, type TransportObjectData, VERSION_TYPES } from "./common.js";

interface Structure {
  package: string; main_program: string; superclass: string; interfaces: string[];
  includes: { name: string; kind: string }[];
  methods: { name: string; visibility: string; level: string }[];
  functions: { name: string }[];
}

const inputSchema = {
  object_type: z.enum(TYPES).describe("Repository object type"),
  object_name: objectName,
};

export const briefTool: ToolDef<typeof inputSchema> = {
  name: "sap_object_brief",
  title: "Object brief",
  description:
    "Compact one-screen summary to start an analysis cheaply: package, author, last change, structure counts, " +
    "open transports, size in lines, latest version. Does not return source code.",
  actvt: "03",
  inputSchema,
  run: async (a, ctx) => {
    const type = a.object_type;
    const name = a.object_name.toUpperCase();
    const parts = await Promise.all([
      section("Object", async () => {
        const h = await findObject(ctx, name, type);
        if (!h) return "not found in the repository (TADIR)";
        return `${h.type} ${h.name} · package ${h.package} · author ${h.author} · created ${h.created_on} · changed ${h.changed_on}`;
      }),
      section("Structure", async () => {
        if (!STRUCTURE_TYPES.has(type)) return `not available for ${type}`;
        const s = await data<Structure>(ctx, "object.structure", { object_type: type, object_name: name });
        const bits = [
          s.main_program && `main ${s.main_program}`,
          s.superclass && `superclass ${s.superclass}`,
          s.interfaces.length && `interfaces ${s.interfaces.join(", ")}`,
          s.includes.length && `${s.includes.length} include(s)`,
          s.methods.length && `${s.methods.length} method(s) (${s.methods.filter((m) => m.visibility === "public" || m.visibility === "PUBLIC").length} public)`,
          s.functions.length && `${s.functions.length} function module(s): ${s.functions.slice(0, 10).map((f) => f.name).join(", ")}${s.functions.length > 10 ? ", …" : ""}`,
        ].filter(Boolean);
        return bits.join(" · ") || "no parts";
      }),
      section("Size", async () => {
        if (!SOURCE_TYPES.has(type)) return `not available for ${type}`;
        const op = type === "DDLS" ? "ddic.cds" : "source.read";
        const params = type === "DDLS" ? { ddl_name: name, max_lines: 1 } : { object_type: type, object_name: name, max_lines: 1 };
        const s = await data<{ total_lines: number }>(ctx, op, params);
        return `${s.total_lines} line(s) in the main source`;
      }),
      section("Open transports", async () => {
        const d = await data<TransportObjectData>(ctx, "transport.info", { object_type: type, object_name: name });
        return guardVerdict(d, ctx.profile.user).lines.join("\n");
      }),
      section("Latest version", async () => {
        if (!VERSION_TYPES.has(type)) return `not available for ${type}`;
        const v = await data<{ versions: { version_no: string; current: boolean; request: string; author: string; date: string; time: string }[] }>(
          ctx, "object.versions", { object_type: type, object_name: name, max: 50 });
        const last = [...v.versions].sort((x, y) => `${y.date}${y.time}`.localeCompare(`${x.date}${x.time}`))[0];
        return last ? `${last.date} ${last.time} · ${last.request || "(no request)"} · ${last.author} · ${v.versions.length} version(s)` : "no versions";
      }),
    ]);
    return textResult([`# Brief · ${type} ${name} · ${ctx.profile.name.toUpperCase()}`, ...parts].join("\n\n"));
  },
};
