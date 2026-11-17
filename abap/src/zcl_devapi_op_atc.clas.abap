"! <p class="shorttext synchronized">ZDEVAPI atc.run - ATC check of one object</p>
"! Runs ATC synchronously for one repository object (same API ADT/SE80 use):
"!   CL_SATC_API_FACTORY -> run configuration (default or given check variant)
"!   -> run controller -> RUN -> result access -> GET_FINDINGS (SCIT_REST)
"! Check titles come from the CI check metadata; message texts from the check
"! instance (CL_CI_TESTS=>GET_TEST_REF, SCIMESSAGES), &1..&4 filled from PARAM1..PARAM4
"! (same text ADT shows as messageTitle).
"! Priority: finding KIND E/W/N -> 1/2/3 (ATC rule).
"! Exempted findings are not returned, only counted.
"! All SAP ATC calls are isolated in RUN_ATC / LOAD_TEXTS.
CLASS zcl_devapi_op_atc DEFINITION
  PUBLIC
  FINAL
  CREATE PUBLIC.

  PUBLIC SECTION.
    INTERFACES zif_devapi_operation.

    CONSTANTS c_id TYPE zdevapi_d_op VALUE 'atc.run'.
    CONSTANTS c_default_max TYPE i VALUE 500.

  PRIVATE SECTION.
    TYPES:
      BEGIN OF ty_params,
        object_type   TYPE string,
        object_name   TYPE string,
        check_variant TYPE string,
        max           TYPE i,
      END OF ty_params,
      BEGIN OF ty_request,
        params TYPE ty_params,
      END OF ty_request,
      BEGIN OF ty_finding,
        priority    TYPE i,
        check       TYPE string,   " check class
        check_title TYPE string,
        code        TYPE string,
        message     TYPE string,
        object_type TYPE string,
        object_name TYPE string,
        include     TYPE string,
        line        TYPE i,
        column      TYPE i,
      END OF ty_finding,
      ty_findings TYPE STANDARD TABLE OF ty_finding WITH EMPTY KEY,
      BEGIN OF ty_summary,
        total      TYPE i,
        priority_1 TYPE i,
        priority_2 TYPE i,
        priority_3 TYPE i,
        exempted   TYPE i,
      END OF ty_summary,
      BEGIN OF ty_data,
        object_type   TYPE string,
        object_name   TYPE string,
        check_variant TYPE string,   " empty = system default (ATC customizing)
        result_id     TYPE string,
        summary       TYPE ty_summary,
        findings      TYPE ty_findings,
      END OF ty_data,
      BEGIN OF ty_text,
        test  TYPE sci_chk,
        code  TYPE sci_errc,
        check TYPE string,
        text  TYPE string,
      END OF ty_text,
      ty_texts TYPE SORTED TABLE OF ty_text WITH UNIQUE KEY test code.

    "! Object type/name -> ATC object key (R3TR) + standard display check
    METHODS resolve
      IMPORTING iv_type       TYPE string
                iv_name       TYPE string
      EXPORTING ev_atc_type   TYPE trobjtype
                ev_atc_name   TYPE sobj_name
      RAISING   zcx_devapi.

    METHODS run_atc
      IMPORTING iv_type          TYPE trobjtype
                iv_name          TYPE sobj_name
                iv_check_variant TYPE string
      EXPORTING et_findings      TYPE scit_rest
                ev_result_id     TYPE string
      RAISING   zcx_devapi.

    METHODS load_texts
      IMPORTING it_findings     TYPE scit_rest
      RETURNING VALUE(rt_texts) TYPE ty_texts.

    CLASS-METHODS fill_params
      IMPORTING iv_text        TYPE csequence
                is_finding     TYPE scir_rest
      RETURNING VALUE(rv_text) TYPE string.

    CLASS-METHODS priority_of_kind
      IMPORTING iv_kind            TYPE sci_errty
      RETURNING VALUE(rv_priority) TYPE i.

ENDCLASS.



CLASS zcl_devapi_op_atc IMPLEMENTATION.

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
    DATA(lv_variant) = to_upper( condense( ls_request-params-check_variant ) ).
    IF lv_variant IS NOT INITIAL AND NOT matches( val = lv_variant regex = `[A-Z0-9_/]{1,30}` ).
      zcl_devapi_util=>raise_bad_request( `check_variant is not a valid name` ).
    ENDIF.
    DATA(lv_max) = zcl_devapi_util=>effective_limit( iv_requested  = ls_request-params-max
                                                     iv_configured = is_context-max_rows
                                                     iv_default    = c_default_max ).

    resolve( EXPORTING iv_type     = lv_type
                       iv_name     = lv_name
             IMPORTING ev_atc_type = DATA(lv_atc_type)
                       ev_atc_name = DATA(lv_atc_name) ).

    run_atc( EXPORTING iv_type          = lv_atc_type
                       iv_name          = lv_atc_name
                       iv_check_variant = lv_variant
             IMPORTING et_findings      = DATA(lt_rest)
                       ev_result_id     = DATA(lv_result_id) ).

    DATA(lr_data) = NEW ty_data( object_type   = lv_type
                                 object_name   = lv_name
                                 check_variant = lv_variant
                                 result_id     = lv_result_id ).

    DATA(lt_texts) = load_texts( lt_rest ).

    LOOP AT lt_rest INTO DATA(ls_rest).
      IF ls_rest-exceptn IS NOT INITIAL.
        lr_data->summary-exempted = lr_data->summary-exempted + 1.
        CONTINUE.
      ENDIF.
      DATA(lv_prio) = priority_of_kind( ls_rest-kind ).
      CASE lv_prio.
        WHEN 1. lr_data->summary-priority_1 = lr_data->summary-priority_1 + 1.
        WHEN 2. lr_data->summary-priority_2 = lr_data->summary-priority_2 + 1.
        WHEN OTHERS. lr_data->summary-priority_3 = lr_data->summary-priority_3 + 1.
      ENDCASE.
      READ TABLE lt_texts INTO DATA(ls_text) WITH TABLE KEY test = ls_rest-test code = ls_rest-code.
      IF sy-subrc <> 0.
        CLEAR ls_text.
      ENDIF.
      APPEND VALUE #( priority    = lv_prio
                      check       = condense( ls_rest-test )
                      check_title = ls_text-check
                      code        = condense( ls_rest-code )
                      message     = COND #( WHEN ls_text-text IS NOT INITIAL
                                            THEN fill_params( iv_text = ls_text-text is_finding = ls_rest )
                                            ELSE condense( ls_rest-code ) )
                      object_type = condense( ls_rest-objtype )
                      object_name = condense( ls_rest-objname )
                      include     = condense( ls_rest-sobjname )
                      line        = ls_rest-line
                      column      = ls_rest-col ) TO lr_data->findings.
    ENDLOOP.
    lr_data->summary-total = lines( lr_data->findings ).

    SORT lr_data->findings BY priority include line check code.
    IF lines( lr_data->findings ) > lv_max.
      DELETE lr_data->findings FROM lv_max + 1.
      rs_result-truncated = abap_true.
    ENDIF.

    rs_result-data        = lr_data.
    rs_result-result_size = lr_data->summary-total.
  ENDMETHOD.


  METHOD resolve.
    CLEAR: ev_atc_type, ev_atc_name.
    DATA(lv_name) = iv_name.

    CASE iv_type.
      WHEN 'FUNC'.
        DATA lv_funcname TYPE tfdir-funcname.
        lv_funcname = iv_name.
        SELECT SINGLE pname FROM tfdir WHERE funcname = @lv_funcname INTO @DATA(lv_pname).
        IF sy-subrc <> 0.
          zcl_devapi_util=>raise_not_found( |Function module { iv_name } not found| ).
        ENDIF.
        ev_atc_type = 'FUGR'.
        lv_name     = zcl_devapi_util=>fugr_of_main_program( lv_pname ).
      WHEN 'INCL'.
        DATA(lv_fugr) = zcl_devapi_util=>fugr_of_include( iv_name ).
        IF lv_fugr IS NOT INITIAL.
          zcl_devapi_util=>raise_bad_request(
            |{ iv_name } belongs to function group { lv_fugr }: run atc.run on FUGR { lv_fugr }| ).
        ENDIF.
        ev_atc_type = 'PROG'.
      WHEN 'PROG' OR 'CLAS' OR 'INTF' OR 'FUGR' OR 'DDLS' OR 'TABL' OR 'DTEL' OR 'DOMA'
        OR 'TTYP' OR 'VIEW' OR 'ENHO' OR 'XSLT' OR 'TRAN' OR 'MSAG' OR 'DCLS' OR 'BDEF'.
        ev_atc_type = iv_type.
      WHEN OTHERS.
        zcl_devapi_util=>raise_bad_request( |atc.run does not support object type "{ iv_type }"| ).
    ENDCASE.

    ev_atc_name = lv_name.
    SELECT SINGLE devclass FROM tadir
      WHERE pgmid = 'R3TR' AND object = @ev_atc_type AND obj_name = @ev_atc_name
      INTO @DATA(lv_devclass).
    IF sy-subrc <> 0.
      zcl_devapi_util=>raise_not_found( |{ ev_atc_type } { ev_atc_name } not found in TADIR| ).
    ENDIF.
    zcl_devapi_util=>check_display( iv_objtype = ev_atc_type iv_objname = ev_atc_name iv_devclass = lv_devclass ).
  ENDMETHOD.


  METHOD run_atc.
    CLEAR: et_findings, ev_result_id.
    TRY.
        DATA(lo_factory) = NEW cl_satc_api_factory( ).
        DATA(lo_set) = cl_satc_object_set_factory=>create_for_object_keys(
          VALUE #( ( obj_name = iv_name obj_type = iv_type ) ) ).

        DATA lo_config TYPE REF TO if_satc_run_configuration.
        IF iv_check_variant IS INITIAL.
          lo_config = lo_factory->create_run_configuration(
            i_object_set  = lo_set
            i_description = |ZDEVAPI atc.run { iv_type } { iv_name }| ).
        ELSE.
          DATA(lo_variant) = lo_factory->get_repository( )->load_ci_check_variant( iv_check_variant ).
          lo_config = lo_factory->create_run_config_with_chk_var(
            i_object_set    = lo_set
            i_check_variant = lo_variant
            i_description   = |ZDEVAPI atc.run { iv_type } { iv_name }| ).
        ENDIF.

        lo_factory->create_run_controller( lo_config )->run( IMPORTING e_result_access = DATA(lo_access) ).
        IF lo_access IS NOT BOUND.
          RETURN.
        ENDIF.
        ev_result_id = lo_access->result_id.
        lo_access->get_findings( IMPORTING e_findings = et_findings ).

      CATCH cx_satc_not_found INTO DATA(lx_nf).
        RAISE EXCEPTION TYPE zcx_devapi
          EXPORTING
            previous   = lx_nf
            iv_code    = zcx_devapi=>c_code-not_found
            iv_message = |Check variant { iv_check_variant } not found|.
      CATCH cx_satc_empty_object_set INTO DATA(lx_empty).
        RAISE EXCEPTION TYPE zcx_devapi
          EXPORTING
            previous   = lx_empty
            iv_code    = zcx_devapi=>c_code-bad_request
            iv_message = |{ iv_type } { iv_name } has nothing ATC can check|.
      CATCH cx_root INTO DATA(lx_root).
        RAISE EXCEPTION TYPE zcx_devapi
          EXPORTING
            previous   = lx_root
            iv_code    = zcx_devapi=>c_code-internal
            iv_message = |ATC run failed: { lx_root->get_text( ) }|.
    ENDTRY.
  ENDMETHOD.


  METHOD load_texts.
    " Check titles: CI metadata. Message texts: the check instance (SCIMESSAGES, with &1..&4);
    " the metadata message title has the placeholders already replaced by '...'.
    DATA lt_range TYPE if_satc_ci_metadata_access=>ty_check_class_range.
    LOOP AT it_findings INTO DATA(ls_finding).
      DATA lv_class TYPE seoclsname.
      lv_class = ls_finding-test.
      IF NOT line_exists( lt_range[ low = lv_class ] ).
        APPEND VALUE #( sign = 'I' option = 'EQ' low = lv_class ) TO lt_range.
      ENDIF.
    ENDLOOP.
    IF lt_range IS INITIAL.
      RETURN.
    ENDIF.

    TRY.
        NEW cl_satc_api_factory( )->create_ci_metadata_access( )->load_check_metadata(
          EXPORTING i_check_classes = lt_range
          IMPORTING e_metadata      = DATA(lt_meta) ).
      CATCH cx_root ##NO_HANDLER.
        " titles are optional
    ENDTRY.

    LOOP AT it_findings INTO ls_finding.
      IF line_exists( rt_texts[ test = ls_finding-test code = ls_finding-code ] ).
        CONTINUE.
      ENDIF.
      DATA(ls_text) = VALUE ty_text( test = ls_finding-test code = ls_finding-code ).
      READ TABLE lt_meta INTO DATA(ls_meta) WITH KEY class = ls_finding-test.
      IF sy-subrc = 0.
        ls_text-check = condense( ls_meta-title ).
        READ TABLE ls_meta-messages INTO DATA(ls_msg) WITH KEY code = ls_finding-code.
        IF sy-subrc = 0.
          ls_text-text = condense( ls_msg-title ).
        ENDIF.
      ENDIF.

      DATA lo_test TYPE REF TO cl_ci_test_root.
      CLEAR lo_test.
      TRY.
          cl_ci_tests=>get_test_ref( EXPORTING  p_test   = ls_finding-test
                                     RECEIVING  p_result = lo_test
                                     EXCEPTIONS OTHERS   = 1 ).
          IF sy-subrc = 0 AND lo_test IS BOUND
             AND line_exists( lo_test->scimessages[ test = ls_finding-test code = ls_finding-code ] ).
            DATA lv_raw TYPE c LENGTH 255.
            CLEAR lv_raw.
            lo_test->get_message_text( EXPORTING p_test = ls_finding-test
                                                 p_code = ls_finding-code
                                       IMPORTING p_text = lv_raw ).
            IF lv_raw IS NOT INITIAL.
              ls_text-text = condense( lv_raw ).
            ENDIF.
          ENDIF.
        CATCH cx_root ##NO_HANDLER.
          " keep the metadata title
      ENDTRY.
      INSERT ls_text INTO TABLE rt_texts.
    ENDLOOP.
  ENDMETHOD.


  METHOD fill_params.
    rv_text = iv_text.
    DATA(lv_p1) = condense( is_finding-param1 ).
    DATA(lv_p2) = condense( is_finding-param2 ).
    DATA(lv_p3) = condense( CONV string( is_finding-param3 ) ).
    DATA(lv_p4) = condense( CONV string( is_finding-param4 ) ).
    REPLACE ALL OCCURRENCES OF `&1` IN rv_text WITH lv_p1.
    REPLACE ALL OCCURRENCES OF `&2` IN rv_text WITH lv_p2.
    REPLACE ALL OCCURRENCES OF `&3` IN rv_text WITH lv_p3.
    REPLACE ALL OCCURRENCES OF `&4` IN rv_text WITH lv_p4.
  ENDMETHOD.


  METHOD priority_of_kind.
    rv_priority = SWITCH #( iv_kind WHEN 'E' THEN 1 WHEN 'W' THEN 2 ELSE 3 ).
  ENDMETHOD.

ENDCLASS.

