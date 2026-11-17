*"* Local test class of ZCL_DEVAPI_UTIL (Test Classes / CCAU include)

CLASS ltc_util DEFINITION FINAL FOR TESTING
  DURATION SHORT
  RISK LEVEL HARMLESS.

  PRIVATE SECTION.
    METHODS like_pattern FOR TESTING.
    METHODS fugr_names FOR TESTING.
    METHODS limits FOR TESTING.
    METHODS split_and_page FOR TESTING.
    METHODS name_validation FOR TESTING RAISING zcx_devapi.
ENDCLASS.


CLASS ltc_util IMPLEMENTATION.

  METHOD like_pattern.
    cl_abap_unit_assert=>assert_equals( act = zcl_devapi_util=>to_like_pattern( `zcl_foo*` )
                                        exp = `ZCL#_FOO%` ).
    cl_abap_unit_assert=>assert_equals( act = zcl_devapi_util=>to_like_pattern( `*A%B*` )
                                        exp = `%A#%B%` ).
    cl_abap_unit_assert=>assert_equals( act = zcl_devapi_util=>escape_like( `A#B` )
                                        exp = `A##B` ).
  ENDMETHOD.


  METHOD fugr_names.
    cl_abap_unit_assert=>assert_equals( act = zcl_devapi_util=>fugr_of_include( `LZFOOU01` ) exp = `ZFOO` ).
    cl_abap_unit_assert=>assert_equals( act = zcl_devapi_util=>fugr_of_include( `LZFOOTOP` ) exp = `ZFOO` ).
    cl_abap_unit_assert=>assert_equals( act = zcl_devapi_util=>fugr_of_include( `/NS/LFOOF01` ) exp = `/NS/FOO` ).
    cl_abap_unit_assert=>assert_initial( zcl_devapi_util=>fugr_of_include( `ZREPORT` ) ).
    cl_abap_unit_assert=>assert_initial( zcl_devapi_util=>fugr_of_include( `LTOP` ) ).
    cl_abap_unit_assert=>assert_equals( act = zcl_devapi_util=>fugr_main_program( `ZFOO` ) exp = `SAPLZFOO` ).
    cl_abap_unit_assert=>assert_equals( act = zcl_devapi_util=>fugr_main_program( `/NS/FOO` ) exp = `/NS/SAPLFOO` ).
    cl_abap_unit_assert=>assert_equals( act = zcl_devapi_util=>fugr_of_main_program( `SAPLZFOO` ) exp = `ZFOO` ).
    cl_abap_unit_assert=>assert_equals( act = zcl_devapi_util=>fugr_of_main_program( `/NS/SAPLFOO` ) exp = `/NS/FOO` ).
    cl_abap_unit_assert=>assert_initial( zcl_devapi_util=>fugr_of_main_program( `ZREPORT` ) ).
    cl_abap_unit_assert=>assert_equals( act = zcl_devapi_util=>function_include( iv_pname = `SAPLZFOO` iv_include = `01` )
                                        exp = `LZFOOU01` ).
    cl_abap_unit_assert=>assert_equals( act = zcl_devapi_util=>function_include( iv_pname = `/NS/SAPLFOO` iv_include = `12` )
                                        exp = `/NS/LFOOU12` ).
  ENDMETHOD.


  METHOD limits.
    cl_abap_unit_assert=>assert_equals( act = zcl_devapi_util=>effective_limit( iv_requested = 0 iv_configured = 0 iv_default = 500 ) exp = 500 ).
    cl_abap_unit_assert=>assert_equals( act = zcl_devapi_util=>effective_limit( iv_requested = 50 iv_configured = 0 iv_default = 500 ) exp = 50 ).
    cl_abap_unit_assert=>assert_equals( act = zcl_devapi_util=>effective_limit( iv_requested = 900 iv_configured = 0 iv_default = 500 ) exp = 500 ).
    cl_abap_unit_assert=>assert_equals( act = zcl_devapi_util=>effective_limit( iv_requested = 900 iv_configured = 100 iv_default = 500 ) exp = 100 ).
    cl_abap_unit_assert=>assert_equals( act = zcl_devapi_util=>effective_limit( iv_requested = 0 iv_configured = 2000 iv_default = 500 ) exp = 2000 ).
  ENDMETHOD.


  METHOD split_and_page.
    DATA(lv_text) = |a{ cl_abap_char_utilities=>cr_lf }b{ cl_abap_char_utilities=>newline }c|.
    DATA(lt_lines) = zcl_devapi_util=>split_lines( lv_text ).
    cl_abap_unit_assert=>assert_equals( act = lines( lt_lines ) exp = 3 ).
    cl_abap_unit_assert=>assert_equals( act = lt_lines[ 2 ] exp = `b` ).

    zcl_devapi_util=>page_lines( EXPORTING it_lines = lt_lines iv_start = 2 iv_max = 1
                                 IMPORTING et_lines = DATA(lt_page) ev_truncated = DATA(lv_trunc) ).
    cl_abap_unit_assert=>assert_equals( act = lt_page exp = VALUE string_table( ( `b` ) ) ).
    cl_abap_unit_assert=>assert_true( lv_trunc ).

    zcl_devapi_util=>page_lines( EXPORTING it_lines = lt_lines iv_start = 2 iv_max = 10
                                 IMPORTING et_lines = lt_page ev_truncated = lv_trunc ).
    cl_abap_unit_assert=>assert_equals( act = lines( lt_page ) exp = 2 ).
    cl_abap_unit_assert=>assert_false( lv_trunc ).

    DATA(lv_ddl) = |define view x as select from t001 \{ bukrs \}{ cl_abap_char_utilities=>cr_lf }|
                && |/*+[internal] \{{ cl_abap_char_utilities=>newline }"BASEINFO":\{\}{ cl_abap_char_utilities=>newline }\}*/|.
    cl_abap_unit_assert=>assert_equals( act = zcl_devapi_util=>strip_ddl_internal( lv_ddl )
                                        exp = `define view x as select from t001 { bukrs }` ).
    cl_abap_unit_assert=>assert_equals( act = zcl_devapi_util=>strip_ddl_internal( `a` ) exp = `a` ).

    zcl_devapi_util=>page_lines( EXPORTING it_lines = lt_lines iv_start = 9 iv_max = 10
                                 IMPORTING et_lines = lt_page ev_truncated = lv_trunc ).
    cl_abap_unit_assert=>assert_initial( lt_page ).
  ENDMETHOD.


  METHOD name_validation.
    cl_abap_unit_assert=>assert_equals( act = zcl_devapi_util=>require_name( iv_value = `zcl_foo` iv_param = `x` )
                                        exp = `ZCL_FOO` ).
    TRY.
        zcl_devapi_util=>require_name( iv_value = `ZCL'FOO` iv_param = `x` ).
        cl_abap_unit_assert=>fail( msg = 'BAD_REQUEST expected' ).
      CATCH zcx_devapi INTO DATA(lx).
        cl_abap_unit_assert=>assert_equals( act = lx->mv_code exp = zcx_devapi=>c_code-bad_request ).
    ENDTRY.
    TRY.
        zcl_devapi_util=>require_name( iv_value = `` iv_param = `x` ).
        cl_abap_unit_assert=>fail( msg = 'BAD_REQUEST expected' ).
      CATCH zcx_devapi INTO lx.
        cl_abap_unit_assert=>assert_equals( act = lx->mv_code exp = zcx_devapi=>c_code-bad_request ).
    ENDTRY.
  ENDMETHOD.

ENDCLASS.
