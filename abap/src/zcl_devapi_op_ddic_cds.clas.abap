"! <p class="shorttext synchronized">ZDEVAPI ddic.cds - CDS DDL source and SQL view</p>
"! DDDDLSRC (A = active, N = inactive/new) + DDLDEPENDENCY (OBJECTTYPE VIEW = SQL view).
"! Returns the active source; if only an inactive version exists, that one, marked as such.
CLASS zcl_devapi_op_ddic_cds DEFINITION
  PUBLIC
  FINAL
  CREATE PUBLIC.

  PUBLIC SECTION.
    INTERFACES zif_devapi_operation.

    CONSTANTS c_id TYPE zdevapi_d_op VALUE 'ddic.cds'.
    CONSTANTS c_default_max_lines TYPE i VALUE 5000.

  PRIVATE SECTION.
    TYPES:
      BEGIN OF ty_params,
        object_name TYPE string,
        ddl_name    TYPE string,  " alias of object_name
        start_line  TYPE i,
        max_lines   TYPE i,
      END OF ty_params,
      BEGIN OF ty_request,
        params TYPE ty_params,
      END OF ty_request,
      BEGIN OF ty_data,
        ddl_name    TYPE string,
        sql_view    TYPE string,
        state       TYPE string,  " active | active_with_inactive_changes | inactive_only
        source_of   TYPE string,  " active | inactive  (which version LINES shows)
        package     TYPE string,
        changed_by  TYPE string,
        changed_on  TYPE string,
        total_lines TYPE i,
        start_line  TYPE i,
        lines       TYPE string_table,
      END OF ty_data.

ENDCLASS.



CLASS zcl_devapi_op_ddic_cds IMPLEMENTATION.

  METHOD zif_devapi_operation~get_id.
    rv_id = c_id.
  ENDMETHOD.


  METHOD zif_devapi_operation~get_required_actvt.
    rv_actvt = zif_devapi_operation=>c_actvt-display.
  ENDMETHOD.


  METHOD zif_devapi_operation~execute.
    DATA ls_request TYPE ty_request.
    zcl_devapi_util=>parse_request( EXPORTING iv_body = iv_body CHANGING cs_request = ls_request ).

    DATA(lv_name) = zcl_devapi_util=>require_name(
      iv_value = COND string( WHEN ls_request-params-object_name IS NOT INITIAL
                              THEN ls_request-params-object_name
                              ELSE ls_request-params-ddl_name )
      iv_param = `object_name` ).

    DATA(lv_devclass) = zcl_devapi_util=>get_package( iv_object = 'DDLS' iv_obj_name = lv_name ).
    zcl_devapi_util=>check_display( iv_objtype = 'DDLS' iv_objname = lv_name iv_devclass = lv_devclass ).

    DATA lv_ddlname TYPE ddddlsrc-ddlname.
    lv_ddlname = lv_name.
    SELECT as4local, as4user, as4date, source FROM ddddlsrc
      WHERE ddlname = @lv_ddlname
      INTO TABLE @DATA(lt_versions).

    READ TABLE lt_versions INTO DATA(ls_active) WITH KEY as4local = 'A'.
    DATA(lv_has_active) = xsdbool( sy-subrc = 0 ).
    READ TABLE lt_versions INTO DATA(ls_inactive) WITH KEY as4local = 'N'.
    DATA(lv_has_inactive) = xsdbool( sy-subrc = 0 ).
    IF lv_has_active = abap_false AND lv_has_inactive = abap_false.
      zcl_devapi_util=>raise_not_found( |DDLS { lv_name } has no source| ).
    ENDIF.

    DATA(ls_shown) = COND #( WHEN lv_has_active = abap_true THEN ls_active ELSE ls_inactive ).

    DATA(lr_data) = NEW ty_data(
      ddl_name   = lv_name
      state      = COND #( WHEN lv_has_active = abap_true AND lv_has_inactive = abap_true
                             THEN `active_with_inactive_changes`
                           WHEN lv_has_active = abap_true THEN `active`
                           ELSE `inactive_only` )
      source_of  = COND #( WHEN lv_has_active = abap_true THEN `active` ELSE `inactive` )
      package    = lv_devclass
      changed_by = ls_shown-as4user
      changed_on = zcl_devapi_util=>iso_date( ls_shown-as4date ) ).

    SELECT SINGLE objectname FROM ddldependency
      WHERE ddlname = @lv_ddlname AND objecttype = 'VIEW' AND state = 'A'
      INTO @DATA(lv_view).
    IF sy-subrc = 0.
      lr_data->sql_view = lv_view.
    ENDIF.

    DATA(lt_all) = zcl_devapi_util=>split_lines( zcl_devapi_util=>strip_ddl_internal( ls_shown-source ) ).
    lr_data->total_lines = lines( lt_all ).
    lr_data->start_line  = COND #( WHEN ls_request-params-start_line > 0 THEN ls_request-params-start_line ELSE 1 ).
    zcl_devapi_util=>page_lines(
      EXPORTING it_lines     = lt_all
                iv_start     = lr_data->start_line
                iv_max       = zcl_devapi_util=>effective_limit( iv_requested  = ls_request-params-max_lines
                                                               iv_configured = is_context-max_lines
                                                               iv_default    = c_default_max_lines )
      IMPORTING et_lines     = lr_data->lines
                ev_truncated = rs_result-truncated ).

    rs_result-data        = lr_data.
    rs_result-result_size = lines( lr_data->lines ).
  ENDMETHOD.

ENDCLASS.

