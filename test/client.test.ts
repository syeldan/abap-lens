import { describe, expect, it, vi } from "vitest";
import { PROFILE_DEFAULTS, TEAM } from "./fixtures.js";
import { ZdevapiClient, ZdevapiError } from "../src/client.js";
import type { Profile } from "../src/config.js";

const profile: Profile = {
  name: "dev",
  baseUrl: "https://sap.example.invalid:44300",
  client: "100",
  user: "TESTUSER",
  password: "s3cret",
  allowExecute: true, ...PROFILE_DEFAULTS,
};

function jsonResponse(status: number, body: unknown): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "content-type": "application/json; charset=utf-8" },
  });
}

function makeClient(fetchImpl: typeof fetch, maxResponseBytes?: number) {
  return new ZdevapiClient(profile, { fetchImpl, maxResponseBytes, uuid: () => "req-1" });
}

describe("ZdevapiClient.health", () => {
  it("calls GET /health with sap-client and basic auth", async () => {
    const fetchMock = vi.fn(async () =>
      jsonResponse(200, { ok: true, system: "DEV", version: "0.1.0", operations: [] }),
    );
    const h = await makeClient(fetchMock as unknown as typeof fetch).health();
    expect(h.system).toBe("DEV");

    const [url, init] = fetchMock.mock.calls[0] as unknown as [string, RequestInit];
    expect(url).toBe("https://sap.example.invalid:44300/sap/bc/zdevapi/health?sap-client=100");
    expect(init.method).toBe("GET");
    const auth = (init.headers as Record<string, string>).Authorization;
    expect(auth).toBe("Basic " + Buffer.from("TESTUSER:s3cret").toString("base64"));
  });

  it("maps a server error envelope to ZdevapiError", async () => {
    const fetchMock = vi.fn(async () =>
      jsonResponse(403, {
        ok: false,
        operation: "health",
        error: { code: "NOT_AUTHORIZED", message: "No ZDEVAPI authorization for health" },
        meta: { server_request_id: "abc" },
      }),
    );
    await expect(makeClient(fetchMock as unknown as typeof fetch).health()).rejects.toMatchObject({
      code: "NOT_AUTHORIZED",
      httpStatus: 403,
      serverRequestId: "abc",
      clientRequestId: "req-1",
    });
  });

  it("maps 401 HTML logon page to UNAUTHENTICATED", async () => {
    const fetchMock = vi.fn(async () => new Response("<html>logon</html>", { status: 401 }));
    await expect(makeClient(fetchMock as unknown as typeof fetch).health()).rejects.toMatchObject({
      code: "UNAUTHENTICATED",
    });
  });

  it("maps a non-JSON 200 to BAD_RESPONSE", async () => {
    const fetchMock = vi.fn(async () => new Response("<html/>", { status: 200 }));
    await expect(makeClient(fetchMock as unknown as typeof fetch).health()).rejects.toMatchObject({
      code: "BAD_RESPONSE",
    });
  });

  it("maps a timeout to TIMEOUT", async () => {
    const fetchMock = vi.fn(async () => {
      throw Object.assign(new Error("timed out"), { name: "TimeoutError" });
    });
    await expect(makeClient(fetchMock as unknown as typeof fetch).health()).rejects.toMatchObject({
      code: "TIMEOUT",
    });
  });

  it("maps a network failure without leaking credentials", async () => {
    const fetchMock = vi.fn(async () => {
      throw Object.assign(new TypeError("fetch failed"), { cause: { code: "ECONNREFUSED" } });
    });
    const err = await makeClient(fetchMock as unknown as typeof fetch)
      .health()
      .catch((e: unknown) => e as ZdevapiError);
    expect(err.code).toBe("NETWORK");
    expect(err.message).toContain("ECONNREFUSED");
    expect(err.message).not.toContain("s3cret");
  });

  it("stops reading above the response cap", async () => {
    const big = { ok: true, system: "DEV", version: "0.1.0", operations: ["x".repeat(5000)] };
    const fetchMock = vi.fn(async () => jsonResponse(200, big));
    await expect(makeClient(fetchMock as unknown as typeof fetch, 1024).health()).rejects.toMatchObject({
      code: "RESPONSE_TOO_LARGE",
    });
  });
});

describe("ZdevapiClient.call", () => {
  it("POSTs the envelope with client_request_id", async () => {
    const fetchMock = vi.fn(async () =>
      jsonResponse(200, {
        ok: true,
        operation: "source.read",
        system: "DEV",
        data: { lines: ["REPORT z."] },
        truncated: false,
        meta: { duration_ms: 3, server_request_id: "abc" },
      }),
    );
    const res = await makeClient(fetchMock as unknown as typeof fetch).call("source.read", {
      object_type: "PROG",
      object_name: "ZTEST",
    });
    expect(res.data).toEqual({ lines: ["REPORT z."] });

    const [url, init] = fetchMock.mock.calls[0] as unknown as [string, RequestInit];
    expect(url).toBe("https://sap.example.invalid:44300/sap/bc/zdevapi?sap-client=100");
    expect(init.method).toBe("POST");
    expect(JSON.parse(init.body as string)).toEqual({
      operation: "source.read",
      params: { object_type: "PROG", object_name: "ZTEST" },
      client_request_id: "req-1",
    });
  });
});
