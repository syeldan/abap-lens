"! <p class="shorttext synchronized">ZDEVAPI static operation registry</p>
"! Maps an operation id to its class. The mapping is a fixed CASE: no class name is ever
"! built from request input. To add an operation:
"!   1. add the id to GET_OPERATION_IDS
"!   2. add a WHEN branch to GET_OPERATION
"! The unit test checks that both lists stay in sync.
CLASS zcl_devapi_router DEFINITION
  PUBLIC
  FINAL
  CREATE PRIVATE.

  PUBLIC SECTION.
    TYPES ty_op_ids TYPE STANDARD TABLE OF zdevapi_d_op WITH DEFAULT KEY.

    "! All registered operation ids (enabled or not)
    CLASS-METHODS get_operation_ids
      RETURNING VALUE(rt_ids) TYPE ty_op_ids.

    "! New instance for an operation id
    "! @raising zcx_devapi | UNKNOWN_OPERATION
    CLASS-METHODS get_operation
      IMPORTING iv_id        TYPE zdevapi_d_op
      RETURNING VALUE(ro_op) TYPE REF TO zif_devapi_operation
      RAISING   zcx_devapi.

ENDCLASS.



CLASS zcl_devapi_router IMPLEMENTATION.

  METHOD get_operation_ids.
    rt_ids = VALUE #( ( zcl_devapi_op_search=>c_id )
                      ( zcl_devapi_op_source=>c_id )
                      ( zcl_devapi_op_structure=>c_id )
                      ( zcl_devapi_op_ddic_table=>c_id )
                      ( zcl_devapi_op_ddic_cds=>c_id )
                      ( zcl_devapi_op_transport=>c_id )
                      ( zcl_devapi_op_versions=>c_id )
                      ( zcl_devapi_op_whereused=>c_id )
                      ( zcl_devapi_op_syntax=>c_id )
                      ( zcl_devapi_op_dumps_list=>c_id )
                      ( zcl_devapi_op_dumps_detail=>c_id )
                      ( zcl_devapi_op_atc=>c_id )
                      ( zcl_devapi_op_aunit=>c_id ) ).
  ENDMETHOD.


  METHOD get_operation.
    CASE iv_id.
      WHEN zcl_devapi_op_search=>c_id.
        ro_op = NEW zcl_devapi_op_search( ).
      WHEN zcl_devapi_op_source=>c_id.
        ro_op = NEW zcl_devapi_op_source( ).
      WHEN zcl_devapi_op_structure=>c_id.
        ro_op = NEW zcl_devapi_op_structure( ).
      WHEN zcl_devapi_op_ddic_table=>c_id.
        ro_op = NEW zcl_devapi_op_ddic_table( ).
      WHEN zcl_devapi_op_ddic_cds=>c_id.
        ro_op = NEW zcl_devapi_op_ddic_cds( ).
      WHEN zcl_devapi_op_transport=>c_id.
        ro_op = NEW zcl_devapi_op_transport( ).
      WHEN zcl_devapi_op_versions=>c_id.
        ro_op = NEW zcl_devapi_op_versions( ).
      WHEN zcl_devapi_op_whereused=>c_id.
        ro_op = NEW zcl_devapi_op_whereused( ).
      WHEN zcl_devapi_op_syntax=>c_id.
        ro_op = NEW zcl_devapi_op_syntax( ).
      WHEN zcl_devapi_op_dumps_list=>c_id.
        ro_op = NEW zcl_devapi_op_dumps_list( ).
      WHEN zcl_devapi_op_dumps_detail=>c_id.
        ro_op = NEW zcl_devapi_op_dumps_detail( ).
      WHEN zcl_devapi_op_atc=>c_id.
        ro_op = NEW zcl_devapi_op_atc( ).
      WHEN zcl_devapi_op_aunit=>c_id.
        ro_op = NEW zcl_devapi_op_aunit( ).
      WHEN OTHERS.
        RAISE EXCEPTION TYPE zcx_devapi
          EXPORTING
            iv_code    = zcx_devapi=>c_code-unknown_operation
            iv_message = |Unknown operation: { iv_id }|.
    ENDCASE.
  ENDMETHOD.

ENDCLASS.

