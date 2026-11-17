*"* Local test class of ZCL_DEVAPI_OP_ATC (Test Classes / CCAU include)
*"* The ATC run itself is compared with ADT; here: pure helpers and input checks.

CLASS ltc_atc DEFINITION DEFERRED.
CLASS zcl_devapi_op_atc DEFINITION LOCAL FRIENDS ltc_atc.

CLASS ltc_atc DEFINITION FINAL FOR TESTING
  DURATION SHORT
  RISK LEVEL HARMLESS.

  PRIVATE SECTION.
    METHODS priority_mapping FOR TESTING.
    METHODS message_parameters FOR TESTING.
    METHODS rejects_bad_input FOR TESTING.
ENDCLASS.


CLASS ltc_atc IMPLEMENTATION.

  METHOD priority_mapping.
    cl_abap_unit_assert=>assert_equals( act = zcl_devapi_op_atc=>priority_of_kind( 'E' ) exp = 1 ).
    cl_abap_unit_assert=>assert_equals( act = zcl_devapi_op_atc=>priority_of_kind( 'W' ) exp = 2 ).
    cl_abap_unit_assert=>assert_equals( act = zcl_devapi_op_atc=>priority_of_kind( 'N' ) exp = 3 ).
  ENDMETHOD.


  METHOD message_parameters.
    DATA ls_finding TYPE scir_rest.
    ls_finding-param1 = `SELECT`.
    ls_finding-param2 = `TADIR`.
    ls_finding-param3 = 'X3'.
    cl_abap_unit_assert=>assert_equals(
      act = zcl_devapi_op_atc=>fill_params( iv_text = `DB Operation &1 for &2 found. &3 &4` is_finding = ls_finding )
      exp = `DB Operation SELECT for TADIR found. X3 ` ).
  ENDMETHOD.


  METHOD rejects_bad_input.
    DATA(lo_cut) = NEW zcl_devapi_op_atc( ).
    DATA(lt_bodies) = VALUE string_table(
      ( `{"params":{"object_type":"CLAS","object_name":"ZCL_A","check_variant":"BAD VARIANT"}}` )
      ( `{"params":{"object_type":"SICF","object_name":"ZDEVAPI"}}` )
      ( `{"params":{"object_type":"CLAS"}}` ) ).
    LOOP AT lt_bodies INTO DATA(lv_body).
      TRY.
          lo_cut->zif_devapi_operation~execute( iv_body = lv_body is_context = VALUE #( ) ).
          cl_abap_unit_assert=>fail( msg = |BAD_REQUEST expected: { lv_body }| ).
        CATCH zcx_devapi INTO DATA(lx).
          cl_abap_unit_assert=>assert_equals( act = lx->mv_code exp = zcx_devapi=>c_code-bad_request msg = lv_body ).
      ENDTRY.
    ENDLOOP.
  ENDMETHOD.

ENDCLASS.
