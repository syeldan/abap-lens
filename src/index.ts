#!/usr/bin/env node
/**
 * ABAP Lens — stdio MCP server for SAP ABAP systems running the ZDEVAPI service.
 * Configuration: a JSON config file only (see README.md). No environment variables are read.
 */
import { readFileSync } from "node:fs";
import { McpServer } from "@modelcontextprotocol/sdk/server/mcp.js";
import { StdioServerTransport } from "@modelcontextprotocol/sdk/server/stdio.js";
import { Agent, fetch as undiciFetch } from "undici";
import { ZdevapiClient } from "./client.js";
import { loadConfig, parseArgs, ProfileError, type Profile } from "./config.js";
import { registerPrompts } from "./team/prompts.js";
import { registerResources } from "./team/register.js";
import { registerTools } from "./tools/index.js";

export const SERVER_NAME = "abap-lens";
export const SERVER_VERSION = "0.1.0";

/** fetch bound to a TLS agent that trusts the configured CA file. */
export function tlsFetch(profile: Profile): typeof fetch {
  if (!profile.caFile && !profile.tlsSkipHostnameCheck) return fetch;
  const agent = new Agent({
    connect: {
      ...(profile.caFile ? { ca: readFileSync(profile.caFile) } : {}),
      ...(profile.tlsSkipHostnameCheck ? { checkServerIdentity: () => undefined } : {}),
    },
  });
  return ((url: string, init: RequestInit) =>
    undiciFetch(url, { ...(init as object), dispatcher: agent } as never)) as unknown as typeof fetch;
}

async function main(): Promise<void> {
  let loaded;
  try {
    loaded = loadConfig(parseArgs(process.argv.slice(2)));
  } catch (err) {
    if (err instanceof ProfileError) {
      process.stderr.write(`${SERVER_NAME}: ${err.message}\n`);
      process.exit(1);
    }
    throw err;
  }
  const { profile, team } = loaded;

  const client = new ZdevapiClient(profile, { fetchImpl: tlsFetch(profile) });
  const server = new McpServer({ name: SERVER_NAME, version: SERVER_VERSION });
  const tools = registerTools(server, { client, profile, team });
  const resources = registerResources(server, team);
  const prompts = registerPrompts(server);

  await server.connect(new StdioServerTransport());
  // stderr only; never credentials
  process.stderr.write(
    `${SERVER_NAME} ${SERVER_VERSION}: system ${profile.name}, ${tools.length} tool(s), ${resources.length} resource(s), ${prompts.length} prompt(s)\n`,
  );
}

main().catch((err: unknown) => {
  process.stderr.write(`${SERVER_NAME}: fatal: ${(err as Error)?.message ?? String(err)}\n`);
  process.exit(1);
});
