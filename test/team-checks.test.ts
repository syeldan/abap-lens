import { describe, expect, it } from "vitest";
import { TEAM } from "./fixtures.js";
import { checkCdsCompat, stripComments } from "../src/team/cdsCompat.js";
import { applyEnforcement, checkNaming } from "../src/team/naming.js";
import { loadCdsLimits, loadConventions, resourcesFor, readText } from "../src/team/resources.js";
import { buildTransportText, todayLocal, validateTransportText } from "../src/team/transportText.js";

const conv = loadConventions(TEAM);
const limits = loadCdsLimits({});

describe("resources", () => {
  it("bundled and example files exist and contain no host names or secrets", () => {
    for (const r of resourcesFor(TEAM)) {
      const text = readText(r.file);
      expect(text.length).toBeGreaterThan(50);
      expect(text).not.toMatch(/\.corp\b|:443\d\d|password|parola/i);
    }
  });
  it("exposes only the CDS rules when nothing is configured", () => {
    expect(resourcesFor({}).map((r) => r.uri)).toEqual(["abap-lens://cds-rules"]);
  });
  it("adds configured team documents under abap-lens://team/", () => {
    expect(resourcesFor({ resources: { lessons: "/x/l.md" } }).map((r) => r.uri)).toContain("abap-lens://team/lessons");
  });
});

describe("transport text — build", () => {
  it("builds the short form within 60 characters", () => {
    const r = buildTransportText({ module: "pp", description: "ZPP0380 order selection for combos", date: "2026-11-09", nn: "2" }, conv);
    expect(r.text).toBe("PP | ZPP0380 order selection for combos | 261109 | ab | 02");
    expect(r.text.length).toBeLessThanOrEqual(60);
    expect(r.issues).toEqual([]);
  });
  it("shortens a long description at a word boundary instead of losing date/initials/NN", () => {
    // a long-form text that got cut off in E07T: "PP | ZPP0141 product card mass (900136-900147) | 2026-11-06 |"
    const r = buildTransportText({ module: "PP", description: "ZPP0141 product card mass (900136-900147) merge and fix", date: "2026-11-06" }, conv);
    expect(r.text.length).toBeLessThanOrEqual(60);
    expect(r.text).toMatch(/… \| 261106 \| ab \| 01$/);
    expect(r.shortened).toBe(true);
    expect(validateTransportText(r.text, conv)).toEqual([]);
  });
  it("uses the configured time zone for the default date", () => {
    const r = buildTransportText({ module: "BC", description: "x" }, conv, new Date("2026-11-16T22:30:00Z"));
    expect(todayLocal(new Date("2026-11-16T22:30:00Z"), "Europe/Istanbul")).toBe("2026-11-17");
    expect(todayLocal(new Date("2026-11-16T22:30:00Z"), "UTC")).toBe("2026-11-16");
    expect(r.text).toBe("BC | x | 261117 | ab | 01");
  });
  it("flags unknown module, bad date, bad initials, pipes in description", () => {
    const r = buildTransportText({ module: "XX", description: "a | b", date: "2026-02-30", initials: "s1" }, conv);
    const msgs = r.issues.map((i) => i.message).join("\n");
    expect(msgs).toMatch(/module "XX"/);
    expect(msgs).toMatch(/2026-02-30/);
    expect(msgs).toMatch(/initials "s1"/);
    expect(r.text).toContain("a / b");
  });
});

describe("transport text — validate (real DEV texts)", () => {
  it.each([
    "PP | ZPP0142 - sync 140/141 | 261106 | ab | 02",
    "BC | ZDEVAPI REST servisi | 261116 | ab | 01",
    "EWM | ZEWM_000_I_CHK_DOC_CANCEL check | 261023 | ab | 01",
  ])("accepts %s", (text) => {
    expect(validateTransportText(text, conv)).toEqual([]);
  });

  it.each([
    ["PP | ZPP0141 product card mass (900136-900147) | 2026-11-06 |", /5 parts/],
    ["SD: TOC", /5 parts/],
    ["EXPORT TAX RUN:FREE TEXT", /5 parts/],
    ["MM | ZMM0070  nakliye f4 help        | 2026-11-02 | ab | 000", /YYMMDD[\s\S]*NN "000"/],
    ["sd | ZSD_004_AF_COMMERCIAL_INV_NEW | 261023 | ab | 05", /module "sd"/],
    ["HR | ZVESA_PT zpttime cds ALL | 261302 | ab | 11", /not a real date/],
    ["PP | ZPP0091 UP-DOWN GRADE | 271027 | S | 08", /initials "S"/],
    ["PP | " + "x".repeat(50) + " | 261106 | ab | 01", /length 74 > 60/],
  ])("rejects %s", (text, re) => {
    const msgs = validateTransportText(text, conv).map((i) => i.message).join("\n");
    expect(msgs).toMatch(re);
  });
});

describe("naming check (real DEV objects)", () => {
  it.each([
    ["ZMM_034_P_001", "ZMM_034", "ok"],
    ["ZSD_005_P002", "ZSD_005", "ok"],
    ["ZCL_DEVAPI_ROUTER", "ZACME_BC_DEVAPI", "ok"],
    ["ZCL_FOSBER_SAAT", "ZACME_FOSBER", "ok"],
    ["ZACME_PM2_UPLOAD_ROLLS", "ZACME_PM2", "ok"],
    ["ZMM0092", "ZMM_019", "accepted"],
    ["ZQM_021_AF_SERTIFIKA", "ZPP_001", "violation"],
    ["ZCL_SD_FOO", "ZACME_MM", "violation"],
    ["ZCFO_BOM_COMPONENT_LOAD", "ZCFO", "no_rule"],
  ])("%s in %s → %s", (name, pkg, verdict) => {
    expect(checkNaming(name, pkg, conv).verdict).toBe(verdict);
  });
  it("existing objects created before enforce_from are grandfathered, new ones are enforced", () => {
    const bad = checkNaming("ZQM_021_AF_SERTIFIKA", "ZPP_001", conv);
    expect(conv.naming.enforce_from).toBe("2026-11-17");
    expect(applyEnforcement(bad, "2025-03-01", conv).verdict).toBe("grandfathered");
    expect(applyEnforcement(bad, "2026-11-17", conv).verdict).toBe("violation");
    expect(applyEnforcement(bad, undefined, conv).verdict).toBe("violation");
    expect(applyEnforcement(checkNaming("ZMM0092", "ZMM_019", conv), "2024-01-01", conv).verdict).toBe("grandfathered");
    expect(applyEnforcement(checkNaming("ZMM_034_P_001", "ZMM_034", conv), "2024-01-01", conv).verdict).toBe("ok");
  });
  it("explains the expected prefixes on a violation", () => {
    expect(checkNaming("ZQM_021_AF_SERTIFIKA", "ZPP_001", conv).message).toBe(
      "ZQM_021_AF_SERTIFIKA does not fit package ZPP_001: expected ZPP_001_* or ZPP*",
    );
  });
});

const REAL_DDL = `@AbapCatalog.sqlViewName: 'ZCFO_CDS_APITEM'
@AbapCatalog.compiler.compareFilter: true
@AccessControl.authorizationCheck: #NOT_REQUIRED
@EndUserText.label: 'CFO - Supplier Open Items'
define view ZCFO_DDL_AP_OPEN_ITEM
  as select from I_OperationalAcctgDocItem as Item
    left outer join lfa1 as Supplier
      on Supplier.lifnr = Item.Supplier
{
  key Item.CompanyCode,
      Item.PostingDate, // define view entity in a comment is fine
      /* abap.datn in a block comment is fine */
      Supplier.name1 as SupplierName1
}`;

describe("CDS 7.53 compat", () => {
  it("passes a real classic DDL (comments ignored)", () => {
    expect(checkCdsCompat(REAL_DDL, limits)).toEqual([]);
  });
  it("flags view entities, new date types and a missing sqlViewName", () => {
    const ddl = `@EndUserText.label: 'x'
define view entity ZI_FOO as select from mara {
  key matnr,
  cast( ersda as abap.datn ) as d
}`;
    const ids = checkCdsCompat(ddl, limits).map((f) => `${f.id}@${f.line}`);
    expect(ids).toEqual(["VIEW_ENTITY@2", "NEW_DATE_TYPES@4"]);
  });
  it("requires sqlViewName on classic define view", () => {
    const f = checkCdsCompat("define view ZFOO as select from t000 { key mandt }", limits);
    expect(f.map((x) => x.id)).toEqual(["SQL_VIEW_NAME"]);
  });
  it("warns about lpad() in a join condition", () => {
    const ddl = `@AbapCatalog.sqlViewName: 'ZV'
define view ZV1 as select from ausp as a
  inner join mara as m on m.matnr = lpad( a.objek, 18, '0' ) { key a.objek }`;
    expect(checkCdsCompat(ddl, limits).map((f) => f.id)).toEqual(["LPAD_IN_JOIN"]);
  });
  it("keeps line numbers when stripping comments", () => {
    expect(stripComments("a /* x\ny */ b -- c\nd").split("\n")).toHaveLength(3);
  });
});
