import { describe, expect, it } from "vitest";
import { buildProfile, isToolAllowed, loadConfig, parseArgs, ProfileError } from "../src/config.js";

const dev = { url: "https://sap.example.invalid:44300", client: "100", user: "TESTUSER", password: "s3cret" };
const file = (cfg: unknown) => () => JSON.stringify(cfg);

describe("parseArgs", () => {
  it("reads --system and --config (both spellings)", () => {
    expect(parseArgs(["--system", "dev", "--config=/x/c.json"])).toEqual({ system: "dev", config: "/x/c.json" });
    expect(parseArgs(["-s", "qas"])).toEqual({ system: "qas" });
  });
  it("rejects unknown arguments", () => {
    expect(() => parseArgs(["--env", "x"])).toThrow(ProfileError);
  });
});

describe("loadConfig", () => {
  it("loads one system and defaults servicePath / execute", () => {
    const { profile } = loadConfig({ system: "dev", config: "/cfg/c.json" }, file({ systems: { dev } }));
    expect(profile).toMatchObject({
      name: "dev",
      baseUrl: "https://sap.example.invalid:44300",
      servicePath: "/sap/bc/zdevapi",
      client: "100",
      allowExecute: true,
      tlsSkipHostnameCheck: false,
    });
  });

  it("picks the only system without --system", () => {
    expect(loadConfig({ config: "/c.json" }, file({ systems: { dev } })).profile.name).toBe("dev");
  });

  it("needs --system when several are configured", () => {
    expect(() => loadConfig({ config: "/c.json" }, file({ systems: { dev, qas: dev } }))).toThrow(/--system/);
  });

  it("unknown system lists the configured ones", () => {
    expect(() => loadConfig({ system: "prd", config: "/c.json" }, file({ systems: { dev } }))).toThrow(/configured: dev/);
  });

  it("readOnly removes execute tools", () => {
    const { profile } = loadConfig({ system: "prd", config: "/c.json" }, file({ systems: { prd: { ...dev, readOnly: true } } }));
    expect(profile.allowExecute).toBe(false);
    expect(isToolAllowed(profile, "03")).toBe(true);
    expect(isToolAllowed(profile, "16")).toBe(false);
  });

  it("resolves relative team/CA paths against the config folder", () => {
    const { profile, team } = loadConfig(
      { config: "/etc/lens/c.json" },
      file({ systems: { dev: { ...dev, caFile: "certs/dev.pem" } }, team: { conventions: "conv.json", resources: { lessons: "/abs/l.md" } } }),
    );
    expect(profile.caFile).toBe("/etc/lens/certs/dev.pem");
    expect(team).toEqual({ conventions: "/etc/lens/conv.json", resources: { lessons: "/abs/l.md" } });
  });

  it("reports a missing file and bad JSON", () => {
    expect(() => loadConfig({ config: "/nope.json" }, () => { throw new Error("ENOENT"); })).toThrow(/not found/);
    expect(() => loadConfig({ config: "/c.json" }, () => "{")).toThrow(/not valid JSON/);
  });

  it.each([
    [{ url: "http://sap.example.invalid:8000" }, /https/],
    [{ url: "https://u:p@sap.example.invalid" }, /credentials/],
    [{ url: "https://sap.example.invalid/sap/bc" }, /no path/],
    [{ client: "10" }, /3 digits/],
    [{ password: undefined }, /password/],
    [{ passwordCommand: ["pass"] }, /either/],
    [{ servicePath: "sap/bc/x/" }, /servicePath/],
    [{ readOnly: "yes" }, /readOnly/],
  ])("rejects %o", (override, msg) => {
    expect(() => buildProfile("dev", { ...dev, ...override }, "/")).toThrow(ProfileError);
    expect(() => buildProfile("dev", { ...dev, ...override }, "/")).toThrow(msg);
  });

  it("takes the password from passwordCommand", () => {
    const sys = { ...dev, password: undefined, passwordCommand: ["pass", "show", "sap/dev"] };
    const p = buildProfile("dev", sys, "/", (cmd) => (cmd.join(" ") === "pass show sap/dev" ? "fromcmd" : "x"));
    expect(p.password).toBe("fromcmd");
    expect(() => buildProfile("dev", { ...sys, passwordCommand: [] }, "/")).toThrow(/non-empty array/);
  });

  it("never puts the password into an error message", () => {
    try {
      buildProfile("dev", { ...dev, url: "http://x" }, "/");
    } catch (e) {
      expect(String((e as Error).message)).not.toContain("s3cret");
    }
  });
});
