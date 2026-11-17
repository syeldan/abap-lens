import { z } from "zod";
import { columns, formatOption, objectName, runOperation } from "./run.js";
import type { ToolDef } from "./types.js";

interface Data {
  object_type: string;
  object_name: string;
  versions: {
    version_type: string;
    part: string;
    version_no: string;
    current: boolean;
    request: string;
    author: string;
    date: string;
    time: string;
  }[];
}

const inputSchema = {
  object_type: z
    .enum(["PROG", "INCL", "CLAS", "INTF", "FUNC", "DDLS", "TABL", "DTEL", "DOMA", "VIEW", "TTYP"])
    .describe("Object type (FUGR: use FUNC or INCL)"),
  object_name: objectName,
  max: z.number().int().min(1).max(5000).optional(),
  format: formatOption,
};

export const versionsTool: ToolDef<typeof inputSchema> = {
  name: "sap_object_versions",
  title: "Object version history",
  description:
    "Lists the version history (VRSD) of an object: version number, request, author, date; for classes " +
    "per section/method. Does not return or compare version contents.",
  actvt: "03",
  inputSchema,
  run: (a, ctx) =>
    runOperation<Data>(ctx, "object.versions", a, a.format, (d) => {
      if (!d.versions.length) return `${d.object_type} ${d.object_name}: no versions`;
      const rows = d.versions.map((v) => [
        v.date,
        v.time,
        v.current ? "current" : v.version_no,
        v.request,
        v.author,
        v.version_type,
        v.part,
      ]);
      return `${d.object_type} ${d.object_name} · ${d.versions.length} version(s)\n${columns(rows)}`;
    }),
};
