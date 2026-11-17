import { describe, expect, it, vi } from "vitest";
import { PROFILE_DEFAULTS, TEAM } from "./fixtures.js";
import { ZdevapiClient, ZdevapiError } from "../src/client.js";
import type { Profile } from "../src/config.js";
import { cdsTool } from "../src/tools/cds.js";
import { searchTool } from "../src/tools/search.js";
import { sourceTool } from "../src/tools/source.js";
import { structureTool } from "../src/tools/structure.js";
import { tableTool } from "../src/tools/table.js";
import { transportTool } from "../src/tools/transport.js";
import { versionsTool } from "../src/tools/versions.js";

const dev: Profile = {
  name: "dev",
  baseUrl: "https://sap.example.invalid",
  client: "100",
  user: "U",
  password: "P",
  allowExecute: true, ...PROFILE_DEFAULTS,
};

/** Client whose call() returns the given data and records what was sent. */
function mockClient(data: unknown, truncated = false) {
  const client = new ZdevapiClient(dev, { fetchImpl: vi.fn() as unknown as typeof fetch });
  const call = vi.spyOn(client, "call").mockImplementation(async (operation) => ({
    ok: true as const,
    operation,
    system: "DEV",
    data: data as never,
    truncated,
    meta: { duration_ms: 1, server_request_id: "abc" },
  }));
  return { ctx: { client, profile: dev, team: TEAM }, call };
}

describe("sap_read_source", () => {
  const data = {
    object_type: "PROG",
    object_name: "ZFOO",
    part: "",
    include_name: "ZFOO",
    total_lines: 12,
    start_line: 9,
    lines: ["a", "b"],
  };

  it("sends params without format and numbers lines from start_line", async () => {
    const { ctx, call } = mockClient(data, true);
    const res = await sourceTool.run(
      { object_type: "PROG", object_name: "zfoo", start_line: 9, max_lines: 2, format: "text" },
      ctx,
    );
    expect(call).toHaveBeenCalledWith("source.read", {
      object_type: "PROG",
      object_name: "zfoo",
      start_line: 9,
      max_lines: 2,
    });
    expect(res.content[0]?.text).toBe(
      "PROG ZFOO · ZFOO · lines 9-10 of 12\n 9  a\n10  b\n… more: call again with start_line=11",
    );
  });

  it("json format returns the envelope", async () => {
    const { ctx } = mockClient(data);
    const res = await sourceTool.run({ object_type: "PROG", object_name: "ZFOO", format: "json" }, ctx);
    expect(JSON.parse(res.content[0]!.text)).toMatchObject({ ok: true, data: { total_lines: 12 } });
  });

  it("maps errors to one line", async () => {
    const { ctx, call } = mockClient(data);
    call.mockRejectedValueOnce(new ZdevapiError("NOT_FOUND", "PROG ZX not found", 404, "r1", "s1"));
    const res = await sourceTool.run({ object_type: "PROG", object_name: "ZX" }, ctx);
    expect(res.isError).toBe(true);
    expect(res.content[0]?.text).toBe("ERROR NOT_FOUND: PROG ZX not found [http 404, log s1, req r1]");
  });
});

describe("sap_search_objects", () => {
  it("lists hits and hidden count", async () => {
    const { ctx } = mockClient({
      hits: [{ type: "CLAS", name: "ZCL_A", package: "ZP", author: "U1", created_on: "2026-01-01", changed_on: "2026-11-16" }],
      skipped_unauthorized: 2,
    });
    const res = await searchTool.run({ pattern: "ZCL_A*" }, ctx);
    expect(res.content[0]?.text).toBe("1 hit(s), 2 hidden (no authorization)\nCLAS  ZCL_A  ZP  U1  2026-11-16");
  });
});

describe("sap_table_definition", () => {
  it("sends table_name as object_name and marks key fields", async () => {
    const { ctx, call } = mockClient({
      name: "ZT",
      description: "Test",
      table_class: "TRANSP",
      delivery_class: "A",
      client_dependent: true,
      enhancement_cat: "1",
      data_class: "APPL1",
      size_category: "0",
      buffering: "not_allowed",
      buffering_type: "",
      package: "ZP",
      changed_by: "U",
      changed_on: "2026-11-16",
      key_fields: ["MANDT", "ID"],
      includes: [],
      fields: [
        { position: 1, name: "MANDT", key: true, data_element: "MANDT", domain: "MANDT", type: "CLNT", length: 3, decimals: 0, description: "Client", include: "ZT", check_table: "" },
        { position: 2, name: "AMT", key: false, data_element: "WRBTR", domain: "WERT7", type: "CURR", length: 13, decimals: 2, description: "Amount", include: "ZINC", check_table: "" },
      ],
    });
    const res = await tableTool.run({ table_name: "zt" }, ctx);
    expect(call).toHaveBeenCalledWith("ddic.table", { object_name: "zt" });
    const text = res.content[0]!.text;
    expect(text).toContain("key: MANDT, ID");
    expect(text).toContain("K  MANDT  MANDT  CLNT(3)");
    expect(text).toContain("AMT    WRBTR  CURR(13,2)  [ZINC]  Amount");
  });
});

describe("sap_cds_source", () => {
  it("flags inactive-only sources", async () => {
    const { ctx, call } = mockClient({
      ddl_name: "ZI_X",
      sql_view: "",
      state: "inactive_only",
      source_of: "inactive",
      package: "ZP",
      changed_by: "U",
      changed_on: "2026-11-16",
      total_lines: 1,
      start_line: 1,
      lines: ["define view ZI_X as select from t000 { mandt }"],
    });
    const res = await cdsTool.run({ ddl_name: "ZI_X" }, ctx);
    expect(call).toHaveBeenCalledWith("ddic.cds", { object_name: "ZI_X" });
    expect(res.content[0]?.text).toContain("(showing INACTIVE source)");
  });
});

describe("sap_object_structure / versions / transport", () => {
  it("renders class methods", async () => {
    const { ctx } = mockClient({
      object_type: "CLAS",
      object_name: "ZCL_A",
      package: "ZP",
      main_program: "ZCL_A=========================CP",
      superclass: "",
      interfaces: ["ZIF_B"],
      includes: [{ name: "ZCL_A=========================CU", kind: "public_section" }],
      methods: [{ name: "RUN", include: "ZCL_A=========================CM001", kind: "own", visibility: "public", level: "instance", abstract: false }],
      functions: [],
    });
    const text = (await structureTool.run({ object_type: "CLAS", object_name: "ZCL_A" }, ctx)).content[0]!.text;
    expect(text).toContain("interfaces ZIF_B");
    expect(text).toContain("RUN  own public instance  ZCL_A=========================CM001");
  });

  it("marks the current version", async () => {
    const { ctx } = mockClient({
      object_type: "PROG",
      object_name: "ZFOO",
      versions: [{ version_type: "REPS", part: "", version_no: "00000", current: true, request: "DEVK1", author: "U", date: "2026-11-16", time: "10:00:00" }],
    });
    const text = (await versionsTool.run({ object_type: "PROG", object_name: "ZFOO" }, ctx)).content[0]!.text;
    expect(text).toBe("PROG ZFOO · 1 version(s)\n2026-11-16  10:00:00  current  DEVK1  U  REPS");
  });

  it("says when no modifiable request holds the object", async () => {
    const { ctx } = mockClient({ mode: "object", header: {}, tasks: [], objects: [], open_requests: [] });
    const text = (await transportTool.run({ object_type: "PROG", object_name: "ZFOO" }, ctx)).content[0]!.text;
    expect(text).toBe("No modifiable request contains this object.");
  });
});
