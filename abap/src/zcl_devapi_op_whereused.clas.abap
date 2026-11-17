"! <p class="shorttext synchronized">ZDEVAPI whereused - where-used list from the index</p>
"! Reads the where-used index, never the sources:
"!   CLAS/INTF/TABL/VIEW/DTEL/TTYP/DDLS: WBCROSSGT OTYPE 'TY' (DDLS: DDL, CDS entity and SQL view name)
"!   DTEL also DD03L (tables/structures), DOMA DD04L (data elements)
"!   FUNC: CROSS TYPE 'F'.  PROG/INCL: CROSS TYPE 'R' (SUBMIT) + WBCROSSI OTYPE 'IC' (INCLUDE)
"! Each using include is mapped to its object (class + method, function module, program).
"! Hits the caller may not display (S_DEVELOP 03) are left out and counted.
CLASS zcl_devapi_op_whereused DEFINITION
  PUBLIC
  FINAL
  CREATE PUBLIC.

  PUBLIC SECTION.
    INTERFACES zif_devapi_operation.

    CONSTANTS c_id TYPE zdevapi_d_op VALUE 'whereused'.
    CONSTANTS c_default_max TYPE i VALUE 200.
    "! Index rows read at most (distinct includes); more = truncated
    CONSTANTS c_raw_cap TYPE i VALUE 5000.

  PRIVATE SECTION.
    TYPES:
      BEGIN OF ty_params,
        object_type TYPE string,
        object_name TYPE string,
        max         TYPE i,
      END OF ty_params,
      BEGIN OF ty_request,
        params TYPE ty_params,
      END OF ty_request,
      BEGIN OF ty_hit,
        using_type   TYPE string,  " CLAS, INTF, FUNC, PROG, TABL, DTEL
        using_name   TYPE string,
        part         TYPE string,  " method of a class; empty otherwise
        include      TYPE string,  " include holding the reference
        main_program TYPE string,  " for program includes: first main program
        package      TYPE string,
      END OF ty_hit,
      ty_hits TYPE STANDARD TABLE OF ty_hit WITH EMPTY KEY,
      BEGIN OF ty_data,
        object_type         TYPE string,
        object_name         TYPE string,
        hits                TYPE ty_hits,
        index_rows          TYPE i,
        hidden_unauthorized TYPE i,
        index_note          TYPE string,
      END OF ty_data,
      ty_includes TYPE SORTED TABLE OF program WITH UNIQUE KEY table_line,
      ty_names    TYPE RANGE OF wbcrossgt-name.

    "! Using object of one include (no authorization check)
    METHODS resolve_include
      IMPORTING iv_include    TYPE program
      RETURNING VALUE(rs_hit) TYPE ty_hit.

    "! TADIR type used for S_DEVELOP / package of a hit
    METHODS tadir_key
      IMPORTING is_hit         TYPE ty_hit
      EXPORTING ev_object      TYPE trobjtype
                ev_obj_name    TYPE sobj_name.

    METHODS ddls_names
      IMPORTING iv_ddlname      TYPE string
      RETURNING VALUE(rt_names) TYPE ty_names.

ENDCLASS.



CLASS zcl_devapi_op_whereused IMPLEMENTATION.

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

    " Target must exist and be displayable
    DATA(lv_auth_type) = lv_type.
    DATA(lv_auth_name) = lv_name.
    CASE lv_type.
      WHEN 'FUNC'.
        DATA lv_funcname TYPE tfdir-funcname.
        lv_funcname = lv_name.
        SELECT SINGLE pname FROM tfdir WHERE funcname = @lv_funcname INTO @DATA(lv_pname).
        IF sy-subrc <> 0.
          zcl_devapi_util=>raise_not_found( |Function module { lv_name } not found| ).
        ENDIF.
        lv_auth_type = `FUGR`.
        lv_auth_name = zcl_devapi_util=>fugr_of_main_program( lv_pname ).
      WHEN 'INCL'.
        lv_auth_type = `PROG`.
        " Function group includes have no own TADIR entry: check the group
        DATA(lv_incl_fugr) = zcl_devapi_util=>fugr_of_include( lv_name ).
        IF lv_incl_fugr IS NOT INITIAL.
          DATA lv_fugr_obj TYPE sobj_name.
          lv_fugr_obj = lv_incl_fugr.
          SELECT SINGLE @abap_true FROM tadir
            WHERE pgmid = 'R3TR' AND object = 'FUGR' AND obj_name = @lv_fugr_obj
            INTO @DATA(lv_is_fugr).
          IF lv_is_fugr = abap_true.
            lv_auth_type = `FUGR`.
            lv_auth_name = lv_incl_fugr.
          ENDIF.
        ENDIF.
      WHEN 'CLAS' OR 'INTF' OR 'TABL' OR 'VIEW' OR 'DTEL' OR 'TTYP' OR 'DDLS' OR 'DOMA' OR 'PROG'.
      WHEN 'FUGR'.
        zcl_devapi_util=>raise_bad_request( `Where-used is per function module: use FUNC` ).
      WHEN OTHERS.
        zcl_devapi_util=>raise_bad_request( |whereused does not support "{ lv_type }"| ).
    ENDCASE.
    DATA(lv_devclass) = zcl_devapi_util=>get_package( iv_object = lv_auth_type iv_obj_name = lv_auth_name ).
    zcl_devapi_util=>check_display( iv_objtype = lv_auth_type iv_objname = lv_auth_name iv_devclass = lv_devclass ).

    DATA(lv_max) = zcl_devapi_util=>effective_limit( iv_requested  = ls_request-params-max
                                                    iv_configured = is_context-max_rows
                                                    iv_default    = c_default_max ).

    DATA(lr_data) = NEW ty_data( object_type = lv_type object_name = lv_name ).
    DATA lt_includes TYPE ty_includes.
    DATA lt_ddic_hits TYPE ty_hits.

    " --- index reads ------------------------------------------------------------------------
    CASE lv_type.
      WHEN 'CLAS' OR 'INTF' OR 'TABL' OR 'VIEW' OR 'DTEL' OR 'TTYP' OR 'DDLS'.
        DATA lt_names TYPE ty_names.
        IF lv_type = 'DDLS'.
          lt_names = ddls_names( lv_name ).
        ELSE.
          lt_names = VALUE #( ( sign = 'I' option = 'EQ' low = lv_name ) ).
        ENDIF.
        SELECT DISTINCT include FROM wbcrossgt
          WHERE otype = 'TY' AND name IN @lt_names
          ORDER BY include
          INTO TABLE @lt_includes
          UP TO @c_raw_cap ROWS.

        IF lv_type = 'DTEL'.
          DATA lv_rollname TYPE dd03l-rollname.
          lv_rollname = lv_name.
          DATA lt_tabs TYPE STANDARD TABLE OF dd03l-tabname WITH EMPTY KEY.
          SELECT DISTINCT tabname FROM dd03l
            WHERE rollname = @lv_rollname AND as4local = 'A'
            ORDER BY tabname
            INTO TABLE @lt_tabs
            UP TO @c_raw_cap ROWS.
          lt_ddic_hits = VALUE #( FOR t IN lt_tabs ( using_type = `TABL` using_name = t ) ).
        ENDIF.

      WHEN 'DOMA'.
        DATA lv_domname TYPE dd04l-domname.
        lv_domname = lv_name.
        DATA lt_dtels TYPE STANDARD TABLE OF dd04l-rollname WITH EMPTY KEY.
        SELECT DISTINCT rollname FROM dd04l
          WHERE domname = @lv_domname AND as4local = 'A'
          ORDER BY rollname
          INTO TABLE @lt_dtels
          UP TO @c_raw_cap ROWS.
        lt_ddic_hits = VALUE #( FOR d IN lt_dtels ( using_type = `DTEL` using_name = d ) ).

      WHEN 'FUNC'.
        DATA lv_cross_name TYPE cross-name.
        lv_cross_name = lv_name.
        SELECT DISTINCT include FROM cross
          WHERE type = 'F' AND name = @lv_cross_name
          ORDER BY include
          INTO TABLE @lt_includes
          UP TO @c_raw_cap ROWS.

      WHEN 'PROG' OR 'INCL'.
        lv_cross_name = lv_name.
        SELECT DISTINCT include FROM cross
          WHERE type = 'R' AND name = @lv_cross_name
          ORDER BY include
          INTO TABLE @lt_includes
          UP TO @c_raw_cap ROWS.
        DATA lv_incl_name TYPE wbcrossi-name.
        lv_incl_name = lv_name.
        DATA lt_incl_users TYPE STANDARD TABLE OF program WITH EMPTY KEY.
        SELECT DISTINCT include FROM wbcrossi
          WHERE otype = 'IC' AND name = @lv_incl_name
          ORDER BY include
          INTO TABLE @lt_incl_users
          UP TO @c_raw_cap ROWS.
        LOOP AT lt_incl_users INTO DATA(lv_incl_user).
          INSERT lv_incl_user INTO TABLE lt_includes.  " duplicates with CROSS hits are skipped
        ENDLOOP.
    ENDCASE.

    lr_data->index_rows = lines( lt_includes ) + lines( lt_ddic_hits ).
    IF lr_data->index_rows >= c_raw_cap.
      rs_result-truncated = abap_true.
    ENDIF.

    " --- map includes to objects, authorization, dedupe ------------------------------------
    DATA lt_hits TYPE ty_hits.
    LOOP AT lt_includes INTO DATA(lv_include).
      APPEND resolve_include( lv_include ) TO lt_hits.
    ENDLOOP.
    APPEND LINES OF lt_ddic_hits TO lt_hits.

    TYPES: BEGIN OF ty_auth,
             object   TYPE trobjtype,
             obj_name TYPE sobj_name,
             package  TYPE string,
             allowed  TYPE abap_bool,
           END OF ty_auth.
    DATA lt_auth TYPE HASHED TABLE OF ty_auth WITH UNIQUE KEY object obj_name.

    LOOP AT lt_hits ASSIGNING FIELD-SYMBOL(<ls_hit>).
      DATA(lv_index) = sy-tabix.
      tadir_key( EXPORTING is_hit = <ls_hit> IMPORTING ev_object = DATA(lv_object) ev_obj_name = DATA(lv_obj_name) ).
      READ TABLE lt_auth WITH TABLE KEY object = lv_object obj_name = lv_obj_name INTO DATA(ls_auth).
      IF sy-subrc <> 0.
        CLEAR ls_auth.
        ls_auth-object   = lv_object.
        ls_auth-obj_name = lv_obj_name.
        SELECT SINGLE devclass FROM tadir
          WHERE pgmid = 'R3TR' AND object = @lv_object AND obj_name = @lv_obj_name
          INTO @DATA(lv_hit_devclass).
        IF sy-subrc <> 0.
          CLEAR lv_hit_devclass.
        ENDIF.
        ls_auth-package = lv_hit_devclass.
        ls_auth-allowed = zcl_devapi_util=>is_display_allowed( iv_objtype  = lv_object
                                                              iv_objname  = lv_obj_name
                                                              iv_devclass = lv_hit_devclass ).
        INSERT ls_auth INTO TABLE lt_auth.
      ENDIF.
      IF ls_auth-allowed = abap_false.
        lr_data->hidden_unauthorized = lr_data->hidden_unauthorized + 1.
        DELETE lt_hits INDEX lv_index.
        CONTINUE.
      ENDIF.
      <ls_hit>-package = ls_auth-package.
    ENDLOOP.

    SORT lt_hits BY using_type using_name part include.
    DELETE ADJACENT DUPLICATES FROM lt_hits COMPARING using_type using_name part include.

    LOOP AT lt_hits INTO DATA(ls_hit).
      IF lines( lr_data->hits ) >= lv_max.
        rs_result-truncated = abap_true.
        EXIT.
      ENDIF.
      APPEND ls_hit TO lr_data->hits.
    ENDLOOP.

    lr_data->index_note =
      `From the where-used index (WBCROSSGT/CROSS/WBCROSSI` &&
      COND string( WHEN lt_ddic_hits IS NOT INITIAL THEN `, DD03L/DD04L` ) &&
      `). Z code is indexed at activation; SAP standard code only after SAPRSEUB. ` &&
      `Dynamic calls (CALL METHOD (var), SUBMIT (var), CALL FUNCTION var) are not in the index.`.

    rs_result-data        = lr_data.
    rs_result-result_size = lines( lr_data->hits ).
  ENDMETHOD.


  METHOD resolve_include.
    rs_hit-include = iv_include.
    DATA(lv_len) = strlen( iv_include ).

    " Class / interface pool includes: name padded with '=' to 30 + suffix (CP, CU, CM001, CCAU, IU ...)
    IF lv_len > 30.
      DATA(lv_prefix) = substring( val = iv_include len = 30 ).
      DATA(lv_suffix) = substring( val = iv_include off = 30 ).
      IF lv_suffix(1) = 'C' OR lv_suffix(1) = 'I'.
        rs_hit-using_name = replace( val = lv_prefix regex = `=+$` with = `` ).
        rs_hit-using_type = COND #( WHEN lv_suffix(1) = 'I' THEN `INTF` ELSE `CLAS` ).
        IF strlen( lv_suffix ) >= 3 AND lv_suffix(2) = 'CM'.
          cl_oo_classname_service=>get_method_by_include(
            EXPORTING  incname = iv_include
            RECEIVING  mtdkey  = DATA(ls_mtdkey)
            EXCEPTIONS OTHERS  = 1 ).
          IF sy-subrc = 0.
            rs_hit-part = ls_mtdkey-cpdname.
          ENDIF.
        ELSE.
          rs_hit-part = SWITCH #( lv_suffix
                                  WHEN 'CU'    THEN `(public section)`
                                  WHEN 'CO'    THEN `(protected section)`
                                  WHEN 'CI'    THEN `(private section)`
                                  WHEN 'CCDEF' THEN `(local definitions)`
                                  WHEN 'CCIMP' THEN `(local implementations)`
                                  WHEN 'CCMAC' THEN `(macros)`
                                  WHEN 'CCAU'  THEN `(test classes)`
                                  WHEN 'IU'    THEN `(interface)` ).
        ENDIF.
        RETURN.
      ENDIF.
    ENDIF.

    " Function group includes
    DATA(lv_fugr) = zcl_devapi_util=>fugr_of_include( iv_include ).
    IF lv_fugr IS NOT INITIAL.
      DATA lv_fugr_obj TYPE sobj_name.
      lv_fugr_obj = lv_fugr.
      SELECT SINGLE @abap_true FROM tadir
        WHERE pgmid = 'R3TR' AND object = 'FUGR' AND obj_name = @lv_fugr_obj
        INTO @DATA(lv_is_fugr).
      IF lv_is_fugr = abap_true.
        DATA(lv_main) = zcl_devapi_util=>fugr_main_program( lv_fugr ).
        DATA lv_pname TYPE tfdir-pname.
        DATA lv_incno TYPE tfdir-include.
        lv_pname = lv_main.
        lv_incno = substring( val = iv_include off = lv_len - 2 ).
        IF substring( val = iv_include off = lv_len - 3 len = 1 ) = 'U'.
          SELECT SINGLE funcname FROM tfdir
            WHERE pname = @lv_pname AND include = @lv_incno
            INTO @DATA(lv_func).
          IF sy-subrc = 0.
            rs_hit-using_type = `FUNC`.
            rs_hit-using_name = lv_func.
            RETURN.
          ENDIF.
        ENDIF.
        rs_hit-using_type   = `FUGR`.
        rs_hit-using_name   = lv_fugr.
        rs_hit-main_program = lv_main.
        RETURN.
      ENDIF.
    ENDIF.
    DATA(lv_fugr_main) = zcl_devapi_util=>fugr_of_main_program( iv_include ).
    IF lv_fugr_main IS NOT INITIAL.
      rs_hit-using_type = `FUGR`.
      rs_hit-using_name = lv_fugr_main.
      RETURN.
    ENDIF.

    " Program or program include
    rs_hit-using_type = `PROG`.
    rs_hit-using_name = iv_include.
    SELECT SINGLE subc FROM trdir WHERE name = @iv_include INTO @DATA(lv_subc).
    IF sy-subrc = 0 AND lv_subc = 'I'.
      SELECT master FROM d010inc WHERE include = @iv_include
        ORDER BY master
        INTO @DATA(lv_master)
        UP TO 1 ROWS.
      ENDSELECT.
      IF sy-subrc = 0.
        rs_hit-main_program = lv_master.
      ENDIF.
    ENDIF.
  ENDMETHOD.


  METHOD tadir_key.
    CASE is_hit-using_type.
      WHEN 'FUNC'.
        DATA lv_funcname TYPE tfdir-funcname.
        lv_funcname = is_hit-using_name.
        SELECT SINGLE pname FROM tfdir WHERE funcname = @lv_funcname INTO @DATA(lv_pname).
        ev_object   = 'FUGR'.
        ev_obj_name = zcl_devapi_util=>fugr_of_main_program( lv_pname ).
      WHEN OTHERS.
        ev_object   = is_hit-using_type.
        ev_obj_name = is_hit-using_name.
    ENDCASE.
  ENDMETHOD.


  METHOD ddls_names.
    DATA lv_ddlname TYPE ddldependency-ddlname.
    lv_ddlname = iv_ddlname.
    rt_names = VALUE #( ( sign = 'I' option = 'EQ' low = iv_ddlname ) ).
    " CDS entity (STOB) and SQL view (VIEW) are the names code refers to
    DATA lt_objects TYPE STANDARD TABLE OF ddldependency-objectname WITH EMPTY KEY.
    SELECT objectname FROM ddldependency
      WHERE ddlname = @lv_ddlname AND state = 'A' AND ( objecttype = 'STOB' OR objecttype = 'VIEW' )
      INTO TABLE @lt_objects.
    LOOP AT lt_objects INTO DATA(lv_object).
      DATA(lv_upper) = to_upper( lv_object ).
      IF NOT line_exists( rt_names[ low = lv_upper ] ).
        APPEND VALUE #( sign = 'I' option = 'EQ' low = lv_upper ) TO rt_names.
      ENDIF.
    ENDLOOP.
  ENDMETHOD.

ENDCLASS.

