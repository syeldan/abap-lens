import { z } from "zod";
import { columns, formatOption, objectName, objectType, runOperation } from "./run.js";
import type { ToolDef } from "./types.js";

interface Header {
  request: string;
  parent: string;
  type: string;
  status: string;
  owner: string;
  date: string;
  time: string;
  target: string;
  text: string;
}
interface Data {
  mode: "request" | "object";
  header: Header;
  tasks: Header[];
  objects: { request: string; pgmid: string; object: string; obj_name: string; lockflag: string }[];
  open_requests: Header[];
}

const STATUS: Record<string, string> = { D: "modifiable", L: "locked", O: "release started", R: "released", N: "released (repaired)" };

const inputSchema = {
  request: z.string().regex(/^[A-Za-z0-9]{3}[Kk][0-9]{6}$/).optional().describe("Transport request, e.g. DEVK900123"),
  object_type: objectType.optional(),
  object_name: objectName.optional(),
  max: z.number().int().min(1).max(10000).optional().describe("Max object rows (server default 1000)"),
  format: formatOption,
};

function line(h: Header): string {
  return `${h.request} ${STATUS[h.status] ?? h.status} ${h.owner} ${h.date} ${h.text}${h.parent ? ` (in ${h.parent})` : ""}`;
}

export const transportTool: ToolDef<typeof inputSchema> = {
  name: "sap_transport_info",
  title: "Transport request info",
  description:
    "Either shows a transport request (header, tasks, object list) or, given object_type + object_name, " +
    "the modifiable requests that contain the object. Read only: does not create, change or release requests.",
  actvt: "03",
  inputSchema,
  run: (a, ctx) =>
    runOperation<Data>(ctx, "transport.info", a, a.format, (d) => {
      const objs = columns(d.objects.map((o) => [o.request, o.pgmid, o.object, o.obj_name, o.lockflag ? "locked" : ""]));
      if (d.mode === "request") {
        const h = d.header;
        return [
          `${line(h)} · type ${h.type}${h.target ? ` · target ${h.target}` : ""}`,
          d.tasks.length ? `Tasks:\n${d.tasks.map((t) => "  " + line(t)).join("\n")}` : "Tasks: none",
          `Objects (${d.objects.length}):\n${objs}`,
        ].join("\n");
      }
      if (!d.open_requests.length) return "No modifiable request contains this object.";
      return `Open requests (${d.open_requests.length}):\n${d.open_requests.map((r) => "  " + line(r)).join("\n")}\n\nEntries:\n${objs}`;
    }),
};
