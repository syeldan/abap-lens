"! <p class="shorttext synchronized">ZDEVAPI aunit.run - ABAP Unit tests of one object</p>
"! Runs the local test classes of a class, program or function group:
"!   CL_AUCV_TASK=>CREATE( listener ) -> ADD_ASSOCIATED_UNIT_TESTS( TADIR key )
"!   -> RUN( external )   (same run mode as ADT, CL_AUNIT_ADT_RES_TEST_RUNS)
"! Result: CL_SAUNIT_GUI_SERVICE listener -> IF_SAUNIT_INTERNAL_RESULT (task data).
"! Alert texts: CL_AUNIT_FACTORY text converter (same one ADT uses).
"! The internal AUnit API is used only in RUN_TESTS / ALERT_TEXT.
CLASS zcl_devapi_op_aunit DEFINITION
  PUBLIC
  FINAL
  CREATE PUBLIC.

  PUBLIC SECTION.
    INTERFACES zif_devapi_operation.

    CONSTANTS c_id TYPE zdevapi_d_op VALUE 'aunit.run'.
    CONSTANTS c_max_text_lines TYPE i VALUE 20.

  PRIVATE SECTION.
    TYPES:
      BEGIN OF ty_params,
        object_type TYPE string,
        object_name TYPE string,
      END OF ty_params,
      BEGIN OF ty_request,
        params TYPE ty_params,
      END OF ty_request,
      BEGIN OF ty_alert,
        kind    TYPE string,   " failure / error / warning / shortdump / abortion
        level   TYPE string,   " critical / fatal / tolerable / information
        message TYPE string,
        details TYPE string_table,
        stack   TYPE string_table,
      END OF ty_alert,
      ty_alerts TYPE STANDARD TABLE OF ty_alert WITH EMPTY KEY,
      BEGIN OF ty_method,
        name        TYPE string,
        status      TYPE string,   " passed / failed / warning
        duration_ms TYPE i,
        message     TYPE string,   " first alert, for the one-line view
        alerts      TYPE ty_alerts,
      END OF ty_method,
      ty_methods TYPE STANDARD TABLE OF ty_method WITH EMPTY KEY,
      BEGIN OF ty_class,
        program TYPE string,
        name    TYPE string,
        status  TYPE string,
        alerts  TYPE ty_alerts,     " class level (setup/teardown, class_setup)
        methods TYPE ty_methods,
      END OF ty_class,
      ty_classes TYPE STANDARD TABLE OF ty_class WITH EMPTY KEY,
      BEGIN OF ty_summary,
        classes  TYPE i,
        methods  TYPE i,
        passed   TYPE i,
        failed   TYPE i,
        warnings TYPE i,
        ok       TYPE abap_bool,
      END OF ty_summary,
      BEGIN OF ty_data,
        object_type TYPE string,
        object_name TYPE string,
        summary     TYPE ty_summary,
        alerts      TYPE ty_alerts,   " program/task level (e.g. syntax error, no tests)
        classes     TYPE ty_classes,
      END OF ty_data,
      ty_task TYPE if_saunit_internal_result_type=>ty_s_task.

    METHODS resolve
      IMPORTING iv_type     TYPE string
                iv_name     TYPE string
      EXPORTING ev_tadir    TYPE trobjtype
                ev_obj_name TYPE sobj_name
      RAISING   zcx_devapi.

    METHODS run_tests
      IMPORTING iv_tadir       TYPE trobjtype
                iv_obj_name    TYPE sobj_name
      EXPORTING es_task        TYPE ty_task
                ev_added       TYPE i
      RAISING   zcx_devapi.

    METHODS convert_alerts
      IMPORTING it_alerts        TYPE if_saunit_internal_result_type=>ty_t_alerts
      RETURNING VALUE(rt_alerts) TYPE ty_alerts.

    METHODS alert_text
      IMPORTING is_description TYPE if_saunit_internal_result_type=>ty_s_description
      RETURNING VALUE(rv_text) TYPE string.

    CLASS-METHODS status_of
      IMPORTING it_alerts        TYPE ty_alerts
      RETURNING VALUE(rv_status) TYPE string.

    DATA mo_text_converter TYPE REF TO if_aunit_text_description.

ENDCLASS.



CLASS zcl_devapi_op_aunit IMPLEMENTATION.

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

    resolve( EXPORTING iv_type     = lv_type
                       iv_name     = lv_name
             IMPORTING ev_tadir    = DATA(lv_tadir)
                       ev_obj_name = DATA(lv_obj_name) ).

    run_tests( EXPORTING iv_tadir    = lv_tadir
                         iv_obj_name = lv_obj_name
               IMPORTING es_task     = DATA(ls_task)
                         ev_added    = DATA(lv_added) ).

    DATA(lr_data) = NEW ty_data( object_type = lv_type object_name = lv_name ).

    " Task/program level alerts (class_ndx = 0)
    LOOP AT ls_task-alerts_by_indicies INTO DATA(ls_idx) WHERE class_ndx = 0.
      APPEND LINES OF convert_alerts( ls_idx-alerts ) TO lr_data->alerts.
    ENDLOOP.

    LOOP AT ls_task-programs INTO DATA(ls_program).
      DATA(lv_prog_ndx) = sy-tabix.
      LOOP AT ls_program-classes INTO DATA(ls_class).
        DATA(lv_class_ndx) = CONV int2( sy-tabix ).
        DATA(ls_out_class) = VALUE ty_class( program = ls_program-info-name
                                             name    = ls_class-info-name ).
        READ TABLE ls_task-alerts_by_indicies INTO ls_idx
          WITH TABLE KEY program_ndx = lv_prog_ndx class_ndx = lv_class_ndx method_ndx = 0.
        IF sy-subrc = 0.
          ls_out_class-alerts = convert_alerts( ls_idx-alerts ).
        ENDIF.

        LOOP AT ls_class-methods INTO DATA(ls_method).
          DATA(lv_method_ndx) = CONV int2( sy-tabix ).
          DATA(ls_out_method) = VALUE ty_method( name = ls_method-info-name ).
          IF ls_method-info-start_on IS NOT INITIAL AND ls_method-info-end_on IS NOT INITIAL.
            TRY.
                ls_out_method-duration_ms = cl_abap_tstmp=>subtract( tstmp1 = ls_method-info-end_on
                                                                     tstmp2 = ls_method-info-start_on ) * 1000.
              CATCH cx_root ##NO_HANDLER.
            ENDTRY.
          ENDIF.
          READ TABLE ls_task-alerts_by_indicies INTO ls_idx
            WITH TABLE KEY program_ndx = lv_prog_ndx class_ndx = lv_class_ndx method_ndx = lv_method_ndx.
          IF sy-subrc = 0.
            ls_out_method-alerts = convert_alerts( ls_idx-alerts ).
          ENDIF.
          ls_out_method-status = status_of( ls_out_method-alerts ).
          " a failing class_setup/setup fails every method of the class
          IF ls_out_method-status = `passed` AND status_of( ls_out_class-alerts ) = `failed`.
            ls_out_method-status = `failed`.
          ENDIF.
          IF ls_out_method-alerts IS NOT INITIAL.
            ls_out_method-message = ls_out_method-alerts[ 1 ]-message.
          ENDIF.

          lr_data->summary-methods = lr_data->summary-methods + 1.
          CASE ls_out_method-status.
            WHEN `passed`.  lr_data->summary-passed   = lr_data->summary-passed + 1.
            WHEN `failed`.  lr_data->summary-failed   = lr_data->summary-failed + 1.
            WHEN OTHERS.    lr_data->summary-warnings = lr_data->summary-warnings + 1.
          ENDCASE.
          APPEND ls_out_method TO ls_out_class-methods.
        ENDLOOP.

        ls_out_class-status = status_of( ls_out_class-alerts ).
        IF ls_out_class-status <> `failed` AND line_exists( ls_out_class-methods[ status = `failed` ] ).
          ls_out_class-status = `failed`.
        ELSEIF ls_out_class-status = `passed` AND line_exists( ls_out_class-methods[ status = `warning` ] ).
          ls_out_class-status = `warning`.
        ENDIF.
        APPEND ls_out_class TO lr_data->classes.
      ENDLOOP.
    ENDLOOP.

    lr_data->summary-classes = lines( lr_data->classes ).
    lr_data->summary-ok = xsdbool( lr_data->summary-failed = 0
                                   AND status_of( lr_data->alerts ) <> `failed`
                                   AND NOT line_exists( lr_data->classes[ status = `failed` ] ) ).

    IF lv_added = 0 AND lr_data->classes IS INITIAL AND lr_data->alerts IS INITIAL.
      APPEND VALUE #( kind = `information` level = `information`
                      message = |{ lv_tadir } { lv_obj_name } has no ABAP Unit test classes| ) TO lr_data->alerts.
    ENDIF.

    rs_result-data        = lr_data.
    rs_result-result_size = lr_data->summary-methods.
  ENDMETHOD.


  METHOD resolve.
    CLEAR: ev_tadir, ev_obj_name.
    DATA(lv_name) = iv_name.

    CASE iv_type.
      WHEN 'CLAS' OR 'PROG' OR 'FUGR'.
        ev_tadir = iv_type.
      WHEN 'FUNC'.
        DATA lv_funcname TYPE tfdir-funcname.
        lv_funcname = iv_name.
        SELECT SINGLE pname FROM tfdir WHERE funcname = @lv_funcname INTO @DATA(lv_pname).
        IF sy-subrc <> 0.
          zcl_devapi_util=>raise_not_found( |Function module { iv_name } not found| ).
        ENDIF.
        ev_tadir = 'FUGR'.
        lv_name  = zcl_devapi_util=>fugr_of_main_program( lv_pname ).
      WHEN OTHERS.
        zcl_devapi_util=>raise_bad_request( |aunit.run supports CLAS, PROG, FUGR, FUNC, not "{ iv_type }"| ).
    ENDCASE.

    ev_obj_name = lv_name.
    SELECT SINGLE devclass FROM tadir
      WHERE pgmid = 'R3TR' AND object = @ev_tadir AND obj_name = @ev_obj_name
      INTO @DATA(lv_devclass).
    IF sy-subrc <> 0.
      zcl_devapi_util=>raise_not_found( |{ ev_tadir } { ev_obj_name } not found in TADIR| ).
    ENDIF.
    zcl_devapi_util=>check_display( iv_objtype = ev_tadir iv_objname = ev_obj_name iv_devclass = lv_devclass ).
  ENDMETHOD.


  METHOD run_tests.
    CLEAR: es_task, ev_added.
    TRY.
        DATA(lo_listener) = cl_saunit_gui_service=>create_listener( ).
        DATA(lo_task) = cl_aucv_task=>create( i_listener = lo_listener ).
        ev_added = lo_task->add_associated_unit_tests(
          VALUE #( ( object = iv_tadir obj_name = iv_obj_name ) ) ).
        IF ev_added = 0.
          RETURN.
        ENDIF.
        lo_task->run( i_mode = if_aunit_task=>c_run_mode-external ).

        DATA(lo_result) = lo_listener->get_result_after_end_of_task( ).
        IF lo_result IS BOUND.
          es_task = CAST cl_saunit_internal_result( lo_result )->f_task_data.
        ENDIF.
      CATCH cx_root INTO DATA(lx_root).
        RAISE EXCEPTION TYPE zcx_devapi
          EXPORTING
            previous   = lx_root
            iv_code    = zcx_devapi=>c_code-internal
            iv_message = |ABAP Unit run failed: { lx_root->get_text( ) }|.
    ENDTRY.
  ENDMETHOD.


  METHOD convert_alerts.
    LOOP AT it_alerts INTO DATA(ls_alert).
      DATA(lv_kind) = SWITCH string( ls_alert-kind
        WHEN if_saunit_internal_result_type=>c_alert_kind-failure   THEN `failure`
        WHEN if_saunit_internal_result_type=>c_alert_kind-error     THEN `error`
        WHEN if_saunit_internal_result_type=>c_alert_kind-warning   THEN `warning`
        WHEN if_saunit_internal_result_type=>c_alert_kind-shortdump THEN `shortdump`
        WHEN if_saunit_internal_result_type=>c_alert_kind-abortion  THEN `abortion`
        ELSE `` ).
      IF lv_kind IS INITIAL.
        CONTINUE.  " execution events / extended infos are not results
      ENDIF.
      DATA(ls_out) = VALUE ty_alert(
        kind    = lv_kind
        level   = SWITCH #( ls_alert-level
                    WHEN if_saunit_internal_result_type=>c_alert_level-critical  THEN `critical`
                    WHEN if_saunit_internal_result_type=>c_alert_level-fatal     THEN `fatal`
                    WHEN if_saunit_internal_result_type=>c_alert_level-tolerable THEN `tolerable`
                    ELSE `information` )
        message = alert_text( ls_alert-header ) ).
      LOOP AT ls_alert-text_infos INTO DATA(ls_info).
        IF lines( ls_out-details ) >= c_max_text_lines.
          EXIT.
        ENDIF.
        APPEND alert_text( ls_info ) TO ls_out-details.
      ENDLOOP.
      LOOP AT ls_alert-stack_lines INTO DATA(ls_stack).
        IF lines( ls_out-stack ) >= c_max_text_lines.
          EXIT.
        ENDIF.
        APPEND alert_text( ls_stack ) TO ls_out-stack.
      ENDLOOP.
      APPEND ls_out TO rt_alerts.
    ENDLOOP.
  ENDMETHOD.


  METHOD alert_text.
    DATA ls_desc TYPE if_aunit_text_description=>ty_s_description.
    ls_desc = CORRESPONDING #( is_description ).
    TRY.
        IF mo_text_converter IS NOT BOUND.
          mo_text_converter = NEW cl_aunit_factory( )->get_text_converter( ).
        ENDIF.
        rv_text = mo_text_converter->get_string( ls_desc ).
      CATCH cx_root ##NO_HANDLER.
    ENDTRY.
    IF rv_text IS INITIAL.
      rv_text = concat_lines_of( table = is_description-params sep = ` ` ).
    ENDIF.
    rv_text = condense( rv_text ).
  ENDMETHOD.


  METHOD status_of.
    rv_status = `passed`.
    LOOP AT it_alerts INTO DATA(ls_alert).
      IF ls_alert-kind <> `warning` AND ( ls_alert-level = `critical` OR ls_alert-level = `fatal` ).
        rv_status = `failed`.
        RETURN.
      ENDIF.
      IF ls_alert-kind <> `information`.
        rv_status = `warning`.
      ENDIF.
    ENDLOOP.
  ENDMETHOD.

ENDCLASS.

