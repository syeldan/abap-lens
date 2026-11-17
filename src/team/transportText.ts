/**
 * sap_transport_text core (pure): short convention `MOD | DESCRIPTION | YYMMDD | xx | NN`, ≤ 60 chars.
 */
import type { Conventions } from "./resources.js";

export interface TransportTextInput {
  module: string;
  description: string;
  /** YYYY-MM-DD; default today in conventions transport_text.time_zone (or the machine's zone) */
  date?: string;
  initials?: string;
  nn?: string;
}

export interface Issue {
  severity: "error" | "warning";
  message: string;
}

export interface BuildResult {
  text: string;
  shortened: boolean;
  issues: Issue[];
}

export function todayLocal(now: Date = new Date(), timeZone?: string): string {
  return new Intl.DateTimeFormat("en-CA", timeZone ? { timeZone } : {}).format(now); // YYYY-MM-DD
}

function isoToYymmdd(iso: string): string | undefined {
  const m = /^(\d{4})-(\d{2})-(\d{2})$/.exec(iso);
  if (!m) return undefined;
  return validDate(+m[1]!, +m[2]!, +m[3]!) ? `${m[1]!.slice(2)}${m[2]}${m[3]}` : undefined;
}

function validDate(y: number, mo: number, d: number): boolean {
  const dt = new Date(Date.UTC(y, mo - 1, d));
  return dt.getUTCFullYear() === y && dt.getUTCMonth() === mo - 1 && dt.getUTCDate() === d;
}

/** Cuts at a word boundary when possible, ending with "…" only if the cut lost words. */
function fit(text: string, max: number): string {
  if (text.length <= max) return text;
  const hard = text.slice(0, max - 1);
  const space = hard.lastIndexOf(" ");
  const cut = space >= max * 0.6 ? hard.slice(0, space) : hard;
  return `${cut.trimEnd()}…`;
}

export function buildTransportText(input: TransportTextInput, conv: Conventions, now?: Date): BuildResult {
  const t = conv.transport_text;
  const issues: Issue[] = [];
  const module = input.module.trim().toUpperCase();
  const initials = (input.initials ?? t.default_initials).trim();
  const nn = (input.nn ?? "01").trim().padStart(2, "0");
  const iso = input.date ?? todayLocal(now, conv.transport_text.time_zone);
  const yymmdd = isoToYymmdd(iso);
  if (!yymmdd) issues.push({ severity: "error", message: `date "${iso}" is not a valid YYYY-MM-DD date` });
  if (!conv.modules.includes(module)) issues.push({ severity: "error", message: `module "${module}" is not in the list (${conv.modules.join(", ")})` });
  if (!new RegExp(t.initials_pattern).test(initials)) issues.push({ severity: "error", message: `initials "${initials}" do not match ${t.initials_pattern}` });
  if (!new RegExp(t.nn_pattern).test(nn)) issues.push({ severity: "error", message: `NN "${nn}" must be 2 digits` });

  let desc = input.description.replace(/\s+/g, " ").replace(/\|/g, "/").trim();
  if (t.description_uppercase) desc = desc.toLocaleUpperCase("tr-TR");
  if (!desc) issues.push({ severity: "error", message: "description is empty" });

  const sep = t.separator;
  const fixed = module.length + sep.length * 4 + 6 + initials.length + nn.length;
  const room = t.max_length - fixed;
  const fitted = fit(desc, room);
  const shortened = fitted !== desc;
  if (shortened) issues.push({ severity: "warning", message: `description shortened to ${room} characters` });

  const text = [module, fitted, yymmdd ?? "??????", initials, nn].join(sep);
  return { text, shortened, issues };
}

/** Validates an existing text against the short convention. */
export function validateTransportText(text: string, conv: Conventions): Issue[] {
  const t = conv.transport_text;
  const issues: Issue[] = [];
  if (text.length > t.max_length) issues.push({ severity: "error", message: `length ${text.length} > ${t.max_length} (E07T-AS4TEXT is CHAR${t.max_length}; the end gets cut off)` });
  const parts = text.split("|").map((p) => p.trim());
  if (parts.length !== 5) {
    issues.push({ severity: "error", message: `expected 5 parts "MOD | DESCRIPTION | YYMMDD | xx | NN", got ${parts.length}` });
    return issues;
  }
  const [module, desc, date, initials, nn] = parts as [string, string, string, string, string];
  if (!conv.modules.includes(module)) issues.push({ severity: "error", message: `module "${module}" is not in the list (uppercase, one of ${conv.modules.join(", ")})` });
  if (!desc) issues.push({ severity: "error", message: "description is empty" });
  if (t.description_uppercase && desc !== desc.toLocaleUpperCase("tr-TR")) issues.push({ severity: "error", message: "description must be uppercase" });
  const dm = /^(\d{2})(\d{2})(\d{2})$/.exec(date);
  if (!dm) {
    issues.push({ severity: "error", message: `date "${date}" must be YYMMDD` });
  } else if (!validDate(2000 + +dm[1]!, +dm[2]!, +dm[3]!)) {
    issues.push({ severity: "error", message: `date "${date}" is not a real date` });
  }
  if (!new RegExp(t.initials_pattern).test(initials)) issues.push({ severity: "error", message: `initials "${initials}" do not match ${t.initials_pattern}` });
  if (!new RegExp(t.nn_pattern).test(nn)) issues.push({ severity: "error", message: `NN "${nn}" must be 2 digits` });
  if (text.split(t.separator).length !== 5) issues.push({ severity: "warning", message: `use "${t.separator}" (space-pipe-space) as separator` });
  return issues;
}
