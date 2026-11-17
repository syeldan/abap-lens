"! <p class="shorttext synchronized">ZDEVAPI object.search - repository object search</p>
"! TADIR (R3TR, not deleted) by name pattern; function modules from TFDIR.
"! Hits without S_DEVELOP display are left out and counted in SKIPPED_UNAUTHORIZED.
"! CHANGED_ON: latest TRDIR UDAT of the object's includes (programs, classes, interfaces,
"! function groups/modules) or AS4DATE of the DDIC header (tables, types, CDS).
CLASS zcl_devapi_op_search DEFINITION
  PUBLIC
  FINAL
  CREATE PUBLIC.

  PUBLIC SECTION.
    INTERFACES zif_devapi_operation.

    CONSTANTS c_id TYPE zdevapi_d_op VALUE 'object.search'.
    CONSTANTS c_default_max TYPE i VALUE 500.

  PRIVATE SECTION.
    TYPES:
      BEGIN OF ty_params,
        pattern     TYPE string,
        object_type TYPE string,
        package     TYPE string,
        max         TYPE i,
      END OF ty_params,
      BEGIN OF ty_request,
        params TYPE ty_params,
      END OF ty_request,
      BEGIN OF ty_hit,
        type       TYPE string,
        name       TYPE string,
        package    TYPE string,
        author     TYPE string,
        created_on TYPE string,
        changed_on TYPE string,
      END OF ty_hit,
      ty_hits TYPE STANDARD TABLE OF ty_hit WITH EMPTY KEY,
      BEGIN OF ty_data,
        hits                 TYPE ty_hits,
        skipped_unauthorized TYPE i,
      END OF ty_data,
      ty_types    TYPE RANGE OF trobjtype,
      ty_packages TYPE RANGE OF devclass.

    METHODS search_tadir
      IMPORTING iv_like      TYPE string
                iv_type      TYPE string
                it_packages  TYPE ty_packages
                iv_fetch     TYPE i
      RETURNING VALUE(rt_hits) TYPE ty_hits.

    METHODS search_functions
      IMPORTING iv_like        TYPE string
                iv_package     TYPE string
                iv_fetch       TYPE i
      RETURNING VALUE(rt_hits) TYPE ty_hits.

    METHODS changed_on
      IMPORTING is_hit         TYPE ty_hit
      RETURNING VALUE(rv_date) TYPE d.

    "! Latest UDAT of the TRDIR entries matching an escaped LIKE pattern
    METHODS max_trdir_udat
      IMPORTING iv_like        TYPE string
      RETURNING VALUE(rv_date) TYPE d.

ENDCLASS.



CLASS zcl_devapi_op_search IMPLEMENTATION.

  METHOD zif_devapi_operation~get_id.
    rv_id = c_id.
  ENDMETHOD.


  METHOD zif_devapi_operation~get_required_actvt.
    rv_actvt = zif_devapi_operation=>c_actvt-display.
  ENDMETHOD.


  METHOD zif_devapi_operation~execute.
    DATA ls_request TYPE ty_request.
    zcl_devapi_util=>parse_request( EXPORTING iv_body = iv_body CHANGING cs_request = ls_request ).

    DATA(lv_pattern) = to_upper( condense( ls_request-params-pattern ) ).
    IF lv_pattern IS INITIAL OR NOT matches( val = lv_pattern regex = `[A-Z0-9_/*]{1,40}` ).
      zcl_devapi_util=>raise_bad_request( `Invalid "pattern" (A-Z 0-9 _ / and *, max 40)` ).
    ENDIF.
    DATA(lv_literal) = replace( val = lv_pattern sub = `*` with = `` occ = 0 ).
    IF lv_literal IS INITIAL.
      zcl_devapi_util=>raise_bad_request( `"pattern" needs at least one character besides *` ).
    ENDIF.

    DATA(lv_type) = to_upper( condense( ls_request-params-object_type ) ).
    IF lv_type IS NOT INITIAL
       AND NOT matches( val = lv_type regex = `PROG|INCL|CLAS|INTF|FUGR|FUNC|DDLS|TABL|DTEL|DOMA|TTYP|VIEW` ).
      zcl_devapi_util=>raise_bad_request( |object_type { lv_type } is not searchable| ).
    ENDIF.

    DATA lt_packages TYPE ty_packages.
    DATA(lv_package) = to_upper( condense( ls_request-params-package ) ).
    IF lv_package IS NOT INITIAL.
      IF NOT matches( val = lv_package regex = `[A-Z0-9_/*]{1,30}` ).
        zcl_devapi_util=>raise_bad_request( `Invalid "package"` ).
      ENDIF.
      " Package pattern: use CP semantics on the ABAP side (TADIR-DEVCLASS is CHAR30)
      lt_packages = VALUE #( ( sign = 'I' option = COND #( WHEN lv_package CA '*' THEN 'CP' ELSE 'EQ' )
                               low = lv_package ) ).
    ENDIF.

    DATA(lv_max) = zcl_devapi_util=>effective_limit( iv_requested  = ls_request-params-max
                                                    iv_configured = is_context-max_rows
                                                    iv_default    = c_default_max ).
    DATA(lv_fetch) = lv_max + 1.
    DATA(lv_like)  = zcl_devapi_util=>to_like_pattern( lv_pattern ).

    DATA lt_hits TYPE ty_hits.
    IF lv_type <> 'FUNC'.
      lt_hits = search_tadir( iv_like = lv_like iv_type = lv_type it_packages = lt_packages iv_fetch = lv_fetch ).
    ENDIF.
    IF lv_type IS INITIAL OR lv_type = 'FUNC'.
      APPEND LINES OF search_functions( iv_like = lv_like iv_package = lv_package iv_fetch = lv_fetch ) TO lt_hits.
    ENDIF.
    SORT lt_hits BY name type.

    DATA(lr_data) = NEW ty_data( ).
    LOOP AT lt_hits INTO DATA(ls_hit).
      " S_DEVELOP: includes are PROG, function modules belong to their FUGR
      DATA(lv_auth_type) = SWITCH string( ls_hit-type WHEN 'INCL' THEN `PROG` WHEN 'FUNC' THEN `FUGR` ELSE ls_hit-type ).
      DATA(lv_auth_name) = ls_hit-name.
      IF ls_hit-type = 'FUNC'.
        SELECT SINGLE pname FROM tfdir WHERE funcname = @ls_hit-name INTO @DATA(lv_pname).
        lv_auth_name = zcl_devapi_util=>fugr_of_main_program( lv_pname ).
      ENDIF.
      IF zcl_devapi_util=>is_display_allowed( iv_objtype  = lv_auth_type
                                              iv_objname  = lv_auth_name
                                              iv_devclass = CONV #( ls_hit-package ) ) = abap_false.
        lr_data->skipped_unauthorized = lr_data->skipped_unauthorized + 1.
        CONTINUE.
      ENDIF.
      IF lines( lr_data->hits ) >= lv_max.
        rs_result-truncated = abap_true.
        EXIT.
      ENDIF.
      ls_hit-changed_on = zcl_devapi_util=>iso_date( changed_on( ls_hit ) ).
      APPEND ls_hit TO lr_data->hits.
    ENDLOOP.

    rs_result-data        = lr_data.
    rs_result-result_size = lines( lr_data->hits ).
  ENDMETHOD.


  METHOD search_tadir.
    DATA lt_objects TYPE ty_types.
    DATA lt_subc    TYPE RANGE OF trdir-subc.

    CASE iv_type.
      WHEN ''.
        lt_objects = VALUE #( sign = 'I' option = 'EQ'
                              ( low = 'PROG' ) ( low = 'CLAS' ) ( low = 'INTF' ) ( low = 'FUGR' )
                              ( low = 'DDLS' ) ( low = 'TABL' ) ( low = 'DTEL' ) ( low = 'DOMA' )
                              ( low = 'TTYP' ) ( low = 'VIEW' ) ).
      WHEN 'PROG'.
        lt_objects = VALUE #( ( sign = 'I' option = 'EQ' low = 'PROG' ) ).
        lt_subc    = VALUE #( ( sign = 'E' option = 'EQ' low = 'I' ) ).
      WHEN 'INCL'.
        lt_objects = VALUE #( ( sign = 'I' option = 'EQ' low = 'PROG' ) ).
        lt_subc    = VALUE #( ( sign = 'I' option = 'EQ' low = 'I' ) ).
      WHEN OTHERS.
        lt_objects = VALUE #( ( sign = 'I' option = 'EQ' low = iv_type ) ).
    ENDCASE.

    IF lt_subc IS INITIAL.
      SELECT t~object, t~obj_name, t~devclass, t~author, t~created_on, r~subc
        FROM tadir AS t
        LEFT OUTER JOIN trdir AS r ON r~name = t~obj_name
        WHERE t~pgmid = 'R3TR'
          AND t~object IN @lt_objects
          AND t~obj_name LIKE @iv_like ESCAPE '#'
          AND t~devclass IN @it_packages
          AND t~delflag = @space
        ORDER BY t~obj_name, t~object
        INTO TABLE @DATA(lt_rows)
        UP TO @iv_fetch ROWS.
    ELSE.
      SELECT t~object, t~obj_name, t~devclass, t~author, t~created_on, r~subc
        FROM tadir AS t
        INNER JOIN trdir AS r ON r~name = t~obj_name
        WHERE t~pgmid = 'R3TR'
          AND t~object IN @lt_objects
          AND t~obj_name LIKE @iv_like ESCAPE '#'
          AND t~devclass IN @it_packages
          AND t~delflag = @space
          AND r~subc IN @lt_subc
        ORDER BY t~obj_name, t~object
        INTO TABLE @lt_rows
        UP TO @iv_fetch ROWS.
    ENDIF.

    LOOP AT lt_rows INTO DATA(ls_row).
      APPEND VALUE #( type       = COND #( WHEN ls_row-object = 'PROG' AND ls_row-subc = 'I' THEN `INCL`
                                           ELSE CONV string( ls_row-object ) )
                      name       = ls_row-obj_name
                      package    = ls_row-devclass
                      author     = ls_row-author
                      created_on = zcl_devapi_util=>iso_date( ls_row-created_on ) ) TO rt_hits.
    ENDLOOP.
  ENDMETHOD.


  METHOD search_functions.
    SELECT funcname, pname FROM tfdir
      WHERE funcname LIKE @iv_like ESCAPE '#'
      ORDER BY funcname
      INTO TABLE @DATA(lt_funcs)
      UP TO @iv_fetch ROWS.

    LOOP AT lt_funcs INTO DATA(ls_func).
      DATA(lv_fugr) = zcl_devapi_util=>fugr_of_main_program( ls_func-pname ).
      DATA lv_fugr_name TYPE sobj_name.
      lv_fugr_name = lv_fugr.
      SELECT SINGLE devclass, author, created_on FROM tadir
        WHERE pgmid = 'R3TR' AND object = 'FUGR' AND obj_name = @lv_fugr_name AND delflag = @space
        INTO @DATA(ls_tadir).
      IF sy-subrc <> 0.
        CONTINUE.
      ENDIF.
      IF iv_package IS NOT INITIAL AND NOT ls_tadir-devclass CP iv_package.
        CONTINUE.
      ENDIF.
      APPEND VALUE #( type       = `FUNC`
                      name       = ls_func-funcname
                      package    = ls_tadir-devclass
                      author     = ls_tadir-author
                      created_on = zcl_devapi_util=>iso_date( ls_tadir-created_on ) ) TO rt_hits.
    ENDLOOP.
  ENDMETHOD.


  METHOD changed_on.
    DATA lv_name TYPE c LENGTH 40.
    lv_name = is_hit-name.

    CASE is_hit-type.
      WHEN 'PROG' OR 'INCL'.
        SELECT SINGLE udat FROM trdir WHERE name = @lv_name INTO @rv_date.
      WHEN 'CLAS' OR 'INTF'.
        " All class/interface includes start with the name padded with '=' to 30 characters
        DATA lv_pool_prefix TYPE c LENGTH 30.
        lv_pool_prefix = lv_name.
        TRANSLATE lv_pool_prefix USING ' ='.
        rv_date = max_trdir_udat( zcl_devapi_util=>escape_like( lv_pool_prefix ) && `%` ).
      WHEN 'FUGR'.
        DATA(lv_main) = zcl_devapi_util=>fugr_main_program( is_hit-name ).
        SELECT SINGLE udat FROM trdir WHERE name = @lv_main INTO @rv_date.
        " Includes: [/NS/]L<group> + exactly 3 characters (unescaped _ = one character)
        DATA(lv_incl) = zcl_devapi_util=>function_include( iv_pname = lv_main iv_include = `` ).
        DATA(lv_incl_prefix) = substring( val = lv_incl len = strlen( lv_incl ) - 1 ).  " drop the trailing 'U'
        DATA(lv_incl_date) = max_trdir_udat( zcl_devapi_util=>escape_like( lv_incl_prefix ) && `___` ).
        IF lv_incl_date > rv_date.
          rv_date = lv_incl_date.
        ENDIF.
      WHEN 'FUNC'.
        SELECT SINGLE pname, include FROM tfdir WHERE funcname = @is_hit-name INTO @DATA(ls_tfdir).
        IF sy-subrc = 0.
          DATA(lv_fm_incl) = zcl_devapi_util=>function_include( iv_pname = ls_tfdir-pname iv_include = ls_tfdir-include ).
          SELECT SINGLE udat FROM trdir WHERE name = @lv_fm_incl INTO @rv_date.
        ENDIF.
      WHEN 'TABL'.
        SELECT SINGLE as4date FROM dd02l WHERE tabname = @lv_name AND as4local = 'A' INTO @rv_date.
      WHEN 'VIEW'.
        SELECT SINGLE as4date FROM dd25l WHERE viewname = @lv_name AND as4local = 'A' INTO @rv_date.
      WHEN 'DTEL'.
        SELECT SINGLE as4date FROM dd04l WHERE rollname = @lv_name AND as4local = 'A' INTO @rv_date.
      WHEN 'DOMA'.
        SELECT SINGLE as4date FROM dd01l WHERE domname = @lv_name AND as4local = 'A' INTO @rv_date.
      WHEN 'TTYP'.
        SELECT SINGLE as4date FROM dd40l WHERE typename = @lv_name AND as4local = 'A' INTO @rv_date.
      WHEN 'DDLS'.
        SELECT SINGLE as4date FROM ddddlsrc WHERE ddlname = @lv_name AND as4local = 'A' INTO @rv_date.
    ENDCASE.
  ENDMETHOD.


  METHOD max_trdir_udat.
    SELECT MAX( udat ) FROM trdir WHERE name LIKE @iv_like ESCAPE '#' INTO @rv_date.
  ENDMETHOD.

ENDCLASS.

