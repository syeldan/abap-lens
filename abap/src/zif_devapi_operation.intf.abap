"! <p class="shorttext synchronized">ZDEVAPI operation contract</p>
"! One implementing class per operation id (e.g. ZCL_DEVAPI_OP_SOURCE = 'source.read').
"! Classes are registered statically in ZCL_DEVAPI_ROUTER; never instantiated by name from input.
"!
"! The handler has already done, before EXECUTE is called:
"!   - JSON envelope parsing and identifier validation (operation, object_type, object_name)
"!   - ZDEVAPI_CFG enabled check
"!   - AUTHORITY-CHECK OBJECT 'ZDEVAPI' with GET_ID / GET_REQUIRED_ACTVT
"! The operation itself must still do the standard check (e.g. S_DEVELOP display)
"! for the concrete object, and apply the limits in IS_CONTEXT.
INTERFACE zif_devapi_operation
  PUBLIC.

  CONSTANTS:
    BEGIN OF c_actvt,
      display TYPE activ_auth VALUE '03',
      execute TYPE activ_auth VALUE '16',
    END OF c_actvt.

  TYPES:
    BEGIN OF ty_context,
      sysid     TYPE sysysid,
      uname     TYPE syuname,
      max_rows  TYPE i,  " from ZDEVAPI_CFG; 0 = operation default
      max_lines TYPE i,  " from ZDEVAPI_CFG; 0 = operation default
    END OF ty_context.

  TYPES:
    BEGIN OF ty_result,
      data        TYPE REF TO data,  " payload; /UI2/CL_JSON, lower-case names
      truncated   TYPE abap_bool,
      result_size TYPE i,            " rows / lines -> ZDEVAPI_LOG-RESULT_SIZE
    END OF ty_result.

  "! Operation id, e.g. 'source.read' (also the ZDEVAPI_OP auth value and ZDEVAPI_CFG key)
  METHODS get_id
    RETURNING VALUE(rv_id) TYPE zdevapi_d_op.

  "! '03' read operations, '16' syntax/ATC/AUnit
  METHODS get_required_actvt
    RETURNING VALUE(rv_actvt) TYPE activ_auth.

  "! @parameter iv_body | Full request JSON; the operation deserializes its own "params"
  METHODS execute
    IMPORTING
      iv_body          TYPE string
      is_context       TYPE ty_context
    RETURNING
      VALUE(rs_result) TYPE ty_result
    RAISING
      zcx_devapi.

ENDINTERFACE.
