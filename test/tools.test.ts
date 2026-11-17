import { describe, expect, it, vi } from "vitest";
import { PROFILE_DEFAULTS, TEAM } from "./fixtures.js";
import { ZdevapiClient, ZdevapiError } from "../src/client.js";
import type { Profile } from "../src/config.js";
import { healthTool } from "../src/tools/health.js";
import { ALL_TOOLS, toolsForProfile } from "../src/tools/index.js";

const dev: Profile = {
  name: "dev",
  baseUrl: "https://sap.example.invalid",
  client: "100",
  user: "U",
  password: "P",
  allowExecute: true, ...PROFILE_DEFAULTS,
};
const prd: Profile = { ...dev, name: "prd", allowExecute: false };

function clientReturning(health: unknown): ZdevapiClient {
  const c = new ZdevapiClient(dev, { fetchImpl: vi.fn() as unknown as typeof fetch });
  vi.spyOn(c, "health").mockImplementation(async () => {
    if (health instanceof Error) throw health;
    return health as never;
  });
  return c;
}

describe("tool registry", () => {
  it("tool names are unique and prefixed sap_", () => {
    const names = ALL_TOOLS.map((t) => t.name);
    expect(new Set(names).size).toBe(names.length);
    for (const n of names) expect(n).toMatch(/^sap_[a-z_]+$/);
  });

  it("every description says what the tool does not do", () => {
    for (const t of ALL_TOOLS) expect(t.description).toMatch(/does not|not /i);
  });

  it("prd never gets execute (16) tools", () => {
    const client = clientReturning({});
    for (const t of toolsForProfile({ client, profile: prd, team: TEAM })) expect(t.actvt).toBe("03");
  });
});

describe("sap_health", () => {
  it("formats compact text", async () => {
    const client = clientReturning({ ok: true, system: "DEV", version: "0.1.0", operations: [] });
    const res = await healthTool.run({}, { client, profile: dev, team: TEAM });
    expect(res.isError).toBeUndefined();
    expect(res.content[0]?.text).toBe(
      "System DEV · ZDEVAPI 0.1.0 · system dev\nOperations (0): (none enabled)",
    );
  });

  it("marks prd as display only", async () => {
    const client = clientReturning({ ok: true, system: "PRD", version: "0.1.0", operations: ["source.read"] });
    const res = await healthTool.run({}, { client, profile: prd, team: TEAM });
    expect(res.content[0]?.text).toContain("(display only)");
    expect(res.content[0]?.text).toContain("Operations (1): source.read");
  });

  it("returns json on request", async () => {
    const client = clientReturning({ ok: true, system: "DEV", version: "0.1.0", operations: [] });
    const res = await healthTool.run({ format: "json" }, { client, profile: dev, team: TEAM });
    expect(JSON.parse(res.content[0]!.text)).toMatchObject({ system_key: "dev", system: "DEV" });
  });

  it("returns a one-line error with log ids", async () => {
    const client = clientReturning(
      new ZdevapiError("NOT_AUTHORIZED", "No ZDEVAPI authorization for health", 403, "req-1", "abc"),
    );
    const res = await healthTool.run({}, { client, profile: dev, team: TEAM });
    expect(res.isError).toBe(true);
    expect(res.content[0]?.text).toBe(
      "ERROR NOT_AUTHORIZED: No ZDEVAPI authorization for health [http 403, log abc, req req-1]",
    );
  });
});

describe("team conventions switch", () => {
  it("hides the convention tools when team.conventions is not configured", () => {
    const client = {} as never;
    const without = toolsForProfile({ client, profile: dev, team: {} }).map((t) => t.name);
    const withConv = toolsForProfile({ client, profile: dev, team: TEAM }).map((t) => t.name);
    expect(without).not.toContain("sap_transport_text");
    expect(without).not.toContain("sap_naming_check");
    expect(without).toContain("sap_cds_compat_check");
    expect(withConv).toEqual(expect.arrayContaining(["sap_transport_text", "sap_naming_check"]));
  });
});
