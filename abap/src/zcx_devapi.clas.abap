"! <p class="shorttext synchronized">ZDEVAPI typed error (code + HTTP status)</p>
"! Every error that leaves an operation is a ZCX_DEVAPI. The HTTP handler turns it into
"! the JSON error envelope { ok:false, error:{ code, message } } with the mapped status.
CLASS zcx_devapi DEFINITION
  PUBLIC
  INHERITING FROM cx_static_check
  FINAL
  CREATE PUBLIC.

  PUBLIC SECTION.
    TYPES ty_code TYPE c LENGTH 30.

    CONSTANTS:
      BEGIN OF c_code,
        bad_request        TYPE ty_code VALUE 'BAD_REQUEST',
        unknown_operation  TYPE ty_code VALUE 'UNKNOWN_OPERATION',
        not_authorized     TYPE ty_code VALUE 'NOT_AUTHORIZED',
        not_found          TYPE ty_code VALUE 'NOT_FOUND',
        method_not_allowed TYPE ty_code VALUE 'METHOD_NOT_ALLOWED',
        limit_exceeded     TYPE ty_code VALUE 'LIMIT_EXCEEDED',
        disabled           TYPE ty_code VALUE 'DISABLED',
        internal           TYPE ty_code VALUE 'INTERNAL',
      END OF c_code.

    DATA mv_code TYPE ty_code READ-ONLY.
    DATA mv_message TYPE string READ-ONLY.
    DATA mv_http_status TYPE i READ-ONLY.

    METHODS constructor
      IMPORTING
        textid     LIKE textid OPTIONAL
        previous   LIKE previous OPTIONAL
        iv_code    TYPE ty_code DEFAULT c_code-internal
        iv_message TYPE csequence OPTIONAL.

    "! HTTP status for an error code (405 for rejected methods)
    CLASS-METHODS status_for_code
      IMPORTING iv_code          TYPE ty_code
      RETURNING VALUE(rv_status) TYPE i.

    METHODS get_text REDEFINITION.

ENDCLASS.



CLASS zcx_devapi IMPLEMENTATION.

  METHOD constructor ##ADT_SUPPRESS_GENERATION.
    super->constructor( textid = textid previous = previous ).
    mv_code        = iv_code.
    mv_message     = iv_message.
    mv_http_status = status_for_code( iv_code ).
    IF mv_message IS INITIAL.
      mv_message = mv_code.
    ENDIF.
  ENDMETHOD.


  METHOD status_for_code.
    CASE iv_code.
      WHEN c_code-bad_request OR c_code-unknown_operation.
        rv_status = 400.
      WHEN c_code-not_authorized.
        rv_status = 403.
      WHEN c_code-not_found.
        rv_status = 404.
      WHEN c_code-method_not_allowed.
        rv_status = 405.
      WHEN c_code-limit_exceeded.
        rv_status = 413.
      WHEN c_code-disabled.
        rv_status = 503.
      WHEN OTHERS.
        rv_status = 500.
    ENDCASE.
  ENDMETHOD.


  METHOD get_text.
    result = mv_message.
  ENDMETHOD.

ENDCLASS.

