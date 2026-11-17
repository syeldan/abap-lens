*"* Local test class of ZCL_DEVAPI_OP_AUNIT (Test Classes / CCAU include)
*"* The run itself is compared with ADT; here: status rule and input checks.
*"* (It does not call aunit.run on itself: no nested ABAP Unit task.)

CLASS ltc_aunit DEFINITION DEFERRED.
CLASS zcl_devapi_op_aunit DEFINITION LOCAL FRIENDS ltc_aunit.

CLASS ltc_aunit DEFINITION FINAL FOR TESTING
  DURATION SHORT
  RISK LEVEL HARMLESS.

  PRIVATE SECTION.
    METHODS status_rule FOR TESTING.
    METHODS rejects_bad_input FOR TESTING.
ENDCLASS.


CLASS ltc_aunit IMPLEMENTATION.

  METHOD status_rule.
    cl_abap_unit_assert=>assert_equals( act = zcl_devapi_op_aunit=>status_of( VALUE #( ) ) exp = `passed` ).
    cl_abap_unit_assert=>assert_equals(
      act = zcl_devapi_op_aunit=>status_of( VALUE #( ( kind = `failure` level = `critical` ) ) )
      exp = `failed` ).
    cl_abap_unit_assert=>assert_equals(
      act = zcl_devapi_op_aunit=>status_of( VALUE #( ( kind = `error` level = `fatal` ) ) )
      exp = `failed` ).
    cl_abap_unit_assert=>assert_equals(
      act = zcl_devapi_op_aunit=>status_of( VALUE #( ( kind = `failure` level = `tolerable` ) ) )
      exp = `warning` ).
    cl_abap_unit_assert=>assert_equals(
      act = zcl_devapi_op_aunit=>status_of( VALUE #( ( kind = `warning` level = `critical` ) ) )
      exp = `warning` ).
    cl_abap_unit_assert=>assert_equals(
      act = zcl_devapi_op_aunit=>status_of( VALUE #( ( kind = `information` level = `information` ) ) )
      exp = `passed` ).
  ENDMETHOD.


  METHOD rejects_bad_input.
    DATA(lo_cut) = NEW zcl_devapi_op_aunit( ).
    DATA(lt_bodies) = VALUE string_table(
      ( `{"params":{"object_type":"INTF","object_name":"ZIF_A"}}` )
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
