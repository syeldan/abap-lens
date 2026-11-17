*"* Local test class of ZCL_DEVAPI_ROUTER (paste into "Test Classes" / CCAU include)

CLASS ltc_router DEFINITION FINAL FOR TESTING
  DURATION SHORT
  RISK LEVEL HARMLESS.

  PRIVATE SECTION.
    METHODS every_id_resolves FOR TESTING.
    METHODS unknown_id_raises FOR TESTING.
ENDCLASS.


CLASS ltc_router IMPLEMENTATION.

  METHOD every_id_resolves.
    " Each registered id must create an operation whose GET_ID is the same id
    " and whose activity is 03 or 16.
    DATA(lt_ids) = zcl_devapi_router=>get_operation_ids( ).
    LOOP AT lt_ids INTO DATA(lv_id).
      TRY.
          DATA(lo_op) = zcl_devapi_router=>get_operation( lv_id ).
        CATCH zcx_devapi INTO DATA(lx).
          cl_abap_unit_assert=>fail( msg = |{ lv_id }: { lx->get_text( ) }| ).
      ENDTRY.
      cl_abap_unit_assert=>assert_equals( act = lo_op->get_id( ) exp = lv_id ).
      DATA(lv_actvt) = lo_op->get_required_actvt( ).
      cl_abap_unit_assert=>assert_true(
        act = xsdbool( lv_actvt = zif_devapi_operation=>c_actvt-display
                    OR lv_actvt = zif_devapi_operation=>c_actvt-execute )
        msg = |{ lv_id }: activity { lv_actvt }| ).
    ENDLOOP.
  ENDMETHOD.


  METHOD unknown_id_raises.
    TRY.
        zcl_devapi_router=>get_operation( 'no.such.operation' ).
        cl_abap_unit_assert=>fail( msg = 'UNKNOWN_OPERATION expected' ).
      CATCH zcx_devapi INTO DATA(lx).
        cl_abap_unit_assert=>assert_equals( act = lx->mv_code
                                            exp = zcx_devapi=>c_code-unknown_operation ).
        cl_abap_unit_assert=>assert_equals( act = lx->mv_http_status exp = 400 ).
    ENDTRY.
  ENDMETHOD.

ENDCLASS.
