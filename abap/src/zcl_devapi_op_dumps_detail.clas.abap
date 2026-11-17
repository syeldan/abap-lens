"! <p class="shorttext synchronized">ZDEVAPI dumps.detail - one runtime error without variables</p>
"! Returns only: error id, exception class, program/include/line, the generic short text
"! of the error id (SNAPT 'K', placeholders not filled) and the ABAP call stack.
"! Variable contents, chapters with values and the filled texts are never read out:
"! RS_ST22_GET_FT is used only for the call stack (CL_ST22_TOOLS=>GET_ABAP_CALLSTACK, ID 'ES').
CLASS zcl_devapi_op_dumps_detail DEFINITION
  PUBLIC
  FINAL
  CREATE PUBLIC.

  PUBLIC SECTION.
    INTERFACES zif_devapi_operation.

    CONSTANTS c_id TYPE zdevapi_d_op VALUE 'dumps.detail'.
    CONSTANTS c_default_stack TYPE i VALUE 50.

  PRIVATE SECTION.
    TYPES:
      BEGIN OF ty_params,
        dump_key  TYPE string,
        max_stack TYPE i,
      END OF ty_params,
      BEGIN OF ty_request,
        params TYPE ty_params,
      END OF ty_request,
      BEGIN OF ty_frame,
        index      TYPE i,
        program    TYPE string,
        include    TYPE string,
        line       TYPE i,
        event_type TYPE string,
        event      TYPE string,
        class      TYPE string,
      END OF ty_frame,
      ty_frames TYPE STANDARD TABLE OF ty_frame WITH EMPTY KEY,
      BEGIN OF ty_data,
        dump_key    TYPE string,
        date        TYPE string,
        time        TYPE string,
        user        TYPE string,
        client      TYPE string,
        host        TYPE string,
        error_id    TYPE string,
        exception   TYPE string,
        program     TYPE string,
        include     TYPE string,
        line        TYPE i,
        short_text  TYPE string,
        stack_depth TYPE i,
        call_stack  TYPE ty_frames,
      END OF ty_data.

    METHODS short_text
      IMPORTING iv_errid       TYPE string
      RETURNING VALUE(rv_text) TYPE string.

ENDCLASS.



CLASS zcl_devapi_op_dumps_detail IMPLEMENTATION.

  METHOD zif_devapi_operation~get_id.
    rv_id = c_id.
  ENDMETHOD.


  METHOD zif_devapi_operation~get_required_actvt.
    rv_actvt = zif_devapi_operation=>c_actvt-display.
  ENDMETHOD.


  METHOD zif_devapi_operation~execute.
    DATA ls_request TYPE ty_request.
    zcl_devapi_util=>parse_request( EXPORTING iv_body = iv_body CHANGING cs_request = ls_request ).

    zcl_devapi_op_dumps_list=>check_st22( IMPORTING ev_all_clients = DATA(lv_all_clients) ).
    IF ls_request-params-dump_key IS INITIAL.
      zcl_devapi_util=>raise_bad_request( `dump_key is required` ).
    ENDIF.
    DATA(ls_key) = zcl_devapi_op_dumps_list=>parse_key( ls_request-params-dump_key ).
    IF lv_all_clients = abap_false AND ls_key-mandt <> sy-mandt.
      RAISE EXCEPTION TYPE zcx_devapi
        EXPORTING
          iv_code    = zcx_devapi=>c_code-not_authorized
          iv_message = |No authorization for dumps of client { ls_key-mandt } (S_ADMI_FCD ST22)|.
    ENDIF.

    SELECT SINGLE flist FROM snap_beg
      WHERE datum = @ls_key-datum AND uzeit = @ls_key-uzeit AND ahost = @ls_key-ahost
        AND uname = @ls_key-uname AND mandt = @ls_key-mandt AND modno = @ls_key-modno
        AND seqno = '000'
      INTO @DATA(lv_flist).
    IF sy-subrc <> 0.
      zcl_devapi_util=>raise_not_found( `Dump not found (deleted or reorganized?)` ).
    ENDIF.
    DATA(ls_attr) = zcl_devapi_op_dumps_list=>parse_flist( lv_flist ).

    DATA lt_ft TYPE rsdump_ft_it.
    TRY.
        CALL FUNCTION 'RS_ST22_GET_FT'
          EXPORTING
            datum = ls_key-datum
            uzeit = ls_key-uzeit
            uname = ls_key-uname
            ahost = ls_key-ahost
            modno = ls_key-modno
            mandt = ls_key-mandt
          IMPORTING
            ft    = lt_ft.
      CATCH cx_root INTO DATA(lx_ft).
        RAISE EXCEPTION TYPE zcx_devapi
          EXPORTING
            iv_code    = zcx_devapi=>c_code-internal
            iv_message = |Dump could not be read: { lx_ft->get_text( ) }|.
    ENDTRY.
    DATA(lt_stack) = cl_st22_tools=>get_abap_callstack( lt_ft ).
    CLEAR lt_ft.   " nothing else from the dump is used

    DATA(lv_max_stack) = COND i( WHEN ls_request-params-max_stack > 0 THEN ls_request-params-max_stack
                                 ELSE c_default_stack ).

    DATA(lr_data) = NEW ty_data( dump_key    = zcl_devapi_op_dumps_list=>build_key( ls_key )
                                 date        = zcl_devapi_util=>iso_date( ls_key-datum )
                                 time        = zcl_devapi_util=>iso_time( ls_key-uzeit )
                                 user        = ls_key-uname
                                 client      = ls_key-mandt
                                 host        = ls_key-ahost
                                 error_id    = ls_attr-error_id
                                 exception   = ls_attr-exception
                                 program     = ls_attr-program
                                 include     = ls_attr-include
                                 line        = ls_attr-line
                                 short_text  = short_text( ls_attr-error_id )
                                 stack_depth = lines( lt_stack ) ).
    LOOP AT lt_stack INTO DATA(ls_frame).
      IF lines( lr_data->call_stack ) >= lv_max_stack.
        rs_result-truncated = abap_true.
        EXIT.
      ENDIF.
      APPEND VALUE #( index      = ls_frame-index
                      program    = ls_frame-program
                      include    = ls_frame-include
                      line       = ls_frame-linenr
                      event_type = condense( ls_frame-eventtype )
                      event      = condense( ls_frame-event )
                      class      = ls_frame-classname ) TO lr_data->call_stack.
    ENDLOOP.

    rs_result-data        = lr_data.
    rs_result-result_size = lines( lr_data->call_stack ).
  ENDMETHOD.


  METHOD short_text.
    IF iv_errid IS INITIAL.
      RETURN.
    ENDIF.
    DATA lv_errid TYPE snapt-errid.
    lv_errid = iv_errid.
    DATA lt_langu TYPE STANDARD TABLE OF sylangu WITH EMPTY KEY.
    lt_langu = VALUE #( ( sy-langu ) ( 'E' ) ).
    DATA lt_lines TYPE STANDARD TABLE OF snapt-tline WITH EMPTY KEY.
    LOOP AT lt_langu INTO DATA(lv_langu).
      SELECT tline FROM snapt
        WHERE langu = @lv_langu AND errid = @lv_errid AND ttype = 'K'
        ORDER BY seqno
        INTO TABLE @lt_lines.
      IF lt_lines IS NOT INITIAL.
        LOOP AT lt_lines INTO DATA(lv_line).
          rv_text = COND #( WHEN rv_text IS INITIAL THEN condense( lv_line )
                            ELSE |{ rv_text } { condense( lv_line ) }| ).
        ENDLOOP.
        RETURN.
      ENDIF.
    ENDLOOP.
  ENDMETHOD.

ENDCLASS.

