"! <p class="shorttext synchronized">ZDEVAPI syntax.check - syntax check, optional override</p>
"! Checks the main program of the object (program, class pool, function pool).
"! With source_override the given lines replace one include in memory:
"!   SYNTAX-CHECK FOR override ... PROGRAM main REPLACING include
"! (same statement as EDITOR_SYNTAX_CHECK / SE38 "check with main program"). Nothing is saved.
"! Includes other than the replaced one are read from the database (active version).
CLASS zcl_devapi_op_syntax DEFINITION
  PUBLIC
  FINAL
  CREATE PUBLIC.

  PUBLIC SECTION.
    INTERFACES zif_devapi_operation.

    CONSTANTS c_id TYPE zdevapi_d_op VALUE 'syntax.check'.
    CONSTANTS c_max_override_lines TYPE i VALUE 50000.
    CONSTANTS c_max_messages TYPE i VALUE 200.

  PRIVATE SECTION.
    TYPES:
      BEGIN OF ty_params,
        object_type     TYPE string,
        object_name     TYPE string,
        part            TYPE string,       " CLAS: locals_def/locals_imp/macros/testclasses/
                                           "       public_section/protected_section/private_section
                                           " FUGR: include name
        method          TYPE string,       " CLAS: method whose include is replaced
        main_program    TYPE string,       " INCL: main program (default: first one in D010INC)
        source_override TYPE string_table,
      END OF ty_params,
      BEGIN OF ty_request,
        params TYPE ty_params,
      END OF ty_request,
      BEGIN OF ty_message,
        severity TYPE string,  " E / W
        include  TYPE string,
        line     TYPE i,
        column   TYPE i,
        keyword  TYPE string,
        number   TYPE string,
        text     TYPE string,
      END OF ty_message,
      ty_messages TYPE STANDARD TABLE OF ty_message WITH EMPTY KEY,
      BEGIN OF ty_data,
        object_type  TYPE string,
        object_name  TYPE string,
        main_program TYPE string,
        include      TYPE string,   " include the override replaced / that was checked
        overridden   TYPE abap_bool,
        ok           TYPE abap_bool,
        errors       TYPE i,
        warnings     TYPE i,
        messages     TYPE ty_messages,
      END OF ty_data,
      ty_msg_tab TYPE STANDARD TABLE OF rslinlmsg WITH EMPTY KEY.

    "! Main program and the include a part refers to
    METHODS resolve
      IMPORTING is_params  TYPE ty_params
                iv_type    TYPE string
                iv_name    TYPE string
      EXPORTING ev_main    TYPE progname
                ev_include TYPE progname
      RAISING   zcx_devapi.

    METHODS class_include
      IMPORTING iv_class          TYPE string
                is_params         TYPE ty_params
      RETURNING VALUE(rv_include) TYPE progname
      RAISING   zcx_devapi.

    METHODS add_messages
      IMPORTING it_msgs     TYPE ty_msg_tab
                iv_severity TYPE string
      CHANGING  ct_out      TYPE ty_messages.

ENDCLASS.



CLASS zcl_devapi_op_syntax IMPLEMENTATION.

  METHOD zif_devapi_operation~get_id.
    rv_id = c_id.
  ENDMETHOD.


  METHOD zif_devapi_operation~get_required_actvt.
    rv_actvt = zif_devapi_operation=>c_actvt-execute.
  ENDMETHOD.


  METHOD zif_devapi_operation~execute.
    DATA ls_request TYPE ty_request.
    zcl_devapi_util=>parse_request( EXPORTING iv_body = iv_body CHANGING cs_request = ls_request ).

    DATA(lv_type) = to_upper( condense( ls_request-params-object_type ) ).
    DATA(lv_name) = zcl_devapi_util=>require_name( iv_value = ls_request-params-object_name iv_param = `object_name` ).
    DATA(lv_override) = xsdbool( ls_request-params-source_override IS NOT INITIAL ).

    IF lines( ls_request-params-source_override ) > c_max_override_lines.
      RAISE EXCEPTION TYPE zcx_devapi
        EXPORTING
          iv_code    = zcx_devapi=>c_code-limit_exceeded
          iv_message = |source_override has more than { c_max_override_lines } lines|.
    ENDIF.

    resolve( EXPORTING is_params  = ls_request-params
                       iv_type    = lv_type
                       iv_name    = lv_name
             IMPORTING ev_main    = DATA(lv_main)
                       ev_include = DATA(lv_include) ).

    " Source: the override, or the active main program
    DATA lt_source TYPE string_table.
    IF lv_override = abap_true.
      lt_source = ls_request-params-source_override.
    ELSE.
      READ REPORT lv_main INTO lt_source STATE 'A'.
      IF sy-subrc <> 0.
        zcl_devapi_util=>raise_not_found( |{ lv_main } has no active source| ).
      ENDIF.
      lv_include = lv_main.
    ENDIF.

    DATA lv_message TYPE string.
    DATA lv_line TYPE i.
    DATA lv_word TYPE c LENGTH 30.
    DATA lv_err_include TYPE progname.
    DATA lt_errors TYPE ty_msg_tab.
    DATA lt_warnings TYPE ty_msg_tab.

    IF lv_include <> lv_main.
      SYNTAX-CHECK FOR lt_source
        MESSAGE lv_message
        LINE    lv_line
        WORD    lv_word
        PROGRAM lv_main
        REPLACING lv_include
        INCLUDE lv_err_include
        ID 'MSG' TABLE lt_warnings
        ID 'ERR' TABLE lt_errors.
    ELSE.
      SYNTAX-CHECK FOR lt_source
        MESSAGE lv_message
        LINE    lv_line
        WORD    lv_word
        PROGRAM lv_main
        INCLUDE lv_err_include
        ID 'MSG' TABLE lt_warnings
        ID 'ERR' TABLE lt_errors.
    ENDIF.
    DATA(lv_subrc) = sy-subrc.

    DATA(lr_data) = NEW ty_data( object_type  = lv_type
                                 object_name  = lv_name
                                 main_program = lv_main
                                 include      = lv_include
                                 overridden   = lv_override ).

    add_messages( EXPORTING it_msgs = lt_errors iv_severity = `E` CHANGING ct_out = lr_data->messages ).
    " Only the first error comes back when the error table stays empty
    IF lv_subrc <> 0 AND lt_errors IS INITIAL.
      APPEND VALUE #( severity = `E`
                      include  = COND #( WHEN lv_err_include IS NOT INITIAL THEN lv_err_include ELSE lv_include )
                      line     = lv_line
                      keyword  = condense( lv_word )
                      text     = lv_message ) TO lr_data->messages.
    ENDIF.
    lr_data->errors = lines( lr_data->messages ).
    add_messages( EXPORTING it_msgs = lt_warnings iv_severity = `W` CHANGING ct_out = lr_data->messages ).
    lr_data->warnings = lines( lr_data->messages ) - lr_data->errors.
    lr_data->ok = xsdbool( lv_subrc = 0 AND lr_data->errors = 0 ).

    IF lines( lr_data->messages ) > c_max_messages.
      DELETE lr_data->messages FROM c_max_messages + 1.
      rs_result-truncated = abap_true.
    ENDIF.

    rs_result-data        = lr_data.
    rs_result-result_size = lines( lr_data->messages ).
  ENDMETHOD.


  METHOD resolve.
    CLEAR: ev_main, ev_include.
    DATA lv_auth_type TYPE string.
    DATA lv_auth_name TYPE string.

    CASE iv_type.
      WHEN 'PROG' OR 'INCL'.
        lv_auth_type = `PROG`.
        lv_auth_name = iv_name.
        ev_include   = iv_name.
        SELECT SINGLE subc FROM trdir WHERE name = @ev_include INTO @DATA(lv_subc).
        IF sy-subrc <> 0.
          zcl_devapi_util=>raise_not_found( |Program { iv_name } not found| ).
        ENDIF.
        " Function group includes have no own TADIR entry: check the group
        DATA(lv_incl_fugr) = zcl_devapi_util=>fugr_of_include( iv_name ).
        IF lv_subc = 'I' AND lv_incl_fugr IS NOT INITIAL.
          DATA lv_fugr_obj TYPE sobj_name.
          lv_fugr_obj = lv_incl_fugr.
          SELECT SINGLE @abap_true FROM tadir
            WHERE pgmid = 'R3TR' AND object = 'FUGR' AND obj_name = @lv_fugr_obj
            INTO @DATA(lv_is_fugr).
          IF lv_is_fugr = abap_true.
            lv_auth_type = `FUGR`.
            lv_auth_name = lv_incl_fugr.
            IF is_params-main_program IS INITIAL.
              ev_main = zcl_devapi_util=>fugr_main_program( lv_incl_fugr ).
            ENDIF.
          ENDIF.
        ENDIF.
        IF ev_main IS NOT INITIAL.
          " function group include: main program already set
        ELSEIF lv_subc <> 'I'.
          ev_main = iv_name.
        ELSEIF is_params-main_program IS NOT INITIAL.
          ev_main = zcl_devapi_util=>require_name( iv_value = is_params-main_program iv_param = `main_program` ).
          SELECT SINGLE @abap_true FROM d010inc
            WHERE master = @ev_main AND include = @ev_include
            INTO @DATA(lv_used).
          IF lv_used = abap_false.
            zcl_devapi_util=>raise_bad_request( |{ ev_main } does not include { iv_name }| ).
          ENDIF.
        ELSE.
          SELECT master FROM d010inc WHERE include = @ev_include
            ORDER BY master
            INTO @ev_main
            UP TO 1 ROWS.
          ENDSELECT.
          IF sy-subrc <> 0.
            zcl_devapi_util=>raise_bad_request(
              |Include { iv_name } is not used by any main program; pass main_program| ).
          ENDIF.
        ENDIF.

      WHEN 'CLAS'.
        lv_auth_type = `CLAS`.
        lv_auth_name = iv_name.
        DATA lv_clsname TYPE seoclsname.
        lv_clsname = iv_name.
        ev_main    = cl_oo_classname_service=>get_classpool_name( lv_clsname ).
        ev_include = class_include( iv_class = iv_name is_params = is_params ).

      WHEN 'FUNC'.
        DATA lv_funcname TYPE tfdir-funcname.
        lv_funcname = iv_name.
        SELECT SINGLE pname, include FROM tfdir WHERE funcname = @lv_funcname INTO @DATA(ls_tfdir).
        IF sy-subrc <> 0.
          zcl_devapi_util=>raise_not_found( |Function module { iv_name } not found| ).
        ENDIF.
        lv_auth_type = `FUGR`.
        lv_auth_name = zcl_devapi_util=>fugr_of_main_program( ls_tfdir-pname ).
        ev_main      = ls_tfdir-pname.
        ev_include   = zcl_devapi_util=>function_include( iv_pname = ls_tfdir-pname iv_include = ls_tfdir-include ).

      WHEN 'FUGR'.
        lv_auth_type = `FUGR`.
        lv_auth_name = iv_name.
        ev_main      = zcl_devapi_util=>fugr_main_program( iv_name ).
        IF is_params-part IS INITIAL.
          ev_include = ev_main.
        ELSE.
          ev_include = zcl_devapi_util=>require_name( iv_value = is_params-part iv_param = `part` ).
          IF zcl_devapi_util=>fugr_of_include( ev_include ) <> iv_name.
            zcl_devapi_util=>raise_bad_request( |{ ev_include } is not an include of function group { iv_name }| ).
          ENDIF.
        ENDIF.

      WHEN OTHERS.
        zcl_devapi_util=>raise_bad_request( |syntax.check supports PROG, INCL, CLAS, FUNC, FUGR, not "{ iv_type }"| ).
    ENDCASE.

    DATA(lv_devclass) = zcl_devapi_util=>get_package( iv_object = lv_auth_type iv_obj_name = lv_auth_name ).
    zcl_devapi_util=>check_display( iv_objtype = lv_auth_type iv_objname = lv_auth_name iv_devclass = lv_devclass ).

    IF is_params-source_override IS NOT INITIAL AND ev_include = ev_main AND iv_type = 'CLAS'.
      zcl_devapi_util=>raise_bad_request(
        `For a class, source_override replaces one include: pass part (locals_def, locals_imp, macros, ` &&
        `testclasses, public_section, protected_section, private_section) or method` ).
    ENDIF.
  ENDMETHOD.


  METHOD class_include.
    DATA lv_clsname TYPE seoclsname.
    lv_clsname = iv_class.
    rv_include = cl_oo_classname_service=>get_classpool_name( lv_clsname ).

    IF is_params-method IS NOT INITIAL.
      DATA(lv_method) = to_upper( condense( is_params-method ) ).
      cl_oo_classname_service=>get_method_include(
        EXPORTING  mtdkey = VALUE seocpdkey( clsname = lv_clsname cpdname = lv_method )
        RECEIVING  result = rv_include
        EXCEPTIONS OTHERS = 1 ).
      IF sy-subrc <> 0 OR rv_include IS INITIAL.
        zcl_devapi_util=>raise_not_found( |Method { iv_class }=>{ lv_method } not found| ).
      ENDIF.
      RETURN.
    ENDIF.

    CASE to_lower( condense( is_params-part ) ).
      WHEN `` OR `main`.
      WHEN `locals_def`.
        rv_include = cl_oo_classname_service=>get_ccdef_name( lv_clsname ).
      WHEN `locals_imp`.
        rv_include = cl_oo_classname_service=>get_ccimp_name( lv_clsname ).
      WHEN `macros`.
        rv_include = cl_oo_classname_service=>get_ccmac_name( lv_clsname ).
      WHEN `testclasses`.
        rv_include = cl_oo_classname_service=>get_ccau_name( lv_clsname ).
      WHEN `public_section`.
        rv_include = cl_oo_classname_service=>get_pubsec_name( lv_clsname ).
      WHEN `protected_section`.
        rv_include = cl_oo_classname_service=>get_prosec_name( lv_clsname ).
      WHEN `private_section`.
        rv_include = cl_oo_classname_service=>get_prisec_name( lv_clsname ).
      WHEN OTHERS.
        zcl_devapi_util=>raise_bad_request( |Unknown class part "{ is_params-part }"| ).
    ENDCASE.
  ENDMETHOD.


  METHOD add_messages.
    LOOP AT it_msgs INTO DATA(ls_msg).
      APPEND VALUE #( severity = iv_severity
                      include  = ls_msg-incname
                      line     = ls_msg-line
                      column   = ls_msg-col
                      keyword  = condense( ls_msg-keyword )
                      number   = condense( ls_msg-msgnumber )
                      text     = condense( ls_msg-message ) ) TO ct_out.
    ENDLOOP.
  ENDMETHOD.

ENDCLASS.

