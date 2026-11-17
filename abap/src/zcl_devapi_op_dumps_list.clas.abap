"! <p class="shorttext synchronized">ZDEVAPI dumps.list - runtime errors (ST22 list)</p>
"! SNAP_BEG SEQNO '000' = one row per dump; its FLIST starts with the attributes
"! FC (error id), AP (program), AI (include), AL (line), XC (exception class).
"! Authorization exactly as ST22: CL_ST22_TOOLS=>CHECK_USER_AUTHORIZATION_ST22,
"! other clients only with CHECK_USER_AUTHORIZ_CLIENT = 'A' (S_ADMI_FCD ST22).
"! Also holds the helpers dumps.detail uses (key, FLIST, authorization).
CLASS zcl_devapi_op_dumps_list DEFINITION
  PUBLIC
  FINAL
  CREATE PUBLIC.

  PUBLIC SECTION.
    INTERFACES zif_devapi_operation.

    CONSTANTS c_id TYPE zdevapi_d_op VALUE 'dumps.list'.
    CONSTANTS c_default_max TYPE i VALUE 100.
    "! SNAP_BEG rows read at most for one call (program filter is applied after reading)
    CONSTANTS c_raw_cap TYPE i VALUE 20000.
    CONSTANTS c_key_sep TYPE c LENGTH 1 VALUE '|'.

    TYPES:
      BEGIN OF ty_snap_key,
        datum TYPE snap-datum,
        uzeit TYPE snap-uzeit,
        modno TYPE snap-modno,
        mandt TYPE snap-mandt,
        uname TYPE snap-uname,
        ahost TYPE snap-ahost,
      END OF ty_snap_key,
      BEGIN OF ty_flist_attr,
        error_id  TYPE string,
        program   TYPE string,
        include   TYPE string,
        line      TYPE i,
        exception TYPE string,
      END OF ty_flist_attr.

    "! FC/AP/AI/AL/XC from the first FLIST line (ID(2) LEN(3) VALUE(LEN) ...)
    CLASS-METHODS parse_flist
      IMPORTING iv_flist       TYPE csequence
      RETURNING VALUE(rs_attr) TYPE ty_flist_attr.

    "! yyyymmddhhmmss|modno|client|user|host
    CLASS-METHODS build_key
      IMPORTING is_key        TYPE ty_snap_key
      RETURNING VALUE(rv_key) TYPE string.

    CLASS-METHODS parse_key
      IMPORTING iv_key        TYPE csequence
      RETURNING VALUE(rs_key) TYPE ty_snap_key
      RAISING   zcx_devapi.

    "! ST22 authorization; ev_all_clients = other clients' dumps visible
    CLASS-METHODS check_st22
      EXPORTING ev_all_clients TYPE abap_bool
      RAISING   zcx_devapi.

  PRIVATE SECTION.
    TYPES:
      BEGIN OF ty_params,
        from_date TYPE string,
        to_date   TYPE string,
        user      TYPE string,
        program   TYPE string,
        max       TYPE i,
      END OF ty_params,
      BEGIN OF ty_request,
        params TYPE ty_params,
      END OF ty_request,
      BEGIN OF ty_dump,
        date      TYPE string,
        time      TYPE string,
        user      TYPE string,
        client    TYPE string,
        error_id  TYPE string,
        exception TYPE string,
        program   TYPE string,
        include   TYPE string,
        line      TYPE i,
        host      TYPE string,
        dump_key  TYPE string,
      END OF ty_dump,
      ty_dumps TYPE STANDARD TABLE OF ty_dump WITH EMPTY KEY,
      BEGIN OF ty_data,
        from_date   TYPE string,
        to_date     TYPE string,
        all_clients TYPE abap_bool,
        total       TYPE i,   " matching dumps (before max)
        dumps       TYPE ty_dumps,
      END OF ty_data.

    CLASS-METHODS to_date
      IMPORTING iv_value       TYPE string
                iv_param       TYPE string
      RETURNING VALUE(rv_date) TYPE d
      RAISING   zcx_devapi.

ENDCLASS.



CLASS zcl_devapi_op_dumps_list IMPLEMENTATION.

  METHOD zif_devapi_operation~get_id.
    rv_id = c_id.
  ENDMETHOD.


  METHOD zif_devapi_operation~get_required_actvt.
    rv_actvt = zif_devapi_operation=>c_actvt-display.
  ENDMETHOD.


  METHOD zif_devapi_operation~execute.
    DATA ls_request TYPE ty_request.
    zcl_devapi_util=>parse_request( EXPORTING iv_body = iv_body CHANGING cs_request = ls_request ).

    check_st22( IMPORTING ev_all_clients = DATA(lv_all_clients) ).

    IF ls_request-params-from_date IS INITIAL.
      zcl_devapi_util=>raise_bad_request( `from_date is required (YYYY-MM-DD)` ).
    ENDIF.
    DATA(lv_from) = to_date( iv_value = ls_request-params-from_date iv_param = `from_date` ).
    DATA(lv_to) = COND d( WHEN ls_request-params-to_date IS INITIAL THEN lv_from
                          ELSE to_date( iv_value = ls_request-params-to_date iv_param = `to_date` ) ).
    IF lv_to < lv_from.
      zcl_devapi_util=>raise_bad_request( `to_date is before from_date` ).
    ENDIF.

    DATA lt_unames TYPE RANGE OF snap_beg-uname.
    IF ls_request-params-user IS NOT INITIAL.
      lt_unames = VALUE #( ( sign = 'I' option = 'EQ' low = to_upper( condense( ls_request-params-user ) ) ) ).
    ENDIF.
    DATA lt_clients TYPE RANGE OF snap_beg-mandt.
    IF lv_all_clients = abap_false.
      lt_clients = VALUE #( ( sign = 'I' option = 'EQ' low = sy-mandt ) ).
    ENDIF.
    DATA(lv_program) = to_upper( condense( ls_request-params-program ) ).

    DATA(lv_max) = zcl_devapi_util=>effective_limit( iv_requested  = ls_request-params-max
                                                    iv_configured = is_context-max_rows
                                                    iv_default    = c_default_max ).

    SELECT datum, uzeit, ahost, uname, mandt, modno, flist FROM snap_beg
      WHERE seqno = '000'
        AND datum BETWEEN @lv_from AND @lv_to
        AND uname IN @lt_unames
        AND mandt IN @lt_clients
      ORDER BY datum DESCENDING, uzeit DESCENDING
      INTO TABLE @DATA(lt_snap)
      UP TO @c_raw_cap ROWS.
    IF lines( lt_snap ) >= c_raw_cap.
      rs_result-truncated = abap_true.
    ENDIF.

    DATA(lr_data) = NEW ty_data( from_date   = zcl_devapi_util=>iso_date( lv_from )
                                 to_date     = zcl_devapi_util=>iso_date( lv_to )
                                 all_clients = lv_all_clients ).
    LOOP AT lt_snap INTO DATA(ls_snap).
      DATA(ls_attr) = parse_flist( ls_snap-flist ).
      IF lv_program IS NOT INITIAL AND ls_attr-program <> lv_program AND ls_attr-include <> lv_program.
        CONTINUE.
      ENDIF.
      lr_data->total = lr_data->total + 1.
      IF lines( lr_data->dumps ) >= lv_max.
        rs_result-truncated = abap_true.
        CONTINUE.
      ENDIF.
      APPEND VALUE #( date      = zcl_devapi_util=>iso_date( ls_snap-datum )
                      time      = zcl_devapi_util=>iso_time( ls_snap-uzeit )
                      user      = ls_snap-uname
                      client    = ls_snap-mandt
                      error_id  = ls_attr-error_id
                      exception = ls_attr-exception
                      program   = ls_attr-program
                      include   = ls_attr-include
                      line      = ls_attr-line
                      host      = ls_snap-ahost
                      dump_key  = build_key( VALUE #( datum = ls_snap-datum uzeit = ls_snap-uzeit
                                                      modno = ls_snap-modno mandt = ls_snap-mandt
                                                      uname = ls_snap-uname ahost = ls_snap-ahost ) )
                    ) TO lr_data->dumps.
    ENDLOOP.

    rs_result-data        = lr_data.
    rs_result-result_size = lines( lr_data->dumps ).
  ENDMETHOD.


  METHOD parse_flist.
    DATA(lv_flist) = CONV string( iv_flist ).
    DATA(lv_len_total) = strlen( lv_flist ).
    DATA(lv_off) = 0.
    WHILE lv_off + 5 <= lv_len_total.
      DATA(lv_id)  = substring( val = lv_flist off = lv_off len = 2 ).
      DATA(lv_num) = substring( val = lv_flist off = lv_off + 2 len = 3 ).
      IF lv_num CN '0123456789'.
        EXIT.
      ENDIF.
      DATA(lv_len) = CONV i( lv_num ).
      DATA(lv_value_off) = lv_off + 5.
      IF lv_value_off + lv_len > lv_len_total.
        lv_len = lv_len_total - lv_value_off.   " cut at the end of the 200-character FLIST
      ENDIF.
      DATA(lv_value) = substring( val = lv_flist off = lv_value_off len = lv_len ).
      CASE lv_id.
        WHEN 'FC'.
          rs_attr-error_id = condense( lv_value ).
        WHEN 'AP'.
          rs_attr-program = condense( lv_value ).
        WHEN 'AI'.
          rs_attr-include = condense( lv_value ).
        WHEN 'AL'.
          IF condense( lv_value ) CO '0123456789'.
            rs_attr-line = condense( lv_value ).
          ENDIF.
        WHEN 'XC'.
          rs_attr-exception = condense( lv_value ).
      ENDCASE.
      lv_off = lv_value_off + lv_len.
    ENDWHILE.
  ENDMETHOD.


  METHOD build_key.
    rv_key = |{ is_key-datum }{ is_key-uzeit }{ c_key_sep }{ is_key-modno }{ c_key_sep }{ is_key-mandt }| &&
             |{ c_key_sep }{ is_key-uname }{ c_key_sep }{ is_key-ahost }|.
  ENDMETHOD.


  METHOD parse_key.
    SPLIT iv_key AT c_key_sep INTO DATA(lv_ts) DATA(lv_modno) DATA(lv_mandt) DATA(lv_uname) DATA(lv_ahost).
    IF strlen( lv_ts ) <> 14 OR lv_ts CN '0123456789' OR lv_modno IS INITIAL OR lv_modno CN '0123456789'
       OR strlen( lv_mandt ) <> 3 OR lv_mandt CN '0123456789'
       OR lv_uname IS INITIAL OR strlen( lv_uname ) > 12 OR lv_ahost IS INITIAL OR strlen( lv_ahost ) > 32.
      zcl_devapi_util=>raise_bad_request( `Invalid dump_key (use the dump_key from dumps.list)` ).
    ENDIF.
    rs_key-datum = lv_ts(8).
    rs_key-uzeit = lv_ts+8(6).
    rs_key-modno = lv_modno.
    rs_key-mandt = lv_mandt.
    rs_key-uname = lv_uname.
    rs_key-ahost = lv_ahost.
  ENDMETHOD.


  METHOD check_st22.
    IF cl_st22_tools=>check_user_authorization_st22( ) <> cl_st22_tools=>c_authorization_st22_true.
      RAISE EXCEPTION TYPE zcx_devapi
        EXPORTING
          iv_code    = zcx_devapi=>c_code-not_authorized
          iv_message = `No ST22 authorization (S_TCODE ST22 and S_DEVELOP ST22/DEBUG 03)`.
    ENDIF.
    ev_all_clients = xsdbool( cl_st22_tools=>check_user_authoriz_client( ) = cl_st22_tools=>c_authorization_all_clients ).
  ENDMETHOD.


  METHOD to_date.
    DATA(lv_digits) = replace( val = condense( iv_value ) sub = `-` with = `` occ = 0 ).
    IF strlen( lv_digits ) <> 8 OR lv_digits CN '0123456789'.
      zcl_devapi_util=>raise_bad_request( |{ iv_param } must be YYYY-MM-DD| ).
    ENDIF.
    rv_date = lv_digits.
    " invalid calendar dates (e.g. 2026-02-30) are rejected
    DATA(lv_check) = rv_date + 0.
    IF lv_check = 0.
      zcl_devapi_util=>raise_bad_request( |{ iv_param } is not a valid date| ).
    ENDIF.
  ENDMETHOD.

ENDCLASS.

