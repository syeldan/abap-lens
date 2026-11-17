"! <p class="shorttext synchronized">ZDEVAPI object.structure - includes, methods, FMs</p>
"! CLAS: class includes + methods (own, redefined, interface implementations) + relations.
"! INTF: section include + methods. FUGR: includes + function modules. PROG: include list
"! (flat, as RS_GET_ALL_INCLUDES returns it).
CLASS zcl_devapi_op_structure DEFINITION
  PUBLIC
  FINAL
  CREATE PUBLIC.

  PUBLIC SECTION.
    INTERFACES zif_devapi_operation.

    CONSTANTS c_id TYPE zdevapi_d_op VALUE 'object.structure'.

  PRIVATE SECTION.
    TYPES:
      BEGIN OF ty_params,
        object_type TYPE string,
        object_name TYPE string,
      END OF ty_params,
      BEGIN OF ty_request,
        params TYPE ty_params,
      END OF ty_request,
      BEGIN OF ty_include,
        name TYPE string,
        kind TYPE string,
      END OF ty_include,
      ty_includes TYPE STANDARD TABLE OF ty_include WITH EMPTY KEY,
      BEGIN OF ty_method,
        name       TYPE string,
        include    TYPE string,
        kind       TYPE string,  " own | redefinition | interface
        visibility TYPE string,  " public | protected | private
        level      TYPE string,  " instance | static
        abstract   TYPE abap_bool,
      END OF ty_method,
      ty_methods TYPE STANDARD TABLE OF ty_method WITH EMPTY KEY,
      BEGIN OF ty_function,
        name    TYPE string,
        include TYPE string,
      END OF ty_function,
      ty_functions TYPE STANDARD TABLE OF ty_function WITH EMPTY KEY,
      BEGIN OF ty_data,
        object_type  TYPE string,
        object_name  TYPE string,
        package      TYPE string,
        main_program TYPE string,
        superclass   TYPE string,
        interfaces   TYPE string_table,
        includes     TYPE ty_includes,
        methods      TYPE ty_methods,
        functions    TYPE ty_functions,
      END OF ty_data.

    METHODS structure_class
      IMPORTING iv_name TYPE string
                ir_data TYPE REF TO ty_data
      RAISING   zcx_devapi.

    METHODS structure_interface
      IMPORTING iv_name TYPE string
                ir_data TYPE REF TO ty_data.

    METHODS structure_fugr
      IMPORTING iv_name TYPE string
                ir_data TYPE REF TO ty_data
      RAISING   zcx_devapi.

    METHODS structure_prog
      IMPORTING iv_name TYPE string
                ir_data TYPE REF TO ty_data
      RAISING   zcx_devapi.

    "! Own methods from SEOCOMPO/SEOCOMPODF (active version)
    METHODS own_methods
      IMPORTING iv_clsname        TYPE seoclsname
      RETURNING VALUE(rt_methods) TYPE ty_methods.

    METHODS get_includes
      IMPORTING iv_program         TYPE csequence
      RETURNING VALUE(rt_includes) TYPE string_table
      RAISING   zcx_devapi.

    CLASS-METHODS class_include_kind
      IMPORTING iv_include     TYPE csequence
      RETURNING VALUE(rv_kind) TYPE string.

ENDCLASS.



CLASS zcl_devapi_op_structure IMPLEMENTATION.

  METHOD zif_devapi_operation~get_id.
    rv_id = c_id.
  ENDMETHOD.


  METHOD zif_devapi_operation~get_required_actvt.
    rv_actvt = zif_devapi_operation=>c_actvt-display.
  ENDMETHOD.


  METHOD zif_devapi_operation~execute.
    DATA ls_request TYPE ty_request.
    zcl_devapi_util=>parse_request( EXPORTING iv_body = iv_body CHANGING cs_request = ls_request ).

    DATA(lv_type) = to_upper( condense( ls_request-params-object_type ) ).
    DATA(lv_name) = zcl_devapi_util=>require_name( iv_value = ls_request-params-object_name iv_param = `object_name` ).

    IF NOT matches( val = lv_type regex = `CLAS|INTF|FUGR|PROG` ).
      zcl_devapi_util=>raise_bad_request( `object.structure supports CLAS, INTF, FUGR, PROG` ).
    ENDIF.

    DATA(lv_devclass) = zcl_devapi_util=>get_package( iv_object = lv_type iv_obj_name = lv_name ).
    zcl_devapi_util=>check_display( iv_objtype = lv_type iv_objname = lv_name iv_devclass = lv_devclass ).

    DATA(lr_data) = NEW ty_data( object_type = lv_type object_name = lv_name package = lv_devclass ).

    CASE lv_type.
      WHEN 'CLAS'.
        structure_class( iv_name = lv_name ir_data = lr_data ).
      WHEN 'INTF'.
        structure_interface( iv_name = lv_name ir_data = lr_data ).
      WHEN 'FUGR'.
        structure_fugr( iv_name = lv_name ir_data = lr_data ).
      WHEN 'PROG'.
        structure_prog( iv_name = lv_name ir_data = lr_data ).
    ENDCASE.

    rs_result-data        = lr_data.
    rs_result-result_size = lines( lr_data->includes ) + lines( lr_data->methods ) + lines( lr_data->functions ).
  ENDMETHOD.


  METHOD structure_class.
    DATA lv_clsname TYPE seoclsname.
    lv_clsname = iv_name.
    ir_data->main_program = cl_oo_classname_service=>get_classpool_name( lv_clsname ).

    DATA lt_includes TYPE seoincl_t.
    cl_oo_classname_service=>get_all_class_includes(
      EXPORTING  class_name    = lv_clsname
      RECEIVING  result        = lt_includes
      EXCEPTIONS no_such_class = 1
                 OTHERS        = 2 ).
    IF sy-subrc <> 0.
      zcl_devapi_util=>raise_not_found( |Class { iv_name } has no includes| ).
    ENDIF.
    SORT lt_includes.
    LOOP AT lt_includes INTO DATA(lv_include).
      APPEND VALUE #( name = lv_include kind = class_include_kind( lv_include ) ) TO ir_data->includes.
    ENDLOOP.

    " Relations: 2 = inheritance, 1 = implemented interface
    SELECT refclsname, reltype FROM seometarel
      WHERE clsname = @lv_clsname AND version = '1'
      ORDER BY reltype, refclsname
      INTO TABLE @DATA(lt_rel).
    LOOP AT lt_rel INTO DATA(ls_rel).
      CASE ls_rel-reltype.
        WHEN '2'.
          ir_data->superclass = ls_rel-refclsname.
        WHEN '1'.
          APPEND CONV string( ls_rel-refclsname ) TO ir_data->interfaces.
      ENDCASE.
    ENDLOOP.

    DATA(lt_own) = own_methods( lv_clsname ).

    DATA lt_method_includes TYPE seop_methods_w_include.
    cl_oo_classname_service=>get_all_method_includes(
      EXPORTING  clsname            = lv_clsname
      RECEIVING  result             = lt_method_includes
      EXCEPTIONS class_not_existing = 1
                 OTHERS             = 2 ).
    IF sy-subrc <> 0.
      CLEAR lt_method_includes.
    ENDIF.

    LOOP AT lt_method_includes INTO DATA(ls_mi).
      DATA(lv_method) = CONV string( ls_mi-cpdkey-cpdname ).
      READ TABLE lt_own ASSIGNING FIELD-SYMBOL(<ls_own>) WITH KEY name = lv_method.
      IF sy-subrc = 0.
        <ls_own>-include = ls_mi-incname.
      ELSE.
        APPEND VALUE #( name    = lv_method
                        include = ls_mi-incname
                        kind    = COND #( WHEN lv_method CS '~' THEN `interface` ELSE `redefinition` ) ) TO lt_own.
      ENDIF.
    ENDLOOP.

    SORT lt_own BY name.
    ir_data->methods = lt_own.
  ENDMETHOD.


  METHOD structure_interface.
    DATA lv_clsname TYPE seoclsname.
    lv_clsname = iv_name.
    ir_data->main_program = cl_oo_classname_service=>get_interfacepool_name( lv_clsname ).
    APPEND VALUE #( name = ir_data->main_program kind = `pool` ) TO ir_data->includes.
    APPEND VALUE #( name = cl_oo_classname_service=>get_intfsec_name( lv_clsname ) kind = `section` ) TO ir_data->includes.
    ir_data->methods = own_methods( lv_clsname ).
    SORT ir_data->methods BY name.
  ENDMETHOD.


  METHOD structure_fugr.
    ir_data->main_program = zcl_devapi_util=>fugr_main_program( iv_name ).
    LOOP AT get_includes( ir_data->main_program ) INTO DATA(lv_include).
      APPEND VALUE #( name = lv_include ) TO ir_data->includes.
    ENDLOOP.

    DATA lv_area TYPE enlfdir-area.
    lv_area = iv_name.
    SELECT e~funcname, f~pname, f~include
      FROM enlfdir AS e
      INNER JOIN tfdir AS f ON f~funcname = e~funcname
      WHERE e~area = @lv_area
      ORDER BY e~funcname
      INTO TABLE @DATA(lt_fm).
    LOOP AT lt_fm INTO DATA(ls_fm).
      DATA(lv_fm_include) = zcl_devapi_util=>function_include( iv_pname = ls_fm-pname iv_include = ls_fm-include ).
      APPEND VALUE #( name = ls_fm-funcname include = lv_fm_include ) TO ir_data->functions.
      READ TABLE ir_data->includes ASSIGNING FIELD-SYMBOL(<ls_inc>) WITH KEY name = lv_fm_include.
      IF sy-subrc = 0.
        <ls_inc>-kind = `function`.
      ENDIF.
    ENDLOOP.

    " Kind by naming convention for the rest (TOP, UXX, Fnn/Inn/Onn, ...)
    LOOP AT ir_data->includes ASSIGNING <ls_inc> WHERE kind IS INITIAL.
      DATA(lv_suffix) = substring( val = <ls_inc>-name off = strlen( <ls_inc>-name ) - 3 ).
      <ls_inc>-kind = COND #( WHEN <ls_inc>-name = ir_data->main_program THEN `main`
                              WHEN lv_suffix = 'TOP' THEN `top`
                              WHEN lv_suffix = 'UXX' THEN `function_list`
                              WHEN lv_suffix(1) = 'F' THEN `forms`
                              WHEN lv_suffix(1) = 'I' THEN `pai_modules`
                              WHEN lv_suffix(1) = 'O' THEN `pbo_modules`
                              WHEN lv_suffix(1) = 'P' THEN `local_classes`
                              WHEN lv_suffix(1) = 'T' THEN `local_types`
                              ELSE `other` ).
    ENDLOOP.
  ENDMETHOD.


  METHOD structure_prog.
    ir_data->main_program = iv_name.
    LOOP AT get_includes( iv_name ) INTO DATA(lv_include).
      APPEND VALUE #( name = lv_include kind = `include` ) TO ir_data->includes.
    ENDLOOP.
  ENDMETHOD.


  METHOD own_methods.
    SELECT c~cmpname, d~exposure, d~mtddecltyp, d~mtdabstrct
      FROM seocompo AS c
      INNER JOIN seocompodf AS d ON d~clsname = c~clsname AND d~cmpname = c~cmpname
      WHERE c~clsname = @iv_clsname
        AND c~cmptype = '1'
        AND d~version = '1'
      INTO TABLE @DATA(lt_rows).
    LOOP AT lt_rows INTO DATA(ls_row).
      APPEND VALUE #( name       = ls_row-cmpname
                      kind       = `own`
                      visibility = SWITCH #( ls_row-exposure WHEN '2' THEN `public`
                                                             WHEN '1' THEN `protected`
                                                             ELSE `private` )
                      level      = COND #( WHEN ls_row-mtddecltyp = '1' THEN `static` ELSE `instance` )
                      abstract   = xsdbool( ls_row-mtdabstrct = abap_true ) ) TO rt_methods.
    ENDLOOP.
  ENDMETHOD.


  METHOD get_includes.
    DATA lt_includes TYPE STANDARD TABLE OF progname WITH DEFAULT KEY.
    DATA lv_program TYPE syrepid.
    lv_program = iv_program.
    CALL FUNCTION 'RS_GET_ALL_INCLUDES'
      EXPORTING
        program      = lv_program
      TABLES
        includetab   = lt_includes
      EXCEPTIONS
        not_existent = 1
        no_program   = 2
        OTHERS       = 3.
    IF sy-subrc <> 0.
      zcl_devapi_util=>raise_not_found( |Program { iv_program } not found| ).
    ENDIF.
    SORT lt_includes.
    DELETE ADJACENT DUPLICATES FROM lt_includes.
    rt_includes = VALUE #( FOR lv_inc IN lt_includes ( CONV #( lv_inc ) ) ).
    " The main program itself is not part of INCLUDETAB
    INSERT CONV string( iv_program ) INTO rt_includes INDEX 1.
  ENDMETHOD.


  METHOD class_include_kind.
    " Class include = name padded with '=' to 30 characters + suffix
    DATA(lv_suffix) = condense( substring( val = iv_include off = 30 ) ).
    rv_kind = SWITCH #( lv_suffix
                        WHEN 'CP'    THEN `pool`
                        WHEN 'CU'    THEN `public_section`
                        WHEN 'CO'    THEN `protected_section`
                        WHEN 'CI'    THEN `private_section`
                        WHEN 'CCDEF' THEN `locals_def`
                        WHEN 'CCIMP' THEN `locals_imp`
                        WHEN 'CCMAC' THEN `macros`
                        WHEN 'CCAU'  THEN `testclasses`
                        WHEN 'CT'    THEN `typeref`
                        WHEN 'CL'    THEN `class_locals`
                        ELSE COND #( WHEN lv_suffix(2) = 'CM' THEN `method` ELSE to_lower( lv_suffix ) ) ).
  ENDMETHOD.

ENDCLASS.

