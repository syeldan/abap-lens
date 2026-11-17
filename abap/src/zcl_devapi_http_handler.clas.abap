"! <p class="shorttext synchronized">ZDEVAPI ICF handler (/sap/bc/zdevapi)</p>
"! Routes:
"!   GET  /sap/bc/zdevapi/health   -> system, version, enabled + authorized operations
"!   POST /sap/bc/zdevapi          -> { operation, params, client_request_id }
"!   anything else                 -> 405
"! Every call writes one ZDEVAPI_LOG row on a separate DB connection (also on errors).
"! Nothing escapes as a short dump on purpose: all exceptions map to the JSON error envelope.
CLASS zcl_devapi_http_handler DEFINITION
  PUBLIC
  FINAL
  CREATE PUBLIC.

  PUBLIC SECTION.
    INTERFACES if_http_extension.

    CONSTANTS c_version TYPE string VALUE `0.1.0`.
    "! Max request body (characters). syntax.check source_override is the largest payload.
    CONSTANTS c_max_body_chars TYPE i VALUE 1000000.
    "! Operation id written to the log for health calls
    CONSTANTS c_op_health TYPE zdevapi_d_op VALUE 'health'.

  PRIVATE SECTION.
    "! Secondary service connection: the log commit is independent of the request LUW
    CONSTANTS c_log_connection TYPE c LENGTH 30 VALUE 'R/3*ZDEVAPI'.
    CONSTANTS c_op_global TYPE zdevapi_d_op VALUE '*'.

    TYPES:
      BEGIN OF ty_params_peek,
        object_type TYPE string,
        object_name TYPE string,
        table_name  TYPE string,  " ddic.table alias
        ddl_name    TYPE string,  " ddic.cds alias
        request     TYPE string,  " transport.info request mode
        program     TYPE string,  " dumps.list filter
      END OF ty_params_peek,
      BEGIN OF ty_envelope,
        operation         TYPE string,
        client_request_id TYPE string,
        params            TYPE ty_params_peek,
      END OF ty_envelope,
      BEGIN OF ty_health,
        ok         TYPE abap_bool,
        system     TYPE string,
        version    TYPE string,
        operations TYPE string_table,
      END OF ty_health,
      BEGIN OF ty_call,
        log_id      TYPE sysuuid_x16,
        operation   TYPE zdevapi_d_op,
        client_req  TYPE sysuuid_c36,
        obj_type    TYPE trobjtype,
        obj_name    TYPE sobj_name,
        http_status TYPE i,
        err_code    TYPE zcx_devapi=>ty_code,
        result_size TYPE i,
        t_start     TYPE i,
      END OF ty_call,
      BEGIN OF ty_log_object,
        obj_type TYPE trobjtype,
        obj_name TYPE sobj_name,
      END OF ty_log_object.

    DATA mo_server TYPE REF TO if_http_server.
    DATA ms_call TYPE ty_call.

    METHODS handle_health
      RAISING zcx_devapi.

    METHODS handle_operation
      RAISING zcx_devapi.

    METHODS parse_envelope
      IMPORTING iv_body       TYPE string
      RETURNING VALUE(rs_env) TYPE ty_envelope
      RAISING   zcx_devapi.

    METHODS check_auth
      IMPORTING iv_op        TYPE zdevapi_d_op
                iv_actvt     TYPE activ_auth
      RETURNING VALUE(rv_ok) TYPE abap_bool.

    METHODS read_config
      IMPORTING iv_op         TYPE zdevapi_d_op
      RETURNING VALUE(rs_cfg) TYPE zdevapi_cfg.

    METHODS send_json
      IMPORTING iv_status TYPE i
                iv_json   TYPE string.

    METHODS send_error
      IMPORTING ix_error TYPE REF TO zcx_devapi.

    METHODS write_log.

    METHODS get_duration_ms
      RETURNING VALUE(rv_ms) TYPE i.

    METHODS get_request_id
      RETURNING VALUE(rv_id) TYPE string.

    CLASS-METHODS json_string
      IMPORTING iv_value       TYPE csequence
      RETURNING VALUE(rv_json) TYPE string.

    CLASS-METHODS reason_for_status
      IMPORTING iv_status        TYPE i
      RETURNING VALUE(rv_reason) TYPE string.

    CLASS-METHODS is_allowed_object_type
      IMPORTING iv_type      TYPE csequence
      RETURNING VALUE(rv_ok) TYPE abap_bool.

    "! Object written to ZDEVAPI_LOG: object_type/object_name, else the operation's own
    "! name parameter (table_name, ddl_name, request, program). Invalid names are not logged
    "! (the operation rejects them itself).
    CLASS-METHODS log_object
      IMPORTING iv_operation  TYPE csequence
                is_params     TYPE ty_params_peek
      RETURNING VALUE(rs_obj) TYPE ty_log_object.

    CLASS-METHODS check_body_size
      IMPORTING iv_length TYPE i
      RAISING   zcx_devapi.

ENDCLASS.



CLASS zcl_devapi_http_handler IMPLEMENTATION.

  METHOD if_http_extension~handle_request.
    mo_server = server.
    CLEAR ms_call.
    GET RUN TIME FIELD ms_call-t_start.
    TRY.
        ms_call-log_id = cl_system_uuid=>create_uuid_x16_static( ).
      CATCH cx_uuid_error.
        CLEAR ms_call-log_id. " write_log retries once
    ENDTRY.

    DATA(lv_method) = to_upper( server->request->get_header_field( '~request_method' ) ).
    DATA(lv_path)   = to_lower( server->request->get_header_field( '~path_info' ) ).

    TRY.
        IF lv_method = 'GET' AND ( lv_path = '/health' OR lv_path = '/health/' ).
          ms_call-operation = c_op_health.
          handle_health( ).
        ELSEIF lv_method = 'POST' AND ( lv_path IS INITIAL OR lv_path = '/' ).
          handle_operation( ).
        ELSE.
          ms_call-operation = '-'.
          RAISE EXCEPTION TYPE zcx_devapi
            EXPORTING
              iv_code    = zcx_devapi=>c_code-method_not_allowed
              iv_message = |{ lv_method } { lv_path } is not supported. Use GET /health or POST /.|.
        ENDIF.

      CATCH zcx_devapi INTO DATA(lx_api).
        send_error( lx_api ).

      CATCH cx_root INTO DATA(lx_root).
        " Never pass internal texts through; the class name is enough to find it in the log/ST22.
        send_error( NEW zcx_devapi(
          iv_code    = zcx_devapi=>c_code-internal
          iv_message = |Internal error ({ cl_abap_classdescr=>get_class_name( lx_root ) }). Log id { get_request_id( ) }|
          previous   = lx_root ) ).
    ENDTRY.

    write_log( ).
    if_http_extension~flow_rc = if_http_extension=>co_flow_ok.
  ENDMETHOD.


  METHOD handle_health.
    IF check_auth( iv_op = c_op_health iv_actvt = zif_devapi_operation=>c_actvt-display ) = abap_false.
      RAISE EXCEPTION TYPE zcx_devapi
        EXPORTING
          iv_code    = zcx_devapi=>c_code-not_authorized
          iv_message = |No ZDEVAPI authorization for { c_op_health }|.
    ENDIF.

    DATA(ls_health) = VALUE ty_health( ok      = abap_true
                                       system  = sy-sysid
                                       version = c_version ).

    DATA(lt_ids) = zcl_devapi_router=>get_operation_ids( ).
    LOOP AT lt_ids INTO DATA(lv_id).
      IF read_config( lv_id )-enabled <> abap_true.
        CONTINUE.
      ENDIF.
      DATA(lo_op) = zcl_devapi_router=>get_operation( lv_id ).
      IF check_auth( iv_op = lv_id iv_actvt = lo_op->get_required_actvt( ) ) = abap_true.
        APPEND CONV string( lv_id ) TO ls_health-operations.
      ENDIF.
    ENDLOOP.

    ms_call-result_size = lines( ls_health-operations ).
    send_json( iv_status = 200
               iv_json   = /ui2/cl_json=>serialize( data        = ls_health
                                                    pretty_name = /ui2/cl_json=>pretty_mode-low_case ) ).
  ENDMETHOD.


  METHOD handle_operation.
    DATA(lv_body) = mo_server->request->get_cdata( ).
    check_body_size( strlen( lv_body ) ).

    parse_envelope( lv_body ).  " fills ms_call (operation, object, client id)

    DATA(lo_op) = zcl_devapi_router=>get_operation( ms_call-operation ).

    DATA(ls_cfg) = read_config( ms_call-operation ).
    IF ls_cfg-enabled <> abap_true.
      RAISE EXCEPTION TYPE zcx_devapi
        EXPORTING
          iv_code    = zcx_devapi=>c_code-disabled
          iv_message = |Operation { ms_call-operation } is disabled on { sy-sysid }|.
    ENDIF.

    IF check_auth( iv_op = ms_call-operation iv_actvt = lo_op->get_required_actvt( ) ) = abap_false.
      RAISE EXCEPTION TYPE zcx_devapi
        EXPORTING
          iv_code    = zcx_devapi=>c_code-not_authorized
          iv_message = |No ZDEVAPI authorization for { ms_call-operation }|.
    ENDIF.

    DATA(ls_result) = lo_op->execute(
      iv_body    = lv_body
      is_context = VALUE #( sysid     = sy-sysid
                            uname     = sy-uname
                            max_rows  = ls_cfg-max_rows
                            max_lines = ls_cfg-max_lines ) ).

    ms_call-result_size = ls_result-result_size.

    DATA lv_data TYPE string VALUE `null`.
    IF ls_result-data IS BOUND.
      ASSIGN ls_result-data->* TO FIELD-SYMBOL(<lg_data>).
      lv_data = /ui2/cl_json=>serialize( data        = <lg_data>
                                         pretty_name = /ui2/cl_json=>pretty_mode-low_case ).
    ENDIF.

    DATA(lv_truncated) = COND string( WHEN ls_result-truncated = abap_true THEN `true` ELSE `false` ).

    send_json(
      iv_status = 200
      iv_json   = |\{"ok":true,"operation":{ json_string( ms_call-operation ) }|
               && |,"system":{ json_string( sy-sysid ) }|
               && |,"data":{ lv_data }|
               && |,"truncated":{ lv_truncated }|
               && |,"meta":\{"duration_ms":{ get_duration_ms( ) }|
               && |,"server_request_id":{ json_string( get_request_id( ) ) }\}\}| ).
  ENDMETHOD.


  METHOD parse_envelope.
    DATA(lv_trimmed) = condense( iv_body ).
    IF lv_trimmed IS INITIAL OR lv_trimmed(1) <> '{'.
      RAISE EXCEPTION TYPE zcx_devapi
        EXPORTING
          iv_code    = zcx_devapi=>c_code-bad_request
          iv_message = `Body must be a JSON object`.
    ENDIF.

    TRY.
        /ui2/cl_json=>deserialize( EXPORTING json        = iv_body
                                             pretty_name = /ui2/cl_json=>pretty_mode-low_case
                                   CHANGING  data        = rs_env ).
      CATCH cx_root.
        RAISE EXCEPTION TYPE zcx_devapi
          EXPORTING
            iv_code    = zcx_devapi=>c_code-bad_request
            iv_message = `Invalid JSON`.
    ENDTRY.

    " operation: lower-case id, letters/digits/._ only
    IF rs_env-operation IS INITIAL
       OR NOT matches( val = rs_env-operation regex = `[a-z][a-z0-9_.]{0,39}` ).
      RAISE EXCEPTION TYPE zcx_devapi
        EXPORTING
          iv_code    = zcx_devapi=>c_code-bad_request
          iv_message = `Missing or invalid "operation"`.
    ENDIF.
    ms_call-operation = rs_env-operation.

    " client_request_id: optional, UUID-like
    IF rs_env-client_request_id IS NOT INITIAL.
      IF NOT matches( val = rs_env-client_request_id regex = `[A-Za-z0-9-]{1,36}` ).
        RAISE EXCEPTION TYPE zcx_devapi
          EXPORTING
            iv_code    = zcx_devapi=>c_code-bad_request
            iv_message = `Invalid "client_request_id"`.
      ENDIF.
      ms_call-client_req = rs_env-client_request_id.
    ENDIF.

    " object_type / object_name are optional here; operations check what they need
    IF rs_env-params-object_type IS NOT INITIAL.
      rs_env-params-object_type = to_upper( rs_env-params-object_type ).
      IF is_allowed_object_type( rs_env-params-object_type ) = abap_false.
        RAISE EXCEPTION TYPE zcx_devapi
          EXPORTING
            iv_code    = zcx_devapi=>c_code-bad_request
            iv_message = |Object type not allowed: { rs_env-params-object_type }|.
      ENDIF.
    ENDIF.

    IF rs_env-params-object_name IS NOT INITIAL.
      rs_env-params-object_name = to_upper( rs_env-params-object_name ).
      IF NOT matches( val = rs_env-params-object_name regex = `[A-Z0-9_/]{1,40}` ).
        RAISE EXCEPTION TYPE zcx_devapi
          EXPORTING
            iv_code    = zcx_devapi=>c_code-bad_request
            iv_message = `Invalid "object_name" (allowed: A-Z 0-9 _ /, max 40)`.
      ENDIF.
    ENDIF.

    DATA(ls_obj) = log_object( iv_operation = rs_env-operation is_params = rs_env-params ).
    ms_call-obj_type = ls_obj-obj_type.
    ms_call-obj_name = ls_obj-obj_name.
  ENDMETHOD.


  METHOD log_object.
    DATA(lv_name) = to_upper( condense( is_params-object_name ) ).
    DATA(lv_type) = to_upper( condense( is_params-object_type ) ).

    CASE iv_operation.
      WHEN 'ddic.table'.
        lv_type = 'TABL'.
        IF lv_name IS INITIAL.
          lv_name = to_upper( condense( is_params-table_name ) ).
        ENDIF.
      WHEN 'ddic.cds'.
        lv_type = 'DDLS'.
        IF lv_name IS INITIAL.
          lv_name = to_upper( condense( is_params-ddl_name ) ).
        ENDIF.
      WHEN 'transport.info'.
        IF lv_name IS INITIAL AND is_params-request IS NOT INITIAL.
          lv_type = 'CORR'.
          lv_name = to_upper( condense( is_params-request ) ).
        ENDIF.
      WHEN 'dumps.list'.
        IF lv_name IS INITIAL AND is_params-program IS NOT INITIAL.
          lv_type = 'PROG'.
          lv_name = to_upper( condense( is_params-program ) ).
        ENDIF.
    ENDCASE.

    IF lv_name IS NOT INITIAL AND matches( val = lv_name regex = `[A-Z0-9_/]{1,40}` ).
      rs_obj-obj_name = lv_name.
      rs_obj-obj_type = lv_type.
    ENDIF.
  ENDMETHOD.


  METHOD check_body_size.
    IF iv_length > c_max_body_chars.
      RAISE EXCEPTION TYPE zcx_devapi
        EXPORTING
          iv_code    = zcx_devapi=>c_code-limit_exceeded
          iv_message = |Request body larger than { c_max_body_chars } characters|.
    ENDIF.
  ENDMETHOD.


  METHOD check_auth.
    AUTHORITY-CHECK OBJECT 'ZDEVAPI'
      ID 'ZDEVAPI_OP' FIELD iv_op
      ID 'ACTVT'      FIELD iv_actvt.
    rv_ok = xsdbool( sy-subrc = 0 ).
  ENDMETHOD.


  METHOD read_config.
    " Opt-in: no row = disabled. Row '*' with ENABLED = space switches everything off.
    SELECT SINGLE * FROM zdevapi_cfg
      WHERE operation = @iv_op
      INTO @rs_cfg.
    IF sy-subrc <> 0.
      CLEAR rs_cfg.
      RETURN.
    ENDIF.

    SELECT SINGLE enabled FROM zdevapi_cfg
      WHERE operation = @c_op_global
      INTO @DATA(lv_global).
    IF sy-subrc = 0 AND lv_global <> abap_true.
      rs_cfg-enabled = abap_false.
    ENDIF.
  ENDMETHOD.


  METHOD send_json.
    ms_call-http_status = iv_status.
    mo_server->response->set_status( code = iv_status reason = reason_for_status( iv_status ) ).
    mo_server->response->set_header_field( name  = 'Content-Type'
                                           value = 'application/json; charset=utf-8' ).
    mo_server->response->set_header_field( name = 'Cache-Control' value = 'no-store' ).
    mo_server->response->set_cdata( iv_json ).
  ENDMETHOD.


  METHOD send_error.
    ms_call-err_code = ix_error->mv_code.
    send_json(
      iv_status = ix_error->mv_http_status
      iv_json   = |\{"ok":false,"operation":{ json_string( ms_call-operation ) }|
               && |,"error":\{"code":{ json_string( ix_error->mv_code ) }|
               && |,"message":{ json_string( ix_error->mv_message ) }\}|
               && |,"meta":\{"duration_ms":{ get_duration_ms( ) }|
               && |,"server_request_id":{ json_string( get_request_id( ) ) }\}\}| ).
  ENDMETHOD.


  METHOD write_log.
    " Must never break the response: every failure here is swallowed.
    TRY.
        IF ms_call-log_id IS INITIAL.
          ms_call-log_id = cl_system_uuid=>create_uuid_x16_static( ).
        ENDIF.

        DATA(ls_log) = VALUE zdevapi_log(
          mandt         = sy-mandt
          log_id        = ms_call-log_id
          uname         = sy-uname
          operation     = ms_call-operation
          obj_type      = ms_call-obj_type
          obj_name      = ms_call-obj_name
          http_status   = ms_call-http_status
          err_code      = ms_call-err_code
          duration_ms   = get_duration_ms( )
          client_req_id = ms_call-client_req
          result_size   = ms_call-result_size ).
        GET TIME STAMP FIELD ls_log-tstmp.

        INSERT zdevapi_log CONNECTION (c_log_connection) FROM @ls_log.
        COMMIT CONNECTION (c_log_connection).
      CATCH cx_root ##NO_HANDLER.
    ENDTRY.
  ENDMETHOD.


  METHOD get_duration_ms.
    DATA lv_now TYPE i.
    GET RUN TIME FIELD lv_now.
    rv_ms = ( lv_now - ms_call-t_start ) / 1000.
  ENDMETHOD.


  METHOD get_request_id.
    rv_id = to_lower( |{ ms_call-log_id }| ).
  ENDMETHOD.


  METHOD json_string.
    rv_json = `"` && escape( val = iv_value format = cl_abap_format=>e_json_string ) && `"`.
  ENDMETHOD.


  METHOD reason_for_status.
    rv_reason = SWITCH #( iv_status
                          WHEN 200 THEN `OK`
                          WHEN 400 THEN `Bad Request`
                          WHEN 403 THEN `Forbidden`
                          WHEN 404 THEN `Not Found`
                          WHEN 405 THEN `Method Not Allowed`
                          WHEN 413 THEN `Payload Too Large`
                          WHEN 503 THEN `Service Unavailable`
                          ELSE          `Internal Server Error` ).
  ENDMETHOD.


  METHOD is_allowed_object_type.
    " Object type allow-list
    rv_ok = xsdbool( iv_type = 'PROG' OR iv_type = 'INCL' OR iv_type = 'CLAS' OR iv_type = 'INTF'
                  OR iv_type = 'FUGR' OR iv_type = 'FUNC' OR iv_type = 'DDLS' OR iv_type = 'TABL'
                  OR iv_type = 'DTEL' OR iv_type = 'DOMA' OR iv_type = 'TTYP' OR iv_type = 'VIEW' ).
  ENDMETHOD.

ENDCLASS.

