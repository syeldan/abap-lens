*"* Local test class of ZCL_DEVAPI_HTTP_HANDLER (Test Classes / CCAU include)
*"* Covers envelope validation, limits, opt-in config and log object derivation.
*"* The HTTP round trip itself (status codes, ZDEVAPI_LOG row) is verified by curl.

CLASS ltc_handler DEFINITION DEFERRED.
CLASS zcl_devapi_http_handler DEFINITION LOCAL FRIENDS ltc_handler.

CLASS ltc_handler DEFINITION FINAL FOR TESTING
  DURATION SHORT
  RISK LEVEL HARMLESS.

  PRIVATE SECTION.
    DATA mo_cut TYPE REF TO zcl_devapi_http_handler.

    METHODS setup.
    METHODS envelope_ok FOR TESTING RAISING zcx_devapi.
    METHODS envelope_rejects FOR TESTING.
    METHODS body_limit FOR TESTING.
    METHODS unknown_op_is_disabled FOR TESTING.
    METHODS log_object_aliases FOR TESTING.
    METHODS json_escaping FOR TESTING.

    METHODS assert_bad_request
      IMPORTING iv_body TYPE string
                iv_case TYPE string.
ENDCLASS.


CLASS ltc_handler IMPLEMENTATION.

  METHOD setup.
    mo_cut = NEW #( ).
  ENDMETHOD.


  METHOD envelope_ok.
    DATA(ls_env) = mo_cut->parse_envelope(
      `{"operation":"source.read","client_request_id":"0f9e-11","params":{"object_type":"clas","object_name":"zcl_x"}}` ).
    cl_abap_unit_assert=>assert_equals( act = ls_env-operation exp = `source.read` ).
    cl_abap_unit_assert=>assert_equals( act = mo_cut->ms_call-operation exp = 'source.read' ).
    cl_abap_unit_assert=>assert_equals( act = mo_cut->ms_call-client_req exp = '0f9e-11' ).
    cl_abap_unit_assert=>assert_equals( act = mo_cut->ms_call-obj_type exp = 'CLAS' ).
    cl_abap_unit_assert=>assert_equals( act = mo_cut->ms_call-obj_name exp = 'ZCL_X' ).
  ENDMETHOD.


  METHOD envelope_rejects.
    assert_bad_request( iv_body = `` iv_case = `empty` ).
    assert_bad_request( iv_body = `[1,2]` iv_case = `array` ).
    assert_bad_request( iv_body = `{"operation":` iv_case = `broken JSON` ).
    assert_bad_request( iv_body = `{"params":{}}` iv_case = `no operation` ).
    assert_bad_request( iv_body = `{"operation":"Source.Read"}` iv_case = `upper-case operation` ).
    assert_bad_request( iv_body = `{"operation":"x; drop"}` iv_case = `operation charset` ).
    assert_bad_request( iv_body = `{"operation":"source.read","client_request_id":"a b"}` iv_case = `request id` ).
    assert_bad_request( iv_body = `{"operation":"source.read","params":{"object_type":"TRAN","object_name":"SE38"}}`
                        iv_case = `type not on allow-list` ).
    assert_bad_request( iv_body = `{"operation":"source.read","params":{"object_type":"PROG","object_name":"Z'X"}}`
                        iv_case = `name charset` ).
    assert_bad_request( iv_body = |\{"operation":"source.read","params":\{"object_name":"{ repeat( val = `A` occ = 41 ) }"\}\}|
                        iv_case = `name length` ).
  ENDMETHOD.


  METHOD body_limit.
    TRY.
        zcl_devapi_http_handler=>check_body_size( zcl_devapi_http_handler=>c_max_body_chars ).
      CATCH zcx_devapi.
        cl_abap_unit_assert=>fail( msg = `body at the limit must pass` ).
    ENDTRY.
    TRY.
        zcl_devapi_http_handler=>check_body_size( zcl_devapi_http_handler=>c_max_body_chars + 1 ).
        cl_abap_unit_assert=>fail( msg = `LIMIT_EXCEEDED expected` ).
      CATCH zcx_devapi INTO DATA(lx).
        cl_abap_unit_assert=>assert_equals( act = lx->mv_code exp = zcx_devapi=>c_code-limit_exceeded ).
    ENDTRY.
  ENDMETHOD.


  METHOD unknown_op_is_disabled.
    " Opt-in: an operation without a ZDEVAPI_CFG row is disabled
    cl_abap_unit_assert=>assert_initial( mo_cut->read_config( 'zz.unit.no_row' )-enabled ).
  ENDMETHOD.


  METHOD log_object_aliases.
    DATA(ls) = zcl_devapi_http_handler=>log_object( iv_operation = `ddic.table`
                                                    is_params    = VALUE #( table_name = `mara` ) ).
    cl_abap_unit_assert=>assert_equals( act = ls-obj_type exp = 'TABL' ).
    cl_abap_unit_assert=>assert_equals( act = ls-obj_name exp = 'MARA' ).

    ls = zcl_devapi_http_handler=>log_object( iv_operation = `ddic.cds`
                                              is_params    = VALUE #( object_name = `ZCDS_A` ) ).
    cl_abap_unit_assert=>assert_equals( act = ls-obj_type exp = 'DDLS' ).
    cl_abap_unit_assert=>assert_equals( act = ls-obj_name exp = 'ZCDS_A' ).

    ls = zcl_devapi_http_handler=>log_object( iv_operation = `transport.info`
                                              is_params    = VALUE #( request = `devk900123` ) ).
    cl_abap_unit_assert=>assert_equals( act = ls-obj_type exp = 'CORR' ).
    cl_abap_unit_assert=>assert_equals( act = ls-obj_name exp = 'DEVK900123' ).

    ls = zcl_devapi_http_handler=>log_object( iv_operation = `transport.info`
                                              is_params    = VALUE #( object_type = `CLAS` object_name = `ZCL_A`
                                                                      request     = `DEVK1` ) ).
    cl_abap_unit_assert=>assert_equals( act = ls-obj_type exp = 'CLAS' ).
    cl_abap_unit_assert=>assert_equals( act = ls-obj_name exp = 'ZCL_A' ).

    ls = zcl_devapi_http_handler=>log_object( iv_operation = `dumps.list`
                                              is_params    = VALUE #( program = `ZREP` ) ).
    cl_abap_unit_assert=>assert_equals( act = ls-obj_type exp = 'PROG' ).
    cl_abap_unit_assert=>assert_equals( act = ls-obj_name exp = 'ZREP' ).

    " invalid alias value: nothing logged, the operation rejects it
    ls = zcl_devapi_http_handler=>log_object( iv_operation = `ddic.table`
                                              is_params    = VALUE #( table_name = `MA RA` ) ).
    cl_abap_unit_assert=>assert_initial( ls ).
  ENDMETHOD.


  METHOD json_escaping.
    cl_abap_unit_assert=>assert_equals( act = zcl_devapi_http_handler=>json_string( `a"b\c` )
                                        exp = `"a\"b\\c"` ).
    cl_abap_unit_assert=>assert_equals( act = zcl_devapi_http_handler=>reason_for_status( 413 )
                                        exp = `Payload Too Large` ).
  ENDMETHOD.


  METHOD assert_bad_request.
    TRY.
        mo_cut->parse_envelope( iv_body ).
        cl_abap_unit_assert=>fail( msg = |{ iv_case }: BAD_REQUEST expected| ).
      CATCH zcx_devapi INTO DATA(lx).
        cl_abap_unit_assert=>assert_equals( act = lx->mv_code
                                            exp = zcx_devapi=>c_code-bad_request
                                            msg = iv_case ).
    ENDTRY.
  ENDMETHOD.

ENDCLASS.
