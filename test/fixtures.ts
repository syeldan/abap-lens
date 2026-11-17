import { fileURLToPath } from "node:url";
import type { TeamConfig } from "../src/config.js";

/** Team config used by the tests: the shipped example conventions. */
export const TEAM: TeamConfig = {
  conventions: fileURLToPath(new URL("../examples/conventions.example.json", import.meta.url)),
};
export const PROFILE_DEFAULTS = { servicePath: "/sap/bc/zdevapi", tlsSkipHostnameCheck: false } as const;
