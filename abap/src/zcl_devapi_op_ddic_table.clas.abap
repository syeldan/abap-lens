"! <p class="shorttext synchronized">ZDEVAPI ddic.table - table/structure definition</p>
"! DDIF_TABL_GET (header, technical settings, own field list with .INCLUDE rows) and
"! DDIF_FIELDINFO_GET (fields with includes/appends expanded). Never reads table contents.
CLASS zcl_devapi_op_ddic_table DEFINITION
  PUBLIC
  FINAL
  CREATE PUBLIC.

  PUBLIC SECTION.
    INTERFACES zif_devapi_operation.

    CONSTANTS c_id TYPE zdevapi_d_op VALUE 'ddic.table'.
    CONSTANTS c_default_max_fields TYPE i VALUE 2000.

  PRIVATE SECTION.
    TYPES:
      BEGIN OF ty_params,
        object_name TYPE string,
        table_name  TYPE string,  " alias of object_name
        max         TYPE i,
      END OF ty_params,
      BEGIN OF ty_request,
        params TYPE ty_params,
      END OF ty_request,
      BEGIN OF ty_field,
        position     TYPE i,
        name         TYPE string,
        key          TYPE abap_bool,
        data_element TYPE string,
        domain       TYPE string,
        type         TYPE string,
        length       TYPE i,
        decimals     TYPE i,
        description  TYPE string,
        include      TYPE string,  " structure the field comes from (DFIES-PRECFIELD)
        check_table  TYPE string,
      END OF ty_field,
      ty_fields TYPE STANDARD TABLE OF ty_field WITH EMPTY KEY,
      BEGIN OF ty_include,
        position TYPE i,
        kind     TYPE string,  " .INCLUDE | .APPEND | .INCLU-<suffix>
        name     TYPE string,
        group    TYPE string,
      END OF ty_include,
      ty_includes TYPE STANDARD TABLE OF ty_include WITH EMPTY KEY,
      BEGIN OF ty_data,
        name             TYPE string,
        description      TYPE string,
        table_class      TYPE string,   " TRANSP | INTTAB | APPEND | VIEW | POOL | CLUSTER
        delivery_class   TYPE string,
        client_dependent TYPE abap_bool,
        enhancement_cat  TYPE string,
        data_class       TYPE string,
        size_category    TYPE string,
        buffering        TYPE string,   " not_allowed | allowed_off | on
        buffering_type   TYPE string,
        package          TYPE string,
        changed_by       TYPE string,
        changed_on       TYPE string,
        key_fields       TYPE string_table,
        includes         TYPE ty_includes,
        fields           TYPE ty_fields,
      END OF ty_data.

ENDCLASS.



CLASS zcl_devapi_op_ddic_table IMPLEMENTATION.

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
                              ELSE ls_request-params-table_name )
      iv_param = `object_name` ).
    IF strlen( lv_name ) > 30.
      zcl_devapi_util=>raise_bad_request( `Table names have at most 30 characters` ).
    ENDIF.

    DATA(lv_devclass) = zcl_devapi_util=>get_package( iv_object = 'TABL' iv_obj_name = lv_name ).
    zcl_devapi_util=>check_display( iv_objtype = 'TABL' iv_objname = lv_name iv_devclass = lv_devclass ).

    DATA lv_ddname TYPE ddobjname.
    DATA ls_dd02v TYPE dd02v.
    DATA ls_dd09v TYPE dd09v.
    DATA lt_dd03p TYPE STANDARD TABLE OF dd03p WITH DEFAULT KEY.
    DATA lv_state TYPE ddgotstate.
    lv_ddname = lv_name.

    CALL FUNCTION 'DDIF_TABL_GET'
      EXPORTING
        name          = lv_ddname
        state         = 'A'
        langu         = sy-langu
      IMPORTING
        gotstate      = lv_state
        dd02v_wa      = ls_dd02v
        dd09l_wa      = ls_dd09v
      TABLES
        dd03p_tab     = lt_dd03p
      EXCEPTIONS
        illegal_input = 1
        OTHERS        = 2.
    IF sy-subrc <> 0 OR lv_state IS INITIAL.
      zcl_devapi_util=>raise_not_found( |Table { lv_name } has no active version| ).
    ENDIF.

    DATA(lr_data) = NEW ty_data(
      name             = lv_name
      description      = ls_dd02v-ddtext
      table_class      = ls_dd02v-tabclass
      delivery_class   = ls_dd02v-contflag
      client_dependent = ls_dd02v-clidep
      enhancement_cat  = ls_dd02v-exclass
      data_class       = ls_dd09v-tabart
      size_category    = ls_dd09v-tabkat
      buffering        = COND #( WHEN ls_dd09v-bufallow = 'X' THEN `on`
                                 WHEN ls_dd09v-bufallow = 'A' THEN `allowed_off`
                                 WHEN ls_dd02v-tabclass = 'TRANSP' THEN `not_allowed` )
      buffering_type   = ls_dd09v-pufferung
      package          = lv_devclass
      changed_by       = ls_dd02v-as4user
      changed_on       = zcl_devapi_util=>iso_date( ls_dd02v-as4date ) ).

    " .INCLUDE / .APPEND rows of the table's own definition
    LOOP AT lt_dd03p INTO DATA(ls_dd03p) WHERE fieldname(1) = '.'.
      APPEND VALUE #( position = ls_dd03p-position
                      kind     = ls_dd03p-fieldname
                      name     = ls_dd03p-precfield
                      group    = ls_dd03p-groupname ) TO lr_data->includes.
    ENDLOOP.

    " Expanded field list
    DATA lt_dfies TYPE STANDARD TABLE OF dfies WITH DEFAULT KEY.
    CALL FUNCTION 'DDIF_FIELDINFO_GET'
      EXPORTING
        tabname        = lv_ddname
        langu          = sy-langu
      TABLES
        dfies_tab      = lt_dfies
      EXCEPTIONS
        not_found      = 1
        internal_error = 2
        OTHERS         = 3.
    IF sy-subrc <> 0.
      zcl_devapi_util=>raise_not_found( |No runtime field info for { lv_name }| ).
    ENDIF.

    DATA(lv_max) = zcl_devapi_util=>effective_limit( iv_requested  = ls_request-params-max
                                                    iv_configured = is_context-max_rows
                                                    iv_default    = c_default_max_fields ).
    LOOP AT lt_dfies INTO DATA(ls_dfies).
      IF ls_dfies-keyflag = abap_true.
        APPEND CONV string( ls_dfies-fieldname ) TO lr_data->key_fields.
      ENDIF.
      IF lines( lr_data->fields ) >= lv_max.
        rs_result-truncated = abap_true.
        CONTINUE.  " keep collecting key fields
      ENDIF.
      APPEND VALUE #( position     = ls_dfies-position
                      name         = ls_dfies-fieldname
                      key          = ls_dfies-keyflag
                      data_element = ls_dfies-rollname
                      domain       = ls_dfies-domname
                      type         = ls_dfies-datatype
                      length       = ls_dfies-leng
                      decimals     = ls_dfies-decimals
                      description  = ls_dfies-fieldtext
                      include      = ls_dfies-precfield
                      check_table  = ls_dfies-checktable ) TO lr_data->fields.
    ENDLOOP.

    rs_result-data        = lr_data.
    rs_result-result_size = lines( lr_data->fields ).
  ENDMETHOD.

ENDCLASS.

