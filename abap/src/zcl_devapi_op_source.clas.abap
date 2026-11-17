"! <p class="shorttext synchronized">ZDEVAPI source.read - active source of an object</p>
"! PROG/INCL: READ REPORT. CLAS/INTF main: CL_OO_FACTORY clif source (same text as ADT/SE24
"! source-based editor); CLAS local parts: class includes. FUGR: main program or one of its
"! includes. FUNC: its include. DDLS: DDDDLSRC. Only the active version is returned.
CLASS zcl_devapi_op_source DEFINITION
  PUBLIC
  FINAL
  CREATE PUBLIC.

  PUBLIC SECTION.
    INTERFACES zif_devapi_operation.

    CONSTANTS c_id TYPE zdevapi_d_op VALUE 'source.read'.
    CONSTANTS c_default_max_lines TYPE i VALUE 5000.

  PRIVATE SECTION.
    TYPES:
      BEGIN OF ty_params,
        object_type TYPE string,
        object_name TYPE string,
        part        TYPE string,
        start_line  TYPE i,
        max_lines   TYPE i,
      END OF ty_params,
      BEGIN OF ty_request,
        params TYPE ty_params,
      END OF ty_request,
      BEGIN OF ty_data,
        object_type  TYPE string,
        object_name  TYPE string,
        part         TYPE string,
        include_name TYPE string,
        total_lines  TYPE i,
        start_line   TYPE i,
        lines        TYPE string_table,
      END OF ty_data.

    "! Fills ev_include and et_lines (full source) for the requested object/part
    METHODS read_program
      IMPORTING iv_name    TYPE string
      EXPORTING ev_include TYPE string
                et_lines   TYPE string_table
      RAISING   zcx_devapi.

    METHODS read_clif
      IMPORTING iv_type    TYPE string
                iv_name    TYPE string
                iv_part    TYPE string
      EXPORTING ev_include TYPE string
                et_lines   TYPE string_table
      RAISING   zcx_devapi.

    METHODS read_fugr
      IMPORTING iv_name    TYPE string
                iv_part    TYPE string
      EXPORTING ev_include TYPE string
                et_lines   TYPE string_table
      RAISING   zcx_devapi.

    METHODS read_func
      IMPORTING iv_name    TYPE string
      EXPORTING ev_include TYPE string
                et_lines   TYPE string_table
      RAISING   zcx_devapi.

    METHODS read_ddls
      IMPORTING iv_name    TYPE string
      EXPORTING ev_include TYPE string
                et_lines   TYPE string_table
      RAISING   zcx_devapi.

    "! READ REPORT ... STATE 'A'; iv_optional: missing include = empty source instead of NOT_FOUND
    METHODS read_report
      IMPORTING iv_program      TYPE csequence
                iv_optional     TYPE abap_bool DEFAULT abap_false
      RETURNING VALUE(rt_lines) TYPE string_table
      RAISING   zcx_devapi.

    "! Index of the 'CLASS name IMPLEMENTATION' line in a class main source (0 = none)
    CLASS-METHODS find_implementation_line
      IMPORTING it_lines       TYPE string_table
                iv_class       TYPE string
      RETURNING VALUE(rv_line) TYPE i.

ENDCLASS.



CLASS zcl_devapi_op_source IMPLEMENTATION.

  METHOD zif_devapi_operation~get_id.
    rv_id = c_id.
  ENDMETHOD.


  METHOD zif_devapi_operation~get_required_actvt.
    rv_actvt = zif_devapi_operation=>c_actvt-display.
  ENDMETHOD.


  METHOD zif_devapi_operation~execute.
    DATA ls_request TYPE ty_request.
    zcl_devapi_util=>parse_request( EXPORTING iv_body = iv_body CHANGING cs_request = ls_request ).

    DATA(lv_type) = to_upper( condense( ls_request-params-object_type ) ).
    DATA(lv_name) = zcl_devapi_util=>require_name( iv_value = ls_request-params-object_name iv_param = `object_name` ).
    DATA(lv_part) = to_lower( condense( ls_request-params-part ) ).

    DATA lt_all TYPE string_table.
    DATA lv_include TYPE string.

    CASE lv_type.
      WHEN 'PROG' OR 'INCL'.
        read_program( EXPORTING iv_name = lv_name IMPORTING ev_include = lv_include et_lines = lt_all ).
      WHEN 'CLAS' OR 'INTF'.
        read_clif( EXPORTING iv_type = lv_type iv_name = lv_name iv_part = lv_part
                   IMPORTING ev_include = lv_include et_lines = lt_all ).
      WHEN 'FUGR'.
        read_fugr( EXPORTING iv_name = lv_name iv_part = ls_request-params-part
                   IMPORTING ev_include = lv_include et_lines = lt_all ).
      WHEN 'FUNC'.
        read_func( EXPORTING iv_name = lv_name IMPORTING ev_include = lv_include et_lines = lt_all ).
      WHEN 'DDLS'.
        read_ddls( EXPORTING iv_name = lv_name IMPORTING ev_include = lv_include et_lines = lt_all ).
      WHEN ''.
        zcl_devapi_util=>raise_bad_request( `Missing "object_type"` ).
      WHEN OTHERS.
        zcl_devapi_util=>raise_bad_request(
          |{ lv_type } has no source. Use ddic.table for TABL; source.read supports PROG, INCL, CLAS, INTF, FUGR, FUNC, DDLS| ).
    ENDCASE.

    DATA(lv_start) = COND i( WHEN ls_request-params-start_line > 0 THEN ls_request-params-start_line ELSE 1 ).
    DATA(lv_max)   = zcl_devapi_util=>effective_limit( iv_requested  = ls_request-params-max_lines
                                                      iv_configured = is_context-max_lines
                                                      iv_default    = c_default_max_lines ).

    DATA(lr_data) = NEW ty_data( object_type  = lv_type
                                 object_name  = lv_name
                                 part         = lv_part
                                 include_name = lv_include
                                 total_lines  = lines( lt_all )
                                 start_line   = lv_start ).
    zcl_devapi_util=>page_lines( EXPORTING it_lines     = lt_all
                                           iv_start     = lv_start
                                           iv_max       = lv_max
                                 IMPORTING et_lines     = lr_data->lines
                                           ev_truncated = rs_result-truncated ).

    rs_result-data        = lr_data.
    rs_result-result_size = lines( lr_data->lines ).
  ENDMETHOD.


  METHOD read_program.
    SELECT SINGLE subc FROM trdir WHERE name = @iv_name INTO @DATA(lv_subc).
    IF sy-subrc <> 0.
      zcl_devapi_util=>raise_not_found( |Program { iv_name } not found| ).
    ENDIF.

    " Owner for S_DEVELOP: the program itself, or the function group of a FUGR include
    DATA lv_devclass TYPE devclass.
    SELECT SINGLE devclass FROM tadir
      WHERE pgmid = 'R3TR' AND object = 'PROG' AND obj_name = @iv_name
      INTO @lv_devclass.
    IF sy-subrc = 0.
      zcl_devapi_util=>check_display( iv_objtype = 'PROG' iv_objname = iv_name iv_devclass = lv_devclass ).
    ELSE.
      DATA(lv_fugr) = zcl_devapi_util=>fugr_of_include( iv_name ).
      IF lv_fugr IS INITIAL.
        zcl_devapi_util=>raise_not_found( |{ iv_name } has no TADIR entry (class include? use CLAS + part)| ).
      ENDIF.
      lv_devclass = zcl_devapi_util=>get_package( iv_object = 'FUGR' iv_obj_name = lv_fugr ).
      zcl_devapi_util=>check_display( iv_objtype = 'FUGR' iv_objname = lv_fugr iv_devclass = lv_devclass ).
    ENDIF.

    ev_include = iv_name.
    et_lines   = read_report( iv_name ).
  ENDMETHOD.


  METHOD read_clif.
    DATA(lv_devclass) = zcl_devapi_util=>get_package( iv_object = iv_type iv_obj_name = iv_name ).
    zcl_devapi_util=>check_display( iv_objtype = iv_type iv_objname = iv_name iv_devclass = lv_devclass ).

    DATA lv_clsname TYPE seoclsname.
    lv_clsname = iv_name.
    DATA(lv_part) = COND string( WHEN iv_part IS INITIAL THEN `main` ELSE iv_part ).

    IF iv_type = 'INTF' AND lv_part <> `main`.
      zcl_devapi_util=>raise_bad_request( `Interfaces only have part "main"` ).
    ENDIF.

    CASE lv_part.
      WHEN `main` OR `definition` OR `implementation`.
        DATA lt_source TYPE rswsourcet.
        TRY.
            cl_oo_factory=>create_instance( )->create_clif_source(
              clif_name = lv_clsname
              version   = if_oo_clif_source=>co_version_active )->get_source( IMPORTING source = lt_source ).
          CATCH cx_oo_clif_not_exists.
            zcl_devapi_util=>raise_not_found( |{ iv_type } { iv_name } has no active version| ).
        ENDTRY.
        ev_include = COND #( WHEN iv_type = 'INTF'
                             THEN cl_oo_classname_service=>get_intfsec_name( lv_clsname )
                             ELSE cl_oo_classname_service=>get_classpool_name( lv_clsname ) ).

        IF lv_part = `main`.
          et_lines = lt_source.
          RETURN.
        ENDIF.
        DATA(lv_impl) = find_implementation_line( it_lines = lt_source iv_class = iv_name ).
        IF lv_impl = 0.
          zcl_devapi_util=>raise_not_found( |CLASS { iv_name } IMPLEMENTATION not found in source| ).
        ENDIF.
        IF lv_part = `definition`.
          DATA(lv_last_def) = lv_impl - 1.
          APPEND LINES OF lt_source TO lv_last_def TO et_lines.
        ELSE.
          APPEND LINES OF lt_source FROM lv_impl TO et_lines.
        ENDIF.

      WHEN `locals_def`.
        ev_include = cl_oo_classname_service=>get_ccdef_name( lv_clsname ).
        et_lines   = read_report( iv_program = ev_include iv_optional = abap_true ).
      WHEN `locals_imp`.
        ev_include = cl_oo_classname_service=>get_ccimp_name( lv_clsname ).
        et_lines   = read_report( iv_program = ev_include iv_optional = abap_true ).
      WHEN `macros`.
        ev_include = cl_oo_classname_service=>get_ccmac_name( lv_clsname ).
        et_lines   = read_report( iv_program = ev_include iv_optional = abap_true ).
      WHEN `testclasses`.
        ev_include = cl_oo_classname_service=>get_ccau_name( lv_clsname ).
        et_lines   = read_report( iv_program = ev_include iv_optional = abap_true ).
      WHEN OTHERS.
        zcl_devapi_util=>raise_bad_request(
          `Invalid "part" (main, definition, implementation, locals_def, locals_imp, macros, testclasses)` ).
    ENDCASE.
  ENDMETHOD.


  METHOD read_fugr.
    DATA(lv_devclass) = zcl_devapi_util=>get_package( iv_object = 'FUGR' iv_obj_name = iv_name ).
    zcl_devapi_util=>check_display( iv_objtype = 'FUGR' iv_objname = iv_name iv_devclass = lv_devclass ).

    DATA(lv_main) = zcl_devapi_util=>fugr_main_program( iv_name ).
    IF iv_part IS INITIAL OR to_lower( iv_part ) = `main`.
      ev_include = lv_main.
    ELSE.
      ev_include = zcl_devapi_util=>require_name( iv_value = iv_part iv_param = `part` ).
      IF ev_include <> lv_main AND zcl_devapi_util=>fugr_of_include( ev_include ) <> iv_name.
        zcl_devapi_util=>raise_bad_request( |Include { ev_include } does not belong to function group { iv_name }| ).
      ENDIF.
    ENDIF.
    et_lines = read_report( ev_include ).
  ENDMETHOD.


  METHOD read_func.
    DATA lv_funcname TYPE tfdir-funcname.
    lv_funcname = iv_name.
    SELECT SINGLE pname, include FROM tfdir WHERE funcname = @lv_funcname INTO @DATA(ls_tfdir).
    IF sy-subrc <> 0.
      zcl_devapi_util=>raise_not_found( |Function module { iv_name } not found| ).
    ENDIF.

    DATA(lv_fugr) = zcl_devapi_util=>fugr_of_main_program( ls_tfdir-pname ).
    DATA(lv_devclass) = zcl_devapi_util=>get_package( iv_object = 'FUGR' iv_obj_name = lv_fugr ).
    zcl_devapi_util=>check_display( iv_objtype = 'FUGR' iv_objname = lv_fugr iv_devclass = lv_devclass ).

    ev_include = zcl_devapi_util=>function_include( iv_pname = ls_tfdir-pname iv_include = ls_tfdir-include ).
    et_lines   = read_report( ev_include ).
  ENDMETHOD.


  METHOD read_ddls.
    DATA(lv_devclass) = zcl_devapi_util=>get_package( iv_object = 'DDLS' iv_obj_name = iv_name ).
    zcl_devapi_util=>check_display( iv_objtype = 'DDLS' iv_objname = iv_name iv_devclass = lv_devclass ).

    DATA lv_ddlname TYPE ddddlsrc-ddlname.
    lv_ddlname = iv_name.
    SELECT SINGLE source FROM ddddlsrc
      WHERE ddlname = @lv_ddlname AND as4local = 'A'
      INTO @DATA(lv_source).
    IF sy-subrc <> 0.
      zcl_devapi_util=>raise_not_found( |DDLS { iv_name } has no active version| ).
    ENDIF.
    ev_include = iv_name.
    et_lines   = zcl_devapi_util=>split_lines( zcl_devapi_util=>strip_ddl_internal( lv_source ) ).
  ENDMETHOD.


  METHOD read_report.
    DATA lv_prog TYPE progname.
    lv_prog = iv_program.
    READ REPORT lv_prog INTO rt_lines STATE 'A'.
    IF sy-subrc <> 0.
      CLEAR rt_lines.
      IF iv_optional = abap_false.
        zcl_devapi_util=>raise_not_found( |{ iv_program } has no active source| ).
      ENDIF.
    ENDIF.
  ENDMETHOD.


  METHOD find_implementation_line.
    " Whole-line match: CLASS name IMPLEMENTATION, optionally followed by . or more
    DATA(lv_regex) = |\\s*class\\s+{ to_lower( iv_class ) }\\s+implementation([\\s.].*)?|.
    LOOP AT it_lines INTO DATA(lv_line).
      IF matches( val = to_lower( lv_line ) regex = lv_regex ).
        rv_line = sy-tabix.
        RETURN.
      ENDIF.
    ENDLOOP.
  ENDMETHOD.

ENDCLASS.

