/**
 * Team layer files. Bundled: rules/cds-753-limits.json. Everything else comes from the
 * user's config file (team.conventions, team.cdsRules, team.resources) — nothing team-specific
 * ships with the package.
 */
import { readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import type { TeamConfig } from "../config.js";

/** <package>/rules — same relative position from src/team and dist/team. */
export const BUNDLED_RULES_DIR = fileURLToPath(new URL("../../rules/", import.meta.url));
export const BUNDLED_CDS_RULES = `${BUNDLED_RULES_DIR}cds-753-limits.json`;

export interface ResourceDef {
  name: string;
  uri: string;
  file: string;
  title: string;
  description: string;
  mimeType: "text/markdown" | "application/json" | "text/plain";
}

/** Resources exposed for a config: CDS rules always, conventions and extra docs when configured. */
export function resourcesFor(team: TeamConfig): ResourceDef[] {
  const out: ResourceDef[] = [
    { name: "cds-rules", uri: "abap-lens://cds-rules", file: team.cdsRules ?? BUNDLED_CDS_RULES, mimeType: "application/json",
      title: "CDS compatibility rules", description: "Machine-readable rules used by sap_cds_compat_check" },
  ];
  if (team.conventions) {
    out.push({ name: "conventions", uri: "abap-lens://conventions", file: team.conventions, mimeType: "application/json",
      title: "Team conventions", description: "Modules, transport text format, package/name rules, ALPHA padding" });
  }
  for (const [name, file] of Object.entries(team.resources ?? {})) {
    const mimeType = file.endsWith(".json") ? "application/json" : file.endsWith(".md") ? "text/markdown" : "text/plain";
    out.push({ name, uri: `abap-lens://team/${name}`, file, mimeType, title: name, description: `Team document ${name}` });
  }
  return out;
}

export function readText(file: string): string {
  return readFileSync(file, "utf8");
}

export function readJson<T>(file: string): T {
  return JSON.parse(readText(file)) as T;
}

// ---- typed views ----

export interface Conventions {
  modules: string[];
  transport_text: {
    max_length: number;
    separator: string;
    default_initials: string;
    initials_pattern: string;
    nn_pattern: string;
    description_uppercase: boolean;
    /** IANA zone for the default date, e.g. Europe/Berlin; default: machine zone */
    time_zone?: string;
  };
  naming: {
    /** YYYY-MM-DD: objects created before this date are not checked */
    enforce_from?: string;
    type_prefixes: string[];
    rules: { id: string; description: string; package: string; preferred: string[]; accepted: string[] }[];
  };
  alpha_padding: Record<string, number>;
}

export interface CdsLimits {
  release: string;
  rules: { id: string; severity: "error" | "warning"; pattern: string; message: string }[];
  required: { id: string; when: string; pattern: string; severity: "error" | "warning"; message: string }[];
}

export const loadConventions = (team: TeamConfig): Conventions => {
  if (!team.conventions) throw new Error("No team conventions configured (config: team.conventions)");
  return readJson<Conventions>(team.conventions);
};
export const loadCdsLimits = (team: TeamConfig): CdsLimits => readJson<CdsLimits>(team.cdsRules ?? BUNDLED_CDS_RULES);
