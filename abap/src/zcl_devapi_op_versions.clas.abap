"! <p class="shorttext synchronized">ZDEVAPI object.versions - version directory (VRSD)</p>
"! VRSD version types per object type: PROG/INCL REPS, CLAS CLSD/CPUB/CPRO/CPRI/METH/CINC,
"! INTF INTF, FUNC FUNC, DDLS DDLS, TABL TABD, DTEL DTED, DOMA DOMD, VIEW VIED, TTYP TTYD.
"! VERSNO 00000 is the current version (the request that last changed it).
CLASS zcl_devapi_op_versions DEFINITION
  PUBLIC
  FINAL
  CREATE PUBLIC.

  PUBLIC SECTION.
    INTERFACES zif_devapi_operation.

    CONSTANTS c_id TYPE zdevapi_d_op VALUE 'object.versions'.
    CONSTANTS c_default_max TYPE i VALUE 500.

  PRIVATE SECTION.
    TYPES:
      BEGIN OF ty_params,
        object_type TYPE string,
        object_name TYPE string,
        max         TYPE i,
      END OF ty_params,
      BEGIN OF ty_request,
        params TYPE ty_params,
      END OF ty_request,
      BEGIN OF ty_version,
        version_type TYPE string,   " VRSD-OBJTYPE
        part         TYPE string,   " method / include for class sub-objects, else empty
        version_no   TYPE string,
        current      TYPE abap_bool,
        request      TYPE string,
        author       TYPE string,
        date         TYPE string,
        time         TYPE string,
      END OF ty_version,
      ty_versions TYPE STANDARD TABLE OF ty_version WITH EMPTY KEY,
      BEGIN OF ty_data,
        object_type TYPE string,
        object_name TYPE string,
        versions    TYPE ty_versions,
      END OF ty_data.

ENDCLASS.



CLASS zcl_devapi_op_versions IMPLEMENTATION.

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

    " Authorization object (TADIR) and VRSD version types
    DATA lt_vtypes TYPE RANGE OF vrsd-objtype.
    DATA(lv_auth_type) = lv_type.
    DATA(lv_auth_name) = lv_name.
    DATA(lv_like) = zcl_devapi_util=>escape_like( lv_name ).

    CASE lv_type.
      WHEN 'PROG' OR 'INCL'.
        lv_auth_type = `PROG`.
        lt_vtypes = VALUE #( ( sign = 'I' option = 'EQ' low = 'REPS' ) ).
      WHEN 'CLAS'.
        lt_vtypes = VALUE #( sign = 'I' option = 'EQ' ( low = 'CLSD' ) ( low = 'CPUB' ) ( low = 'CPRO' )
                                                      ( low = 'CPRI' ) ( low = 'METH' ) ( low = 'CINC' ) ).
        lv_like = lv_like && `%`.
      WHEN 'INTF'.
        lt_vtypes = VALUE #( ( sign = 'I' option = 'EQ' low = 'INTF' ) ).
      WHEN 'FUNC'.
        DATA lv_funcname TYPE tfdir-funcname.
        lv_funcname = lv_name.
        SELECT SINGLE pname FROM tfdir WHERE funcname = @lv_funcname INTO @DATA(lv_pname).
        IF sy-subrc <> 0.
          zcl_devapi_util=>raise_not_found( |Function module { lv_name } not found| ).
        ENDIF.
        lv_auth_type = `FUGR`.
        lv_auth_name = zcl_devapi_util=>fugr_of_main_program( lv_pname ).
        lt_vtypes = VALUE #( ( sign = 'I' option = 'EQ' low = 'FUNC' ) ).
      WHEN 'DDLS'.
        lt_vtypes = VALUE #( ( sign = 'I' option = 'EQ' low = 'DDLS' ) ).
      WHEN 'TABL'.
        lt_vtypes = VALUE #( ( sign = 'I' option = 'EQ' low = 'TABD' ) ).
      WHEN 'DTEL'.
        lt_vtypes = VALUE #( ( sign = 'I' option = 'EQ' low = 'DTED' ) ).
      WHEN 'DOMA'.
        lt_vtypes = VALUE #( ( sign = 'I' option = 'EQ' low = 'DOMD' ) ).
      WHEN 'VIEW'.
        lt_vtypes = VALUE #( ( sign = 'I' option = 'EQ' low = 'VIED' ) ).
      WHEN 'TTYP'.
        lt_vtypes = VALUE #( ( sign = 'I' option = 'EQ' low = 'TTYD' ) ).
      WHEN 'FUGR'.
        zcl_devapi_util=>raise_bad_request( `Versions are per function module or include: use FUNC or INCL` ).
      WHEN OTHERS.
        zcl_devapi_util=>raise_bad_request( |object.versions does not support "{ lv_type }"| ).
    ENDCASE.

    DATA(lv_devclass) = zcl_devapi_util=>get_package( iv_object = lv_auth_type iv_obj_name = lv_auth_name ).
    zcl_devapi_util=>check_display( iv_objtype = lv_auth_type iv_objname = lv_auth_name iv_devclass = lv_devclass ).

    DATA(lv_max) = zcl_devapi_util=>effective_limit( iv_requested  = ls_request-params-max
                                                    iv_configured = is_context-max_rows
                                                    iv_default    = c_default_max ).

    SELECT objtype, objname, versno, korrnum, author, datum, zeit FROM vrsd
      WHERE objtype IN @lt_vtypes AND objname LIKE @lv_like ESCAPE '#'
      INTO TABLE @DATA(lt_vrsd).

    " CLAS: keep only this class (METH: name padded to 30 + method; CINC: name padded with '=')
    IF lv_type = 'CLAS'.
      DATA lv_cls TYPE c LENGTH 30.
      DATA lv_pool_prefix TYPE c LENGTH 30.
      lv_cls = lv_name.
      lv_pool_prefix = lv_name.
      TRANSLATE lv_pool_prefix USING ' ='.
      DELETE lt_vrsd WHERE NOT ( objname = lv_cls OR objname(30) = lv_cls OR objname(30) = lv_pool_prefix ).
    ENDIF.

    " Newest first; current version (00000) on top of each part
    SORT lt_vrsd BY datum DESCENDING zeit DESCENDING versno ASCENDING.

    DATA(lr_data) = NEW ty_data( object_type = lv_type object_name = lv_name ).
    LOOP AT lt_vrsd INTO DATA(ls_vrsd).
      IF lines( lr_data->versions ) >= lv_max.
        rs_result-truncated = abap_true.
        EXIT.
      ENDIF.
      APPEND VALUE #( version_type = ls_vrsd-objtype
                      part         = COND #( WHEN strlen( ls_vrsd-objname ) > 30
                                             THEN condense( substring( val = ls_vrsd-objname off = 30 ) ) )
                      version_no   = ls_vrsd-versno
                      current      = xsdbool( ls_vrsd-versno = 0 )
                      request      = ls_vrsd-korrnum
                      author       = ls_vrsd-author
                      date         = zcl_devapi_util=>iso_date( ls_vrsd-datum )
                      time         = zcl_devapi_util=>iso_time( ls_vrsd-zeit ) ) TO lr_data->versions.
    ENDLOOP.

    rs_result-data        = lr_data.
    rs_result-result_size = lines( lr_data->versions ).
  ENDMETHOD.

ENDCLASS.

