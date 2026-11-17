"! <p class="shorttext synchronized">ZDEVAPI shared helpers for operations</p>
"! Request parsing, identifier validation, TADIR lookup, S_DEVELOP display check,
"! limits and line paging. No operation logic here.
CLASS zcl_devapi_util DEFINITION
  PUBLIC
  FINAL
  CREATE PRIVATE.

  PUBLIC SECTION.
    "! Repository object name
    CONSTANTS c_name_regex TYPE string VALUE `[A-Z0-9_/]{1,40}`.
    CONSTANTS c_like_escape TYPE c LENGTH 1 VALUE '#'.

    "! Deserializes the full request body into CS_REQUEST (a structure with component PARAMS)
    CLASS-METHODS parse_request
      IMPORTING iv_body    TYPE string
      CHANGING  cs_request TYPE any
      RAISING   zcx_devapi.

    "! Upper-cases and validates a repository name; raises BAD_REQUEST if empty/invalid
    CLASS-METHODS require_name
      IMPORTING iv_value       TYPE csequence
                iv_param       TYPE csequence
      RETURNING VALUE(rv_name) TYPE string
      RAISING   zcx_devapi.

    "! TADIR R3TR entry -> package; raises NOT_FOUND
    CLASS-METHODS get_package
      IMPORTING iv_object          TYPE csequence
                iv_obj_name        TYPE csequence
      RETURNING VALUE(rv_devclass) TYPE devclass
      RAISING   zcx_devapi.

    "! S_DEVELOP display (03) for a TADIR object, as SE80/SE11 would check it
    CLASS-METHODS is_display_allowed
      IMPORTING iv_objtype   TYPE csequence
                iv_objname   TYPE csequence
                iv_devclass  TYPE devclass
      RETURNING VALUE(rv_ok) TYPE abap_bool.

    "! Same as IS_DISPLAY_ALLOWED, raises NOT_AUTHORIZED
    CLASS-METHODS check_display
      IMPORTING iv_objtype  TYPE csequence
                iv_objname  TYPE csequence
                iv_devclass TYPE devclass
      RAISING   zcx_devapi.

    "! Requested limit, capped by ZDEVAPI_CFG; 0 means "use the default/cap"
    CLASS-METHODS effective_limit
      IMPORTING iv_requested    TYPE i
                iv_configured   TYPE i
                iv_default      TYPE i
      RETURNING VALUE(rv_limit) TYPE i.

    "! Splits text on CRLF / LF (DDL sources are stored as one string)
    CLASS-METHODS split_lines
      IMPORTING iv_text         TYPE string
      RETURNING VALUE(rt_lines) TYPE string_table.

    "! Cuts the trailing /*+[internal] {...}*/ block SAP appends to DDDDLSRC-SOURCE
    "! (BASEINFO; ADT/Eclipse hide it) and the line breaks before it
    CLASS-METHODS strip_ddl_internal
      IMPORTING iv_source        TYPE string
      RETURNING VALUE(rv_source) TYPE string.

    "! Returns lines [iv_start, iv_start + iv_max - 1]; ev_truncated if more follow
    CLASS-METHODS page_lines
      IMPORTING it_lines     TYPE string_table
                iv_start     TYPE i
                iv_max       TYPE i
      EXPORTING et_lines     TYPE string_table
                ev_truncated TYPE abap_bool.

    "! Search pattern with * -> LIKE pattern with % and escaped _
    CLASS-METHODS to_like_pattern
      IMPORTING iv_pattern     TYPE csequence
      RETURNING VALUE(rv_like) TYPE string.

    "! Escapes LIKE wildcards in a literal prefix
    CLASS-METHODS escape_like
      IMPORTING iv_value       TYPE csequence
      RETURNING VALUE(rv_like) TYPE string.

    "! Function group of a FUGR include (LZFOOU01 -> ZFOO, /NS/LFOOF01 -> /NS/FOO); '' if not one
    CLASS-METHODS fugr_of_include
      IMPORTING iv_include     TYPE csequence
      RETURNING VALUE(rv_fugr) TYPE string.

    "! Main program of a function group (ZFOO -> SAPLZFOO, /NS/FOO -> /NS/SAPLFOO)
    CLASS-METHODS fugr_main_program
      IMPORTING iv_fugr        TYPE csequence
      RETURNING VALUE(rv_prog) TYPE string.

    "! Function group of a main program (SAPLZFOO -> ZFOO); '' if not one
    CLASS-METHODS fugr_of_main_program
      IMPORTING iv_prog        TYPE csequence
      RETURNING VALUE(rv_fugr) TYPE string.

    "! Include name of a function module (TFDIR-PNAME + TFDIR-INCLUDE -> LZFOOU01)
    CLASS-METHODS function_include
      IMPORTING iv_pname          TYPE csequence
                iv_include        TYPE csequence
      RETURNING VALUE(rv_include) TYPE string.

    "! ISO date (YYYY-MM-DD) or '' for an initial date
    CLASS-METHODS iso_date
      IMPORTING iv_date        TYPE d
      RETURNING VALUE(rv_date) TYPE string.

    CLASS-METHODS iso_time
      IMPORTING iv_time        TYPE t
      RETURNING VALUE(rv_time) TYPE string.

    CLASS-METHODS raise_bad_request
      IMPORTING iv_message TYPE csequence
      RAISING   zcx_devapi.

    CLASS-METHODS raise_not_found
      IMPORTING iv_message TYPE csequence
      RAISING   zcx_devapi.

  PRIVATE SECTION.
    "! Splits '/NS/REST' into '/NS/' and 'REST'
    CLASS-METHODS split_namespace
      IMPORTING iv_name      TYPE csequence
      EXPORTING ev_namespace TYPE string
                ev_rest      TYPE string.

ENDCLASS.



CLASS zcl_devapi_util IMPLEMENTATION.

  METHOD parse_request.
    TRY.
        /ui2/cl_json=>deserialize( EXPORTING json        = iv_body
                                             pretty_name = /ui2/cl_json=>pretty_mode-low_case
                                   CHANGING  data        = cs_request ).
      CATCH cx_root.
        raise_bad_request( `Invalid "params"` ).
    ENDTRY.
  ENDMETHOD.


  METHOD require_name.
    rv_name = to_upper( condense( iv_value ) ).
    IF rv_name IS INITIAL.
      raise_bad_request( |Missing "{ iv_param }"| ).
    ENDIF.
    IF NOT matches( val = rv_name regex = c_name_regex ).
      raise_bad_request( |Invalid "{ iv_param }" (allowed: A-Z 0-9 _ /, max 40)| ).
    ENDIF.
  ENDMETHOD.


  METHOD get_package.
    DATA lv_object TYPE trobjtype.
    DATA lv_name   TYPE sobj_name.
    lv_object = iv_object.
    lv_name   = iv_obj_name.
    SELECT SINGLE devclass FROM tadir
      WHERE pgmid = 'R3TR' AND object = @lv_object AND obj_name = @lv_name
      INTO @rv_devclass.
    IF sy-subrc <> 0.
      raise_not_found( |{ iv_object } { iv_obj_name } not found| ).
    ENDIF.
  ENDMETHOD.


  METHOD is_display_allowed.
    DATA lv_objtype TYPE trobjtype.
    DATA lv_objname TYPE sobj_name.
    lv_objtype = iv_objtype.
    lv_objname = iv_objname.
    AUTHORITY-CHECK OBJECT 'S_DEVELOP'
      ID 'DEVCLASS' FIELD iv_devclass
      ID 'OBJTYPE'  FIELD lv_objtype
      ID 'OBJNAME'  FIELD lv_objname
      ID 'P_GROUP'  DUMMY
      ID 'ACTVT'    FIELD '03'.
    rv_ok = xsdbool( sy-subrc = 0 ).
  ENDMETHOD.


  METHOD check_display.
    IF is_display_allowed( iv_objtype = iv_objtype iv_objname = iv_objname iv_devclass = iv_devclass ) = abap_false.
      RAISE EXCEPTION TYPE zcx_devapi
        EXPORTING
          iv_code    = zcx_devapi=>c_code-not_authorized
          iv_message = |No S_DEVELOP display authorization for { iv_objtype } { iv_objname }|.
    ENDIF.
  ENDMETHOD.


  METHOD effective_limit.
    DATA(lv_cap) = COND i( WHEN iv_configured > 0 THEN iv_configured ELSE iv_default ).
    rv_limit = COND i( WHEN iv_requested > 0 AND iv_requested < lv_cap THEN iv_requested ELSE lv_cap ).
  ENDMETHOD.


  METHOD split_lines.
    IF iv_text IS INITIAL.
      RETURN.
    ENDIF.
    DATA(lv_text) = replace( val = iv_text sub = cl_abap_char_utilities=>cr_lf
                             with = cl_abap_char_utilities=>newline occ = 0 ).
    SPLIT lv_text AT cl_abap_char_utilities=>newline INTO TABLE rt_lines.
  ENDMETHOD.


  METHOD strip_ddl_internal.
    rv_source = iv_source.
    DATA(lv_pos) = find( val = iv_source sub = `/*+[internal]` occ = -1 ).
    IF lv_pos < 0.
      RETURN.
    ENDIF.
    rv_source = substring( val = iv_source len = lv_pos ).
    rv_source = replace( val = rv_source regex = `\s+$` with = `` ).
  ENDMETHOD.


  METHOD page_lines.
    CLEAR: et_lines, ev_truncated.
    DATA(lv_total) = lines( it_lines ).
    DATA(lv_from)  = COND i( WHEN iv_start > 0 THEN iv_start ELSE 1 ).
    IF lv_from > lv_total OR iv_max <= 0.
      RETURN.
    ENDIF.
    DATA(lv_to) = lv_from + iv_max - 1.
    IF lv_to < lv_total.
      ev_truncated = abap_true.
    ELSE.
      lv_to = lv_total.
    ENDIF.
    APPEND LINES OF it_lines FROM lv_from TO lv_to TO et_lines.
  ENDMETHOD.


  METHOD to_like_pattern.
    rv_like = escape_like( to_upper( condense( iv_pattern ) ) ).
    REPLACE ALL OCCURRENCES OF `*` IN rv_like WITH `%`.
  ENDMETHOD.


  METHOD escape_like.
    rv_like = iv_value.
    REPLACE ALL OCCURRENCES OF c_like_escape IN rv_like WITH |{ c_like_escape }{ c_like_escape }|.
    REPLACE ALL OCCURRENCES OF `_` IN rv_like WITH |{ c_like_escape }_|.
    REPLACE ALL OCCURRENCES OF `%` IN rv_like WITH |{ c_like_escape }%|.
  ENDMETHOD.


  METHOD fugr_of_include.
    " FUGR includes: [/NS/]L<group><3-character suffix>, e.g. LZFOOTOP, LZFOOU01, LZFOOF01
    split_namespace( EXPORTING iv_name = to_upper( iv_include ) IMPORTING ev_namespace = DATA(lv_ns) ev_rest = DATA(lv_rest) ).
    DATA(lv_len) = strlen( lv_rest ).
    IF lv_len < 5 OR lv_rest(1) <> 'L'.
      RETURN.
    ENDIF.
    DATA(lv_group_len) = lv_len - 4.
    rv_fugr = lv_ns && substring( val = lv_rest off = 1 len = lv_group_len ).
  ENDMETHOD.


  METHOD fugr_main_program.
    split_namespace( EXPORTING iv_name = to_upper( iv_fugr ) IMPORTING ev_namespace = DATA(lv_ns) ev_rest = DATA(lv_rest) ).
    rv_prog = |{ lv_ns }SAPL{ lv_rest }|.
  ENDMETHOD.


  METHOD fugr_of_main_program.
    split_namespace( EXPORTING iv_name = to_upper( iv_prog ) IMPORTING ev_namespace = DATA(lv_ns) ev_rest = DATA(lv_rest) ).
    IF strlen( lv_rest ) > 4 AND lv_rest(4) = 'SAPL'.
      rv_fugr = lv_ns && substring( val = lv_rest off = 4 ).
    ENDIF.
  ENDMETHOD.


  METHOD function_include.
    DATA(lv_fugr) = fugr_of_main_program( iv_pname ).
    split_namespace( EXPORTING iv_name = lv_fugr IMPORTING ev_namespace = DATA(lv_ns) ev_rest = DATA(lv_rest) ).
    rv_include = |{ lv_ns }L{ lv_rest }U{ iv_include }|.
  ENDMETHOD.


  METHOD split_namespace.
    CLEAR: ev_namespace, ev_rest.
    DATA(lv_name) = CONV string( iv_name ).
    IF strlen( lv_name ) > 1 AND lv_name(1) = '/'.
      DATA(lv_end) = find( val = lv_name sub = `/` off = 1 ).
      IF lv_end > 0.
        ev_namespace = substring( val = lv_name len = lv_end + 1 ).
        ev_rest      = substring( val = lv_name off = lv_end + 1 ).
        RETURN.
      ENDIF.
    ENDIF.
    ev_rest = lv_name.
  ENDMETHOD.


  METHOD iso_date.
    IF iv_date IS NOT INITIAL AND iv_date <> '00000000'.
      rv_date = |{ iv_date+0(4) }-{ iv_date+4(2) }-{ iv_date+6(2) }|.
    ENDIF.
  ENDMETHOD.


  METHOD iso_time.
    rv_time = |{ iv_time+0(2) }:{ iv_time+2(2) }:{ iv_time+4(2) }|.
  ENDMETHOD.


  METHOD raise_bad_request.
    RAISE EXCEPTION TYPE zcx_devapi
      EXPORTING
        iv_code    = zcx_devapi=>c_code-bad_request
        iv_message = iv_message.
  ENDMETHOD.


  METHOD raise_not_found.
    RAISE EXCEPTION TYPE zcx_devapi
      EXPORTING
        iv_code    = zcx_devapi=>c_code-not_found
        iv_message = iv_message.
  ENDMETHOD.

ENDCLASS.

