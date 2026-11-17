/**
 * sap_naming_check core (pure): object name vs package rule from abap-lens://conventions.
 */
import type { Conventions } from "./resources.js";

export type NamingVerdict = "ok" | "accepted" | "violation" | "no_rule" | "grandfathered";

export interface NamingResult {
  verdict: NamingVerdict;
  rule?: string;
  /** name compared with the rule (after ZCL_/ZCX_/ZIF_) */
  compared: string;
  expected: string[];
  message: string;
}

function fill(template: string, groups: (string | undefined)[]): string | undefined {
  let missing = false;
  const out = template.replace(/\{(\d)\}/g, (_, i: string) => {
    const g = groups[Number(i)];
    if (!g) missing = true;
    return g ?? "";
  });
  return missing ? undefined : out;
}

export function checkNaming(objectName: string, packageName: string, conv: Conventions): NamingResult {
  const name = objectName.toUpperCase();
  const pkg = packageName.toUpperCase();
  const prefix = conv.naming.type_prefixes.find((p) => name.startsWith(p));
  const compared = prefix ? `Z${name.slice(prefix.length)}` : name;
  const modules = conv.modules.join("|");

  for (const rule of conv.naming.rules) {
    const m = new RegExp(rule.package.replace("{MODULES}", modules)).exec(pkg);
    if (!m) continue;
    const groups = [...m];
    const preferred = rule.preferred.map((t) => fill(t, groups)).filter((x): x is string => !!x);
    const accepted = rule.accepted.map((t) => fill(t, groups)).filter((x): x is string => !!x);
    const expected = [...preferred, ...accepted].map((p) => `${p}*`);
    if (preferred.some((p) => compared.startsWith(p))) {
      return { verdict: "ok", rule: rule.id, compared, expected, message: `${name} fits package ${pkg} (${rule.id})` };
    }
    if (accepted.some((p) => compared.startsWith(p))) {
      return { verdict: "accepted", rule: rule.id, compared, expected,
        message: `${name} is accepted in ${pkg}, preferred prefix: ${preferred.map((p) => p + "*").join(" or ")}` };
    }
    return { verdict: "violation", rule: rule.id, compared, expected,
      message: `${name} does not fit package ${pkg}: expected ${expected.join(" or ")}${prefix ? ` (after ${prefix})` : ""}` };
  }
  return { verdict: "no_rule", compared, expected: [], message: `no naming rule for package ${pkg} (see abap-lens://conventions)` };
}

/**
 * Applies the enforcement date: an object created before naming.enforce_from keeps its name
 * (decision 16.11.2026). createdOn undefined = new object (not in SAP yet) → always checked.
 */
export function applyEnforcement(r: NamingResult, createdOn: string | undefined, conv: Conventions): NamingResult {
  const from = conv.naming.enforce_from;
  if (!from || !createdOn || createdOn >= from) return r;
  if (r.verdict !== "violation" && r.verdict !== "accepted") return r;
  return { ...r, verdict: "grandfathered",
    message: `${r.message} — not enforced: created ${createdOn}, before ${from} (existing objects keep their names)` };
}
