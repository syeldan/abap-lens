import { describe, expect, it, vi } from "vitest";
import { PROFILE_DEFAULTS, TEAM } from "./fixtures.js";
import { LONG_TIMEOUT_MS, ZdevapiClient } from "../src/client.js";
import type { Profile } from "../src/config.js";
import { atcTool } from "../src/tools/atc.js";
import { aunitTool } from "../src/tools/aunit.js";
import { toolsForProfile } from "../src/tools/index.js";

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

describe("sap_run_atc", () => {
  it("prints the priority summary and one line per finding, with the long timeout", async () => {
    const { ctx, call } = mockClient({
      object_type: "CLAS",
      object_name: "ZCL_A",
      check_variant: "",
      result_id: "0050568",
      summary: { total: 2, priority_1: 1, priority_2: 0, priority_3: 1, exempted: 1 },
      findings: [
        { priority: 1, check: "CL_CI_TEST_SELECT", check_title: "Search problematic statements", code: "0001",
          message: "SELECT in loop", object_type: "CLAS", object_name: "ZCL_A", include: "ZCL_A=====CM001", line: 12, column: 4 },
        { priority: 3, check: "CL_X", check_title: "", code: "9", message: "Note", object_type: "CLAS",
          object_name: "ZCL_A", include: "", line: 0, column: 0 },
      ],
    });
    const res = await atcTool.run({ object_type: "CLAS", object_name: "ZCL_A" }, ctx);
    expect(call).toHaveBeenCalledWith("atc.run", { object_type: "CLAS", object_name: "ZCL_A" }, { timeoutMs: LONG_TIMEOUT_MS });
    expect(res.content[0]?.text).toBe(
      "ATC · CLAS ZCL_A · default variant · 2 finding(s): P1 1, P2 0, P3 1 · 1 exempted\n" +
        "P1 ZCL_A=====CM001:12  SELECT in loop  [Search problematic statements 0001]\n" +
        "P3 CLAS ZCL_A  Note  [CL_X 9]",
    );
  });

  it("sends check_variant and max", async () => {
    const { ctx, call } = mockClient({
      object_type: "PROG", object_name: "ZREP", check_variant: "ZVAR", result_id: "",
      summary: { total: 0, priority_1: 0, priority_2: 0, priority_3: 0, exempted: 0 }, findings: [],
    });
    const res = await atcTool.run({ object_type: "PROG", object_name: "ZREP", check_variant: "ZVAR", max: 10 }, ctx);
    expect(call.mock.calls[0]?.[1]).toEqual({ object_type: "PROG", object_name: "ZREP", check_variant: "ZVAR", max: 10 });
    expect(res.content[0]?.text).toBe("ATC · PROG ZREP · ZVAR · 0 finding(s): P1 0, P2 0, P3 0");
  });
});

describe("sap_run_unit_tests", () => {
  it("shows passed methods short and failures with their text", async () => {
    const fail = { kind: "failure", level: "critical", message: "Expected [1] Actual [2]", details: ["Test 'X'"], stack: ["ZCL_A=>T1 line 5"] };
    const { ctx, call } = mockClient({
      object_type: "CLAS",
      object_name: "ZCL_A",
      summary: { classes: 1, methods: 2, passed: 1, failed: 1, warnings: 0, ok: false },
      alerts: [],
      classes: [
        { program: "ZCL_A", name: "LTC_A", status: "failed", alerts: [], methods: [
          { name: "T1", status: "failed", duration_ms: 3, message: fail.message, alerts: [fail] },
          { name: "T2", status: "passed", duration_ms: 1, message: "", alerts: [] },
        ] },
      ],
    });
    const res = await aunitTool.run({ object_type: "CLAS", object_name: "ZCL_A" }, ctx);
    expect(call).toHaveBeenCalledWith("aunit.run", { object_type: "CLAS", object_name: "ZCL_A" }, { timeoutMs: LONG_TIMEOUT_MS });
    expect(res.content[0]?.text).toBe(
      [
        "FAILED · CLAS ZCL_A · 1 class(es), 2 method(s): 1 passed, 1 failed, 0 warning(s)",
        "FAILED LTC_A",
        "  FAIL T1",
        "      failure/critical: Expected [1] Actual [2]",
        "        Test 'X'",
        "        at ZCL_A=>T1 line 5",
        "  ok   T2",
      ].join("\n"),
    );
  });
});

describe("quality tools on prd", () => {
  it("are not registered", () => {
    const prd: Profile = { ...dev, name: "prd", allowExecute: false };
    const names = toolsForProfile(mockClient({}, false, prd).ctx).map((t) => t.name);
    expect(names).not.toContain("sap_run_atc");
    expect(names).not.toContain("sap_run_unit_tests");
    const aedNames = toolsForProfile(mockClient({}).ctx).map((t) => t.name);
    expect(aedNames).toContain("sap_run_atc");
    expect(aedNames).toContain("sap_run_unit_tests");
  });
});
