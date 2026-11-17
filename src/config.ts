/**
 * Configuration: one JSON file, no environment variables.
 *
 *   abap-lens --system dev [--config /path/to/config.json]
 *
 * Default file: $XDG_CONFIG_HOME-style location resolved from the OS home directory
 *   Linux/macOS  ~/.config/abap-lens/config.json
 *   Windows      %APPDATA%\abap-lens\config.json   (resolved via os.homedir(), not read from env)
 *
 * One process serves one SAP system; register one MCP server entry per system in your AI client.
 */
import { execFileSync } from "node:child_process";
import { readFileSync, statSync } from "node:fs";
import { homedir, platform } from "node:os";
import { dirname, isAbsolute, join, resolve } from "node:path";

/** Activity of an operation: 03 = display, 16 = execute (syntax/ATC/AUnit). */
export type Actvt = "03" | "16";

export interface Profile {
  /** System key from the config file, e.g. "dev" */
  name: string;
  /** https://host:port, no trailing slash, no path */
  baseUrl: string;
  /** ICF path of the ZDEVAPI service, default /sap/bc/zdevapi */
  servicePath: string;
  /** SAP client, 3 digits */
  client: string;
  user: string;
  password: string;
  /** false when the system is configured readOnly: execute (16) tools are not registered at all */
  allowExecute: boolean;
  /** PEM file with the CA / self-signed server certificate to trust (absolute path) */
  caFile?: string;
  /** Only for SAP default certificates without SAN: skip the host-name check, chain is still verified */
  tlsSkipHostnameCheck: boolean;
}

export interface TeamConfig {
  /** Team conventions JSON (transport text + naming rules). Without it the two convention tools are off. */
  conventions?: string;
  /** CDS rule set JSON; default: bundled rules/cds-753-limits.json */
  cdsRules?: string;
  /** Extra markdown/JSON documents exposed as MCP resources: { "<name>": "<file>" } */
  resources?: Record<string, string>;
}

export interface LoadedConfig {
  profile: Profile;
  team: TeamConfig;
  configFile: string;
}

export class ProfileError extends Error {
  constructor(message: string) {
    super(message);
    this.name = "ProfileError";
  }
}

export function defaultConfigPath(): string {
  const home = homedir();
  return platform() === "win32"
    ? join(home, "AppData", "Roaming", "abap-lens", "config.json")
    : join(home, ".config", "abap-lens", "config.json");
}

export interface CliArgs {
  system?: string;
  config?: string;
}

export function parseArgs(argv: string[]): CliArgs {
  const out: CliArgs = {};
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i] ?? "";
    const [flag, inline] = a.includes("=") ? [a.slice(0, a.indexOf("=")), a.slice(a.indexOf("=") + 1)] : [a, undefined];
    const value = () => inline ?? argv[++i];
    if (flag === "--system" || flag === "-s") out.system = value();
    else if (flag === "--config" || flag === "-c") out.config = value();
    else if (flag === "--help" || flag === "-h") throw new ProfileError(USAGE);
    else throw new ProfileError(`Unknown argument ${a}\n${USAGE}`);
  }
  return out;
}

export const USAGE = "Usage: abap-lens --system <name> [--config <file>]";

type Json = Record<string, unknown>;

function str(o: Json, key: string, where: string, required = true): string | undefined {
  const v = o[key];
  if (v === undefined || v === null || v === "") {
    if (required) throw new ProfileError(`${where}: "${key}" is missing`);
    return undefined;
  }
  if (typeof v !== "string") throw new ProfileError(`${where}: "${key}" must be a string`);
  return v.trim();
}

/** Reads and validates the config file and returns the profile for one system. */
export function loadConfig(args: CliArgs, readFile: (p: string) => string = (p) => readFileSync(p, "utf8")): LoadedConfig {
  const configFile = resolve(args.config ?? defaultConfigPath());
  let raw: string;
  try {
    raw = readFile(configFile);
  } catch {
    throw new ProfileError(`Config file not found: ${configFile} (see examples/config.example.json)`);
  }
  let cfg: Json;
  try {
    cfg = JSON.parse(raw) as Json;
  } catch {
    throw new ProfileError(`Config file is not valid JSON: ${configFile}`);
  }
  warnIfReadableByOthers(configFile);

  const systems = cfg.systems as Record<string, Json> | undefined;
  if (!systems || typeof systems !== "object" || Object.keys(systems).length === 0) {
    throw new ProfileError(`${configFile}: "systems" is missing or empty`);
  }
  const names = Object.keys(systems);
  const name = args.system ?? (names.length === 1 ? names[0] : undefined);
  if (!name) throw new ProfileError(`Several systems configured (${names.join(", ")}): pass --system <name>`);
  const sys = systems[name];
  if (!sys || typeof sys !== "object") {
    throw new ProfileError(`System "${name}" not found in ${configFile} (configured: ${names.join(", ")})`);
  }
  const base = dirname(configFile);
  return { profile: buildProfile(name, sys, base), team: buildTeam(cfg.team as Json | undefined, base), configFile };
}

export function buildProfile(name: string, sys: Json, baseDir: string, run: typeof runPasswordCommand = runPasswordCommand): Profile {
  const where = `systems.${name}`;
  const rawUrl = str(sys, "url", where)!;
  let url: URL;
  try {
    url = new URL(rawUrl);
  } catch {
    throw new ProfileError(`${where}.url is not a valid URL`);
  }
  if (url.protocol !== "https:") throw new ProfileError(`${where}.url must use https:// (plain HTTP is not allowed)`);
  if (url.username || url.password) throw new ProfileError(`${where}.url must not contain credentials`);
  if ((url.pathname !== "/" && url.pathname !== "") || url.search || url.hash) {
    throw new ProfileError(`${where}.url must be only https://host:port (no path or query)`);
  }

  const client = str(sys, "client", where)!;
  if (!/^\d{3}$/.test(client)) throw new ProfileError(`${where}.client must be 3 digits`);

  const servicePath = str(sys, "servicePath", where, false) ?? "/sap/bc/zdevapi";
  if (!/^\/[A-Za-z0-9_/]+$/.test(servicePath) || servicePath.endsWith("/")) {
    throw new ProfileError(`${where}.servicePath must look like /sap/bc/zdevapi`);
  }

  const password = str(sys, "password", where, false);
  const cmd = sys.passwordCommand;
  let secret: string;
  if (password !== undefined && cmd !== undefined) {
    throw new ProfileError(`${where}: use either "password" or "passwordCommand", not both`);
  } else if (password !== undefined) {
    secret = password;
  } else if (cmd !== undefined) {
    if (!Array.isArray(cmd) || cmd.length === 0 || !cmd.every((c) => typeof c === "string" && c !== "")) {
      throw new ProfileError(`${where}.passwordCommand must be a non-empty array, e.g. ["pass", "show", "sap/dev"]`);
    }
    secret = run(cmd as string[], where);
  } else {
    throw new ProfileError(`${where}: "password" or "passwordCommand" is required`);
  }

  const ca = str(sys, "caFile", where, false);
  const readOnly = sys.readOnly === true;
  if (sys.readOnly !== undefined && typeof sys.readOnly !== "boolean") throw new ProfileError(`${where}.readOnly must be true/false`);

  return {
    name,
    baseUrl: url.origin,
    servicePath,
    client,
    user: str(sys, "user", where)!,
    password: secret,
    allowExecute: !readOnly,
    caFile: ca ? absolute(ca, baseDir) : undefined,
    tlsSkipHostnameCheck: sys.tlsSkipHostnameCheck === true,
  };
}

function buildTeam(team: Json | undefined, baseDir: string): TeamConfig {
  if (!team) return {};
  const out: TeamConfig = {};
  const conv = str(team, "conventions", "team", false);
  if (conv) out.conventions = absolute(conv, baseDir);
  const cds = str(team, "cdsRules", "team", false);
  if (cds) out.cdsRules = absolute(cds, baseDir);
  const res = team.resources;
  if (res !== undefined) {
    if (typeof res !== "object" || res === null) throw new ProfileError(`team.resources must be an object`);
    out.resources = {};
    for (const [k, v] of Object.entries(res as Json)) {
      if (!/^[a-z0-9][a-z0-9-]{0,39}$/.test(k)) throw new ProfileError(`team.resources: name "${k}" must be lower-case a-z 0-9 -`);
      if (typeof v !== "string") throw new ProfileError(`team.resources.${k} must be a file path`);
      out.resources[k] = absolute(v, baseDir);
    }
  }
  return out;
}

function absolute(p: string, baseDir: string): string {
  const expanded = p.startsWith("~/") ? join(homedir(), p.slice(2)) : p;
  return isAbsolute(expanded) ? expanded : resolve(baseDir, expanded);
}

export function runPasswordCommand(cmd: string[], where: string): string {
  try {
    const out = execFileSync(cmd[0]!, cmd.slice(1), { encoding: "utf8", timeout: 30_000, stdio: ["ignore", "pipe", "ignore"] });
    const first = out.split(/\r?\n/)[0] ?? "";
    if (!first) throw new Error("empty");
    return first;
  } catch {
    // never echo the command output
    throw new ProfileError(`${where}.passwordCommand failed or returned nothing`);
  }
}

function warnIfReadableByOthers(file: string): void {
  if (platform() === "win32") return;
  try {
    if ((statSync(file).mode & 0o077) !== 0) {
      process.stderr.write(`abap-lens: warning: ${file} is readable by other users; run chmod 600 on it\n`);
    }
  } catch {
    /* ignore */
  }
}

/** Execute (16) tools exist only when the system is not readOnly. */
export function isToolAllowed(profile: Profile, actvt: Actvt): boolean {
  return actvt === "03" || profile.allowExecute;
}
