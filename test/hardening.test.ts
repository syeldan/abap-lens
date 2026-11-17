import { describe, expect, it, vi } from "vitest";
import { PROFILE_DEFAULTS, TEAM } from "./fixtures.js";
import { z } from "zod";
import { ZdevapiClient, ZdevapiError } from "../src/client.js";
import type { Profile } from "../src/config.js";
import { ALL_TOOLS, toolsForProfile } from "../src/tools/index.js";
import { sourceTool } from "../src/tools/source.js";
import { transportTool } from "../src/tools/transport.js";

const dev: Profile = {
  name: "dev",
  baseUrl: "https://sap.example.invalid",
  client: "100",
  user: "U",
  password: "s3cret",
  allowExecute: true, ...PROFILE_DEFAULTS,
};

function mockClient(data: unknown, truncated = false) {
  const client = new ZdevapiClient(dev, { fetchImpl: vi.fn() as unknown as typeof fetch });
  const call = vi.spyOn(client, "call").mockImplementation(async (operation) => ({
    ok: true as const,
    operation,
    system: "DEV",
    data: data as never,
    truncated,
    meta: { duration_ms: 1, server_request_id: "abc" },
  }));
  return { ctx: { client, profile: dev, team: TEAM }, call };
}

describe("tool contract (spec §7.3, §7.4)", () => {
  it("has unique sap_* names and a description that says what the tool does not do", () => {
    const names = ALL_TOOLS.map((t) => t.name);
    expect(new Set(names).size).toBe(names.length);
    for (const t of ALL_TOOLS) {
      expect(t.name).toMatch(/^sap_[a-z_]+$/);
      expect(t.description, t.name).toMatch(/\bnot\b|\bonly\b/i);
    }
  });

  it("execute (16) tools are exactly syntax check, ATC and ABAP Unit, and none of them exist on prd", () => {
    const exec = ALL_TOOLS.filter((t) => t.actvt === "16").map((t) => t.name).sort();
    expect(exec).toEqual(["sap_run_atc", "sap_run_unit_tests", "sap_syntax_check"]);
    const prd = { ...dev, name: "prd" as const, allowExecute: false };
    const client = new ZdevapiClient(prd, { fetchImpl: vi.fn() as unknown as typeof fetch });
    const onPrd = toolsForProfile({ client, profile: prd, team: TEAM }).map((t) => t.name);
    for (const n of exec) expect(onPrd).not.toContain(n);
    expect(onPrd.length).toBe(ALL_TOOLS.length - exec.length);
  });

  it.each(["ZCL'X", "Z X", "Z;DROP", "A".repeat(41), ""])("every tool with object_name rejects %j", (bad) => {
    for (const t of ALL_TOOLS) {
      if (!("object_name" in t.inputSchema)) continue;
      const schema = z.object(t.inputSchema);
      const res = schema.safeParse({ object_type: "PROG", object_name: bad });
      expect(res.success, `${t.name} accepted ${JSON.stringify(bad)}`).toBe(false);
    }
  });

  it("rejects unknown object types and invalid transport numbers", () => {
    const src = z.object(sourceTool.inputSchema);
    expect(src.safeParse({ object_type: "TRAN", object_name: "SE38" }).success).toBe(false);
    const tr = z.object(transportTool.inputSchema);
    expect(tr.safeParse({ request: "DEVK983310" }).success).toBe(true);
    expect(tr.safeParse({ request: "DEVK98331; rm" }).success).toBe(false);
  });
});

describe("runOperation output paths", () => {
  const trData = {
    mode: "request",
    header: { request: "DEVK983310", parent: "", type: "K", status: "D", owner: "DEVUSER", date: "2026-11-16", time: "09:00:00", target: "QAS", text: "BC | ZDEVAPI" },
    tasks: [{ request: "DEVK983311", parent: "DEVK983310", type: "S", status: "D", owner: "DEVUSER", date: "2026-11-16", time: "09:00:00", target: "", text: "BC | ZDEVAPI" }],
    objects: [{ request: "DEVK983311", pgmid: "R3TR", object: "CLAS", obj_name: "ZCL_DEVAPI_OP_ATC", lockflag: "X" }],
    open_requests: [],
  };

  it("renders a request with tasks and objects", async () => {
    const { ctx, call } = mockClient(trData);
    const text = (await transportTool.run({ request: "DEVK983310" }, ctx)).content[0]!.text;
    expect(call).toHaveBeenCalledWith("transport.info", { request: "DEVK983310" });
    expect(text).toBe(
      [
        "DEVK983310 modifiable DEVUSER 2026-11-16 BC | ZDEVAPI · type K · target QAS",
        "Tasks:\n  DEVK983311 modifiable DEVUSER 2026-11-16 BC | ZDEVAPI (in DEVK983310)",
        "Objects (1):\nDEVK983311  R3TR  CLAS  ZCL_DEVAPI_OP_ATC  locked",
      ].join("\n"),
    );
  });

  it("format json returns the whole envelope and never sends format to SAP", async () => {
    const { ctx, call } = mockClient(trData);
    const res = await transportTool.run({ request: "DEVK983310", format: "json" }, ctx);
    expect(call.mock.calls[0]?.[1]).toEqual({ request: "DEVK983310" });
    const parsed = JSON.parse(res.content[0]!.text);
    expect(parsed).toMatchObject({ ok: true, operation: "transport.info", data: { mode: "request" } });
  });

  it("adds a truncation hint when the server truncated", async () => {
    const { ctx } = mockClient({ ...trData, objects: [] }, true);
    const text = (await transportTool.run({ request: "DEVK983310" }, ctx)).content[0]!.text;
    expect(text).toMatch(/\(truncated — narrow the request\)$/);
  });

  it("turns a server error into one ERROR line with log ids and no credentials", async () => {
    const client = new ZdevapiClient(dev, { fetchImpl: vi.fn() as unknown as typeof fetch });
    vi.spyOn(client, "call").mockRejectedValue(
      new ZdevapiError("NOT_AUTHORIZED", "No ZDEVAPI authorization for atc.run", 403, "req-1", "log-1"),
    );
    const res = await transportTool.run({ request: "DEVK983310" }, { client, profile: dev, team: TEAM });
    expect(res.isError).toBe(true);
    const text = res.content[0]!.text;
    expect(text).toMatch(/^ERROR NOT_AUTHORIZED: No ZDEVAPI authorization for atc\.run \[http 403/);
    expect(text).not.toContain("s3cret");
  });
});
