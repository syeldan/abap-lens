# ABAP Lens server (ZDEVAPI) — installation

The SAP side is a small REST service: one ICF node, one HTTP handler, one class per operation,
two tables and one authorization object. It only **reads** and **checks**. It has no operation
that writes, activates or transports anything.

Tested on SAP_BASIS 7.53 (S/4HANA 1909). It needs `/UI2/CL_JSON` and `CL_ST22_TOOLS`, which
check that both exist before installing on an older release.

---

## 1. Pull the code with abapGit

1. Create a package, e.g. `ZDEVAPI` (or `$ZDEVAPI` for a local trial).
2. abapGit → *New Online* → this repository → package from step 1 → **Pull**.
3. Activate everything. Then run ABAP Unit on the package; all tests must be green.

The repository contains these objects (folder `abap/src`, abapGit format):

| Type | Objects |
|---|---|
| Domain / data element | `ZDEVAPI_OP` (CHAR 40, lower case), `ZDEVAPI_D_OP` |
| Tables | `ZDEVAPI_CFG` (customizing, one row per operation), `ZDEVAPI_LOG` (call log, no payload stored) |
| Interface | `ZIF_DEVAPI_OPERATION` |
| Classes | `ZCL_DEVAPI_HTTP_HANDLER`, `ZCL_DEVAPI_ROUTER`, `ZCL_DEVAPI_UTIL`, `ZCX_DEVAPI`, 13 × `ZCL_DEVAPI_OP_*` |

> The `*.xml` metadata files were written for this release, not exported from a running abapGit.
> If abapGit reports a difference on the first pull, accept the system version.

## 2. Authorization field and object (manual)

1. **SU20**: create authorization field `ZDEVAPI_OP` with data element `ZDEVAPI_D_OP`.
2. **SU21**: in an object class of your choice, create authorization object **`ZDEVAPI`**:
   - Fields: `ZDEVAPI_OP`, `ACTVT`
   - Permitted activities: `03` Display, `16` Execute

The handler checks `ZDEVAPI` for every call. Each operation then also checks the standard
authorization for the concrete object (`S_DEVELOP` 03, `S_TRANSPRT` 03, or ST22's own check for dumps).
A user never sees more through ABAP Lens than in SE80 or ST22.

## 3. ICF node (manual)

SICF → `default_host/sap/bc` → *New Sub-Element* `zdevapi` (independent service):

- Handler list: `ZCL_DEVAPI_HTTP_HANDLER`
- Logon data: procedure *Standard* (no anonymous or service user), security requirement **SSL**
- Save, then *Activate Service*.

The MCP client only accepts `https://`. Check SMICM → Services for an active HTTPS port.

## 4. Role (PFCG)

| Role | `ZDEVAPI_OP` | `ACTVT` | Use |
|---|---|---|---|
| Developer (DEV, QAS) | `*` | `03`, `16` | read + syntax / ATC / ABAP Unit |
| Read only (PRD) | `*` | `03` | read only; set `"readOnly": true` in the MCP config too |

ABAP Unit (`aunit.run`) runs test code in the client where it is called. Give `16` only where
running test classes is acceptable.

## 5. Switch operations on (`ZDEVAPI_CFG`, per system)

Operations are **opt-in**: an operation runs only if its row exists with `ENABLED = X`.
A row `OPERATION = *` with `ENABLED` empty switches everything off (`/health` keeps answering).
`MAX_ROWS` / `MAX_LINES` = 0 means the operation default.

| OPERATION | ACTVT | Default limit | What it does |
|---|---|---|---|
| `object.search` | 03 | 500 hits | TADIR search with wildcards |
| `source.read` | 03 | 5,000 lines/page | Active source: PROG, INCL, CLAS (+parts), INTF, FUGR, FUNC, DDLS |
| `object.structure` | 03 | — | Class includes/methods, FUGR includes/FMs, program includes |
| `ddic.table` | 03 | 2,000 fields | Table/structure fields with includes expanded |
| `ddic.cds` | 03 | 5,000 lines | DDL source, SQL view, activation state |
| `transport.info` | 03 | 1,000 objects | Request header/tasks/objects, or open requests of an object |
| `object.versions` | 03 | 500 | Version directory (VRSD) |
| `whereused` | 03 | 200 hits | Where-used index (WBCROSSGT / CROSS / WBCROSSI) |
| `dumps.list` | 03 | 100 dumps | ST22 list for a date range (no variable values) |
| `dumps.detail` | 03 | — | One dump: error, source position, call stack |
| `syntax.check` | 16 | — | Syntax check of the active source (optionally with an override) |
| `atc.run` | 16 | — | ATC for one object (default variant = ATC customizing) |
| `aunit.run` | 16 | — | ABAP Unit for one object |

## 6. Verify

```bash
curl -sS --cacert dev.pem -u MY_USER "https://<host>:<httpsport>/sap/bc/zdevapi/health?sap-client=100"
```

Expected: `{"ok":true,"system":"<SID>","version":"0.1.0","operations":[…]}`.
A user without `ZDEVAPI` gets **403** `NOT_AUTHORIZED`. Every call leaves a row in `ZDEVAPI_LOG`
(user, operation, object, status, duration; never the response body).

Then configure the MCP side, see the main [README](../README.md).

## Request format

```
POST /sap/bc/zdevapi?sap-client=100
{"operation":"source.read","params":{"object_type":"PROG","object_name":"ZFOO"},"client_request_id":"abc-1"}

→ {"ok":true,"operation":"source.read","system":"DEV","data":{…},"truncated":false,
   "meta":{"duration_ms":9,"server_request_id":"…"}}
→ {"ok":false,"error":{"code":"NOT_FOUND","message":"…"}}      (400/403/404/405/413/500/503)
```
