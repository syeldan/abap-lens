/**
 * HTTP client for the ZDEVAPI ICF service (default path /sap/bc/zdevapi).
 * - Basic auth over HTTPS, sap-client as URL parameter
 * - per-call timeout, response size cap, client_request_id for ZDEVAPI_LOG correlation
 * - never puts credentials or response bodies into error messages
 */
import { randomUUID } from "node:crypto";
import type { Profile } from "./config.js";

export const DEFAULT_TIMEOUT_MS = 30_000;
export const LONG_TIMEOUT_MS = 120_000;
export const DEFAULT_MAX_RESPONSE_BYTES = 2 * 1024 * 1024;

export interface HealthResponse {
  ok: true;
  system: string;
  version: string;
  operations: string[];
}

export interface OperationSuccess<T = unknown> {
  ok: true;
  operation: string;
  system: string;
  data: T;
  truncated: boolean;
  meta: { duration_ms: number; server_request_id: string };
}

/** Server error codes plus client-side ones. */
export type ErrorCode =
  | "BAD_REQUEST"
  | "UNKNOWN_OPERATION"
  | "NOT_AUTHORIZED"
  | "NOT_FOUND"
  | "METHOD_NOT_ALLOWED"
  | "LIMIT_EXCEEDED"
  | "DISABLED"
  | "INTERNAL"
  | "UNAUTHENTICATED"
  | "TIMEOUT"
  | "NETWORK"
  | "RESPONSE_TOO_LARGE"
  | "BAD_RESPONSE";

export class ZdevapiError extends Error {
  constructor(
    public readonly code: ErrorCode | string,
    message: string,
    public readonly httpStatus?: number,
    public readonly clientRequestId?: string,
    public readonly serverRequestId?: string,
  ) {
    super(message);
    this.name = "ZdevapiError";
  }
}

export interface ClientOptions {
  fetchImpl?: typeof fetch;
  maxResponseBytes?: number;
  uuid?: () => string;
}

export interface CallOptions {
  timeoutMs?: number;
}

export class ZdevapiClient {
  private readonly fetchImpl: typeof fetch;
  private readonly maxResponseBytes: number;
  private readonly uuid: () => string;
  private readonly authHeader: string;

  constructor(
    private readonly profile: Profile,
    options: ClientOptions = {},
  ) {
    this.fetchImpl = options.fetchImpl ?? fetch;
    this.maxResponseBytes = options.maxResponseBytes ?? DEFAULT_MAX_RESPONSE_BYTES;
    this.uuid = options.uuid ?? randomUUID;
    this.authHeader =
      "Basic " + Buffer.from(`${profile.user}:${profile.password}`, "utf8").toString("base64");
  }

  async health(options: CallOptions = {}): Promise<HealthResponse> {
    const { body } = await this.request("GET", "/health", undefined, this.uuid(), options);
    const health = body as Partial<HealthResponse>;
    if (typeof health.system !== "string" || !Array.isArray(health.operations)) {
      throw new ZdevapiError("BAD_RESPONSE", "Health response has an unexpected shape");
    }
    return health as HealthResponse;
  }

  async call<T = unknown>(
    operation: string,
    params: Record<string, unknown>,
    options: CallOptions = {},
  ): Promise<OperationSuccess<T>> {
    const clientRequestId = this.uuid();
    const payload = JSON.stringify({ operation, params, client_request_id: clientRequestId });
    const { body } = await this.request("POST", "", payload, clientRequestId, options);
    return body as OperationSuccess<T>;
  }

  private url(path: string): string {
    const u = new URL(`${this.profile.servicePath}${path}`, this.profile.baseUrl);
    u.searchParams.set("sap-client", this.profile.client);
    return u.toString();
  }

  private async request(
    method: "GET" | "POST",
    path: string,
    payload: string | undefined,
    clientRequestId: string,
    options: CallOptions,
  ): Promise<{ status: number; body: unknown }> {
    const timeoutMs = options.timeoutMs ?? DEFAULT_TIMEOUT_MS;
    const headers: Record<string, string> = {
      Authorization: this.authHeader,
      Accept: "application/json",
    };
    if (payload !== undefined) headers["Content-Type"] = "application/json; charset=utf-8";

    let res: Response;
    try {
      res = await this.fetchImpl(this.url(path), {
        method,
        headers,
        body: payload,
        signal: AbortSignal.timeout(timeoutMs),
        redirect: "manual",
      });
    } catch (err) {
      const name = (err as { name?: string }).name;
      if (name === "TimeoutError" || name === "AbortError") {
        throw new ZdevapiError("TIMEOUT", `No answer within ${timeoutMs} ms`, undefined, clientRequestId);
      }
      // Only the error class/cause code: undici messages can contain the URL but never credentials.
      const cause = (err as { cause?: { code?: string } }).cause?.code;
      throw new ZdevapiError(
        "NETWORK",
        `Connection failed${cause ? ` (${cause})` : ""}`,
        undefined,
        clientRequestId,
      );
    }

    const text = await readCapped(res, this.maxResponseBytes, clientRequestId);

    if (res.status === 401) {
      throw new ZdevapiError("UNAUTHENTICATED", "SAP logon failed (401). Check user/password.", 401, clientRequestId);
    }

    let body: unknown;
    try {
      body = JSON.parse(text);
    } catch {
      throw new ZdevapiError(
        "BAD_RESPONSE",
        `HTTP ${res.status}: response is not JSON (is the ICF node ${this.profile.servicePath} active?)`,
        res.status,
        clientRequestId,
      );
    }

    const envelope = body as {
      ok?: boolean;
      error?: { code?: string; message?: string };
      meta?: { server_request_id?: string };
    };
    if (envelope.ok !== true) {
      throw new ZdevapiError(
        envelope.error?.code ?? "BAD_RESPONSE",
        envelope.error?.message ?? `HTTP ${res.status} without error details`,
        res.status,
        clientRequestId,
        envelope.meta?.server_request_id,
      );
    }
    return { status: res.status, body };
  }
}

async function readCapped(res: Response, maxBytes: number, clientRequestId: string): Promise<string> {
  const declared = Number(res.headers.get("content-length") ?? "0");
  if (declared > maxBytes) {
    await res.body?.cancel();
    throw tooLarge(maxBytes, clientRequestId);
  }
  if (!res.body) return "";
  const reader = res.body.getReader();
  const chunks: Uint8Array[] = [];
  let total = 0;
  for (;;) {
    const { done, value } = await reader.read();
    if (done) break;
    total += value.byteLength;
    if (total > maxBytes) {
      await reader.cancel();
      throw tooLarge(maxBytes, clientRequestId);
    }
    chunks.push(value);
  }
  return Buffer.concat(chunks).toString("utf8");
}

function tooLarge(maxBytes: number, clientRequestId: string): ZdevapiError {
  return new ZdevapiError(
    "RESPONSE_TOO_LARGE",
    `Response larger than ${Math.round(maxBytes / 1024)} KB. Narrow the request (smaller max_lines / max, or a start_line page).`,
    undefined,
    clientRequestId,
  );
}
