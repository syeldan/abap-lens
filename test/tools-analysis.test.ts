import { describe, expect, it, vi } from "vitest";
import { PROFILE_DEFAULTS, TEAM } from "./fixtures.js";
import { ZdevapiClient } from "../src/client.js";
import type { Profile } from "../src/config.js";
import { dumpDetailTool, dumpsListTool } from "../src/tools/dumps.js";
import { toolsForProfile } from "../src/tools/index.js";
import { syntaxTool } from "../src/tools/syntax.js";
import { whereusedTool } from "../src/tools/whereused.js";

const dev: Profile = {
  name: "dev",
  baseUrl: "https://sap.example.invalid",
  client: "100",
  user: "U",
  password: "P",
  allowExecute: true, ...PROFILE_DEFAULTS,
};

function mockClient(data: unknown, truncated = false, profile: Profile = dev) {
  const client = new ZdevapiClient(profile, { fetchImpl: vi.fn() as unknown as typeof fetch });
  const call = vi.spyOn(client, "call").mockImplementation(async (operation) => ({
    ok: true as const,
    operation,
    system: "DEV",
    data: data as never,
    truncated,
    meta: { duration_ms: 1, server_request_id: "abc" },
  }));
  return { ctx: { client, profile, team: TEAM }, call };
}

describe("sap_where_used", () => {
  it("lists hits with method, hidden count and the index note", async () => {
    const { ctx, call } = mockClient({
      object_type: "CLAS",
      object_name: "ZCL_A",
      hits: [
        { using_type: "CLAS", using_name: "ZCL_B", part: "RUN", include: "ZCL_B=========CM001", main_program: "", package: "ZP" },
        { using_type: "PROG", using_name: "ZINC", part: "", include: "ZINC", main_program: "ZREP", package: "ZP" },
      ],
      index_rows: 3,
      hidden_unauthorized: 1,
      index_note: "From the index.",
    });
    const res = await whereusedTool.run({ object_type: "CLAS", object_name: "ZCL_A" }, ctx);
    expect(call).toHaveBeenCalledWith("whereused", { object_type: "CLAS", object_name: "ZCL_A" });
    const text = res.content[0]?.text ?? "";
    expect(text).toContain("CLAS ZCL_A · 2 hit(s) · 1 hidden");
    expect(text).toContain("ZCL_B  RUN");
    expect(text).toContain("main ZREP");
    expect(text).toMatch(/Note: From the index\.$/);
  });
});

describe("sap_syntax_check", () => {
  it("sends the override and prints one line per message", async () => {
    const { ctx, call } = mockClient({
      object_type: "PROG",
      object_name: "ZREP",
      main_program: "ZREP",
      include: "ZREP",
      overridden: true,
      ok: false,
      errors: 1,
      warnings: 0,
      messages: [{ severity: "E", include: "ZREP", line: 3, column: 0, keyword: "", number: "", text: "Bad." }],
    });
    const res = await syntaxTool.run(
      { object_type: "PROG", object_name: "ZREP", source_override: ["REPORT zrep.", "", "WRITE"] },
      ctx,
    );
    expect(call).toHaveBeenCalledWith("syntax.check", {
      object_type: "PROG",
      object_name: "ZREP",
      source_override: ["REPORT zrep.", "", "WRITE"],
    });
    expect(res.content[0]?.text).toBe(
      "ERRORS · PROG ZREP · ZREP (override) in ZREP · 1 error(s), 0 warning(s)\nE ZREP:3  Bad.",
    );
  });

  it("is not registered on prd", () => {
    const prd: Profile = { ...dev, name: "prd", allowExecute: false };
    const { ctx } = mockClient({}, false, prd);
    const names = toolsForProfile(ctx).map((t) => t.name);
    expect(names).not.toContain("sap_syntax_check");
    expect(names).toContain("sap_where_used");
    expect(names).toContain("sap_list_dumps");
  });
});

describe("sap_list_dumps / sap_dump_detail", () => {
  const key = "20261116112542|17|100|DEVUSER|SAPDEV01_DEV_00";

  it("lists dumps with their key", async () => {
    const { ctx } = mockClient({
      from_date: "2026-11-16",
      to_date: "2026-11-16",
      all_clients: false,
      total: 2,
      dumps: [
        { date: "2026-11-16", time: "11:25:42", user: "DEVUSER", client: "100", error_id: "CALL_FUNCTION_PARM_MISSING",
          exception: "", program: "ZP", include: "ZI", line: 9, host: "H", dump_key: key },
      ],
    }, true);
    const res = await dumpsListTool.run({ from_date: "2026-11-16" }, ctx);
    const text = res.content[0]?.text ?? "";
    expect(text).toContain("2 dump(s) 2026-11-16 · showing 1");
    expect(text).toContain(`ZI:9  ${key}`);
  });

  it("rejects a malformed dump_key in the schema", () => {
    const schema = dumpDetailTool.inputSchema.dump_key;
    expect(schema.safeParse(key).success).toBe(true);
    expect(schema.safeParse("20261116|x").success).toBe(false);
  });

  it("prints the stack without variable data", async () => {
    const { ctx } = mockClient({
      dump_key: key, date: "2026-11-16", time: "11:25:42", user: "DEVUSER", client: "100", host: "H",
      error_id: "E1", exception: "CX_A", program: "ZP", include: "ZI", line: 9, short_text: "Short.",
      stack_depth: 2,
      call_stack: [{ index: 1, program: "ZP", include: "ZI", line: 9, event_type: "METHOD", event: "RUN", class: "ZCL_A" }],
    });
    const res = await dumpDetailTool.run({ dump_key: key }, ctx);
    expect(res.content[0]?.text).toBe(
      "E1 (CX_A) · 2026-11-16 11:25:42 · DEVUSER · client 100\nat ZI:9 (ZP)\nShort text: Short.\n" +
        "Call stack (2):\n1  METHOD ZCL_A=>RUN  ZI:9\n… 1 more frame(s)",
    );
  });
});
