import { describe, expect, it, vi } from "vitest";
import { PROFILE_DEFAULTS, TEAM } from "./fixtures.js";
import { ZdevapiClient } from "../src/client.js";
import type { Profile } from "../src/config.js";
import { PROMPTS } from "../src/team/prompts.js";
import { guardTool, guardVerdict } from "../src/team/tools/guard.js";
import { impactTool } from "../src/team/tools/impact.js";
import { joinKeyCheck, joinKeyTool } from "../src/team/tools/joinKey.js";
import { namingTool } from "../src/team/tools/naming.js";
import { transportTextTool } from "../src/team/tools/transportText.js";
import { ALL_TOOLS, toolsForProfile } from "../src/tools/index.js";

const dev: Profile = { name: "dev", baseUrl: "https://sap.example.invalid", client: "100", user: "DEVUSER", password: "P", allowExecute: true, ...PROFILE_DEFAULTS };
const prd: Profile = { ...dev, name: "prd", allowExecute: false };

function ctxWith(byOp: Record<string, unknown>, profile: Profile = dev) {
  const client = new ZdevapiClient(profile, { fetchImpl: vi.fn() as unknown as typeof fetch });
  const call = vi.spyOn(client, "call").mockImplementation(async (operation) => {
    if (!(operation in byOp)) throw new Error(`unexpected ${operation}`);
    return { ok: true as const, operation, system: "DEV", data: byOp[operation] as never, truncated: false, meta: { duration_ms: 1, server_request_id: "x" } };
  });
  return { ctx: { client, profile, team: TEAM }, call };
}

const hdr = (request: string, owner: string, parent = "") => ({ request, parent, type: "S", status: "D", owner, date: "2026-07-08", time: "16:33:25", target: "", text: "PM: SAT tetikleme" });
const text = (r: { content: { text: string }[] }) => r.content[0]?.text ?? "";

describe("foreign transport guard", () => {
  it("FOREIGN when another developer holds it (real case ZXCO1U19 / D_AKS4)", () => {
    const v = guardVerdict({ objects: [], open_requests: [hdr("DEVK970461", "D_AKS4", "DEVK970460")] }, "DEVUSER");
    expect(v.verdict).toBe("FOREIGN");
    expect(v.lines[1]).toBe("  DEVK970461 (in DEVK970460) · D_AKS4 · 2026-07-08 · PM: SAT tetikleme");
  });
  it("OWN when only the current user holds it (case-insensitive)", () => {
    expect(guardVerdict({ objects: [], open_requests: [hdr("DEVK1", "devuser")] }, "DEVUSER").verdict).toBe("OWN");
  });
  it("OK when no open request", () => {
    expect(guardVerdict({ objects: [], open_requests: [] }, "DEVUSER").verdict).toBe("OK");
  });
  it("tool calls transport.info in object mode", async () => {
    const { ctx, call } = ctxWith({ "transport.info": { objects: [], open_requests: [] } });
    const r = await guardTool.run({ object_type: "PROG", object_name: "zfoo" }, ctx);
    expect(call).toHaveBeenCalledWith("transport.info", { object_type: "PROG", object_name: "zfoo" });
    expect(text(r)).toMatch(/^PROG ZFOO · OK/);
  });
});

describe("join key check", () => {
  const vbap = { name: "VBAP", key_fields: ["MANDT", "VBELN", "POSNR"], fields: ["MANDT", "VBELN", "POSNR", "MATNR"].map((name) => ({ name, key: true })) };
  it.each([
    [["vbeln", "posnr"], "FULL_KEY"],
    [["VBELN"], "PARTIAL_KEY"],
    [["MATNR"], "NO_KEY"],
    [["VBELN", "XYZ"], "UNKNOWN_FIELDS"],
  ])("%j → %s", (fields, verdict) => {
    expect(joinKeyCheck(vbap, fields as string[]).verdict).toBe(verdict);
  });
  it("tool reports missing key fields", async () => {
    const { ctx, call } = ctxWith({ "ddic.table": vbap });
    const r = await joinKeyTool.run({ table_name: "VBAP", fields: ["VBELN"] }, ctx);
    expect(call).toHaveBeenCalledWith("ddic.table", { object_name: "VBAP" });
    expect(text(r)).toContain("key fields not joined: POSNR");
  });
});

describe("impact check", () => {
  const ops = {
    whereused: { hits: [
      { using_type: "PROG", using_name: "ZA", part: "", include: "ZA", main_program: "", package: "ZP" },
      { using_type: "PROG", using_name: "ZA", part: "", include: "ZA_F01", main_program: "ZA", package: "ZP" },
      { using_type: "CLAS", using_name: "ZCL_B", part: "RUN", include: "x", main_program: "", package: "ZP" },
    ], hidden_unauthorized: 0, index_note: "From the index." },
    "transport.info": { objects: [], open_requests: [] },
    "object.versions": { versions: [
      { version_no: "00001", current: false, request: "DEVK1", author: "U", date: "2026-01-01", time: "10:00:00", part: "" },
      { version_no: "00000", current: true, request: "DEVK2", author: "U", date: "2026-11-01", time: "10:00:00", part: "" },
    ] },
    "syntax.check": { ok: true, errors: 0, warnings: 0, messages: [] },
    "atc.run": { summary: { total: 1, priority_1: 0, priority_2: 0, priority_3: 1, exempted: 0 }, findings: [] },
  };
  it("combines all sections, de-duplicates using objects, newest version first", async () => {
    const { ctx } = ctxWith(ops);
    const t = text(await impactTool.run({ object_type: "PROG", object_name: "zfoo" }, ctx));
    expect(t).toContain("# Impact · PROG ZFOO · DEV");
    expect(t).toContain("2 using object(s), 3 hit(s)");
    expect(t).toContain("Note: From the index.");
    expect(t.indexOf("2026-11-01")).toBeLessThan(t.indexOf("2026-01-01"));
    expect(t).toContain("## Syntax\nOK · 0 error(s)");
    expect(t).toContain("## ATC\nP1 0 · P2 0 · P3 1");
  });
  it("skips syntax/ATC on prd and keeps going when one section fails", async () => {
    const { ctx, call } = ctxWith({ ...ops, whereused: undefined }, prd);
    call.mockImplementation(async (operation) => {
      if (operation === "whereused") throw new Error("boom");
      return { ok: true as const, operation, system: "PRD", data: (ops as Record<string, unknown>)[operation] as never, truncated: false, meta: { duration_ms: 1, server_request_id: "x" } };
    });
    const t = text(await impactTool.run({ object_type: "PROG", object_name: "ZFOO" }, ctx));
    expect(t).toContain("## Where-used\nERROR INTERNAL: boom");
    expect(t).toContain("## Syntax\nskipped: not allowed on this system (readOnly)");
    expect(call).not.toHaveBeenCalledWith("syntax.check", expect.anything(), expect.anything());
  });
});

describe("transport text + naming tools", () => {
  it("builds and validates", async () => {
    const { ctx } = ctxWith({});
    expect(text(await transportTextTool.run({ module: "PP", description: "ZPP0380 selection", date: "2026-11-09" }, ctx)))
      .toBe("OK · 41/60\nPP | ZPP0380 selection | 261109 | ab | 01");
    expect(text(await transportTextTool.run({ text: "SD: TOC" }, ctx))).toMatch(/^INVALID/);
  });
  it("naming looks up the package when not given", async () => {
    const { ctx } = ctxWith({ "object.search": { hits: [{ type: "PROG", name: "ZMM_034_P_001", package: "ZMM_034", author: "U", created_on: "", changed_on: "" }] } });
    expect(text(await namingTool.run({ object_name: "zmm_034_p_001" }, ctx))).toMatch(/^OK · ZMM_034_P_001 fits package ZMM_034/);
  });
  it("naming: old object grandfathered, new object (not in SAP) enforced", async () => {
    const old = ctxWith({ "object.search": { hits: [{ type: "SFPF", name: "ZQM_021_AF_SERTIFIKA", package: "ZPP_001", author: "U", created_on: "2025-03-01", changed_on: "" }] } });
    expect(text(await namingTool.run({ object_name: "ZQM_021_AF_SERTIFIKA" }, old.ctx))).toMatch(/^GRANDFATHERED · .*created 2025-03-01/);
    const fresh = ctxWith({ "object.search": { hits: [] } });
    expect(text(await namingTool.run({ object_name: "ZQM_099_P_NEW", package: "ZPP_001" }, fresh.ctx))).toMatch(/^VIOLATION · ZQM_099_P_NEW does not fit package ZPP_001/);
  });
});

describe("registry", () => {
  it("ACME tools are display-only and present on prd too", () => {
    const names = toolsForProfile({ client: {} as never, profile: prd, team: TEAM }).map((t) => t.name);
    for (const n of ["sap_impact_check", "sap_transport_text", "sap_naming_check", "sap_foreign_transport_guard", "sap_cds_compat_check", "sap_join_key_check", "sap_object_brief"]) {
      expect(names).toContain(n);
    }
    expect(ALL_TOOLS).toHaveLength(21);
  });
  it("four prompts with unique names", () => {
    expect(PROMPTS.map((p) => p.name)).toEqual(["analyze-z-report", "prepare-change", "review-cds", "dump-triage"]);
    expect(PROMPTS.find((p) => p.name === "prepare-change")!.text({ object_type: "PROG", object_name: "ZX", change: "c", module: "PP" }))
      .toContain("sap_foreign_transport_guard");
  });
});
