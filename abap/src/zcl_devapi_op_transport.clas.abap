"! <p class="shorttext synchronized">ZDEVAPI transport.info - request or open requests</p>
"! Mode 1 (params.request): header (E070/E07T), tasks, object list (E071) of request + tasks.
"! Mode 2 (object_type + object_name): modifiable requests/tasks (TRSTATUS D/L) containing the
"! object, including its sub-objects (LIMU REPS/METH/CPUB/FUNC ...).
"! Authorization: S_TRANSPRT display (03), like SE09/SE10.
CLASS zcl_devapi_op_transport DEFINITION
  PUBLIC
  FINAL
  CREATE PUBLIC.

  PUBLIC SECTION.
    INTERFACES zif_devapi_operation.

    CONSTANTS c_id TYPE zdevapi_d_op VALUE 'transport.info'.
    CONSTANTS c_default_max TYPE i VALUE 1000.

  PRIVATE SECTION.
    TYPES:
      BEGIN OF ty_params,
        request     TYPE string,
        object_type TYPE string,
        object_name TYPE string,
        max         TYPE i,
      END OF ty_params,
      BEGIN OF ty_request,
        params TYPE ty_params,
      END OF ty_request,
      BEGIN OF ty_header,
        request TYPE string,
        parent  TYPE string,
        type    TYPE string,  " E070-TRFUNCTION: K workbench, W customizing, S dev/corr task, ...
        status  TYPE string,  " E070-TRSTATUS: D modifiable, L locked, R released, ...
        owner   TYPE string,
        date    TYPE string,
        time    TYPE string,
        target  TYPE string,
        text    TYPE string,
      END OF ty_header,
      ty_headers TYPE STANDARD TABLE OF ty_header WITH EMPTY KEY,
      BEGIN OF ty_object,
        request  TYPE string,
        pgmid    TYPE string,
        object   TYPE string,
        obj_name TYPE string,
        lockflag TYPE string,
      END OF ty_object,
      ty_objects TYPE STANDARD TABLE OF ty_object WITH EMPTY KEY,
      BEGIN OF ty_data,
        mode          TYPE string,  " request | object
        header        TYPE ty_header,
        tasks         TYPE ty_headers,
        objects       TYPE ty_objects,
        open_requests TYPE ty_headers,
      END OF ty_data,
      ty_trkorrs TYPE RANGE OF trkorr.

    METHODS by_request
      IMPORTING iv_request TYPE string
                iv_max     TYPE i
                ir_data    TYPE REF TO ty_data
      EXPORTING ev_truncated TYPE abap_bool
      RAISING   zcx_devapi.

    METHODS by_object
      IMPORTING iv_type      TYPE string
                iv_name      TYPE string
                iv_max       TYPE i
                ir_data      TYPE REF TO ty_data
      EXPORTING ev_truncated TYPE abap_bool
      RAISING   zcx_devapi.

    METHODS read_header
      IMPORTING iv_trkorr        TYPE trkorr
      RETURNING VALUE(rs_header) TYPE ty_header.

ENDCLASS.



CLASS zcl_devapi_op_transport IMPLEMENTATION.

  METHOD zif_devapi_operation~get_id.
    rv_id = c_id.
  ENDMETHOD.


  METHOD zif_devapi_operation~get_required_actvt.
    rv_actvt = zif_devapi_operation=>c_actvt-display.
  ENDMETHOD.


  METHOD zif_devapi_operation~execute.
    DATA ls_request TYPE ty_request.
    zcl_devapi_util=>parse_request( EXPORTING iv_body = iv_body CHANGING cs_request = ls_request ).

    AUTHORITY-CHECK OBJECT 'S_TRANSPRT'
      ID 'TTYPE' DUMMY
      ID 'ACTVT' FIELD '03'.
    IF sy-subrc <> 0.
      RAISE EXCEPTION TYPE zcx_devapi
        EXPORTING
          iv_code    = zcx_devapi=>c_code-not_authorized
          iv_message = `No S_TRANSPRT display authorization`.
    ENDIF.

    DATA(lv_max) = zcl_devapi_util=>effective_limit( iv_requested  = ls_request-params-max
                                                    iv_configured = is_context-max_rows
                                                    iv_default    = c_default_max ).
    DATA(lr_data) = NEW ty_data( ).

    DATA(lv_request) = to_upper( condense( ls_request-params-request ) ).
    IF lv_request IS NOT INITIAL.
      IF NOT matches( val = lv_request regex = `[A-Z0-9]{3}K[0-9]{6}` ).
        zcl_devapi_util=>raise_bad_request( `Invalid "request" (e.g. DEVK900123)` ).
      ENDIF.
      lr_data->mode = `request`.
      by_request( EXPORTING iv_request = lv_request iv_max = lv_max ir_data = lr_data
                  IMPORTING ev_truncated = rs_result-truncated ).
      rs_result-result_size = lines( lr_data->objects ).
    ELSE.
      DATA(lv_type) = to_upper( condense( ls_request-params-object_type ) ).
      DATA(lv_name) = zcl_devapi_util=>require_name( iv_value = ls_request-params-object_name iv_param = `object_name` ).
      IF lv_type IS INITIAL.
        zcl_devapi_util=>raise_bad_request( `Pass "request" or "object_type" + "object_name"` ).
      ENDIF.
      lr_data->mode = `object`.
      by_object( EXPORTING iv_type = lv_type iv_name = lv_name iv_max = lv_max ir_data = lr_data
                 IMPORTING ev_truncated = rs_result-truncated ).
      rs_result-result_size = lines( lr_data->open_requests ).
    ENDIF.

    rs_result-data = lr_data.
  ENDMETHOD.


  METHOD by_request.
    DATA lv_trkorr TYPE trkorr.
    lv_trkorr = iv_request.
    ir_data->header = read_header( lv_trkorr ).
    IF ir_data->header-request IS INITIAL.
      zcl_devapi_util=>raise_not_found( |Request { iv_request } not found| ).
    ENDIF.

    SELECT trkorr FROM e070 WHERE strkorr = @lv_trkorr ORDER BY trkorr INTO TABLE @DATA(lt_tasks).
    DATA lt_all TYPE ty_trkorrs.
    lt_all = VALUE #( ( sign = 'I' option = 'EQ' low = lv_trkorr ) ).
    LOOP AT lt_tasks INTO DATA(ls_task).
      APPEND read_header( ls_task-trkorr ) TO ir_data->tasks.
      APPEND VALUE #( sign = 'I' option = 'EQ' low = ls_task-trkorr ) TO lt_all.
    ENDLOOP.

    DATA(lv_fetch) = iv_max + 1.
    SELECT trkorr, pgmid, object, obj_name, lockflag FROM e071
      WHERE trkorr IN @lt_all
      ORDER BY trkorr, as4pos
      INTO TABLE @DATA(lt_e071)
      UP TO @lv_fetch ROWS.
    IF lines( lt_e071 ) > iv_max.
      ev_truncated = abap_true.
      DELETE lt_e071 FROM lv_fetch.
    ENDIF.
    LOOP AT lt_e071 INTO DATA(ls_e071).
      APPEND VALUE #( request  = ls_e071-trkorr
                      pgmid    = ls_e071-pgmid
                      object   = ls_e071-object
                      obj_name = ls_e071-obj_name
                      lockflag = ls_e071-lockflag ) TO ir_data->objects.
    ENDLOOP.
  ENDMETHOD.


  METHOD by_object.
    " E071 keys for the object and its sub-objects
    DATA lv_r3tr_type TYPE trobjtype.
    DATA lt_limu      TYPE RANGE OF trobjtype.
    DATA lv_limu_like TYPE string.

    CASE iv_type.
      WHEN 'PROG' OR 'INCL'.
        lv_r3tr_type = 'PROG'.
        lt_limu = VALUE #( sign = 'I' option = 'EQ' ( low = 'REPS' ) ( low = 'REPT' ) ( low = 'DYNP' ) ( low = 'CUAD' ) ).
        lv_limu_like = zcl_devapi_util=>escape_like( iv_name ).
      WHEN 'CLAS'.
        lv_r3tr_type = 'CLAS'.
        lt_limu = VALUE #( sign = 'I' option = 'EQ' ( low = 'METH' ) ( low = 'CPUB' ) ( low = 'CPRO' )
                                                    ( low = 'CPRI' ) ( low = 'CINC' ) ( low = 'CLSD' ) ).
        lv_limu_like = zcl_devapi_util=>escape_like( iv_name ) && `%`.
      WHEN 'FUNC'.
        lt_limu = VALUE #( ( sign = 'I' option = 'EQ' low = 'FUNC' ) ).
        lv_limu_like = zcl_devapi_util=>escape_like( iv_name ).
      WHEN 'INTF' OR 'FUGR' OR 'DDLS' OR 'TABL' OR 'DTEL' OR 'DOMA' OR 'TTYP' OR 'VIEW'.
        lv_r3tr_type = iv_type.
      WHEN OTHERS.
        zcl_devapi_util=>raise_bad_request( |transport.info does not support { iv_type }| ).
    ENDCASE.

    DATA lv_obj_name TYPE trobj_name.
    lv_obj_name = iv_name.
    DATA(lv_fetch) = iv_max + 1.

    " Modifiable/locked requests and tasks only
    IF lv_r3tr_type IS NOT INITIAL.
      SELECT e~trkorr, e~pgmid, e~object, e~obj_name, e~lockflag
        FROM e071 AS e
        INNER JOIN e070 AS h ON h~trkorr = e~trkorr
        WHERE e~pgmid = 'R3TR' AND e~object = @lv_r3tr_type AND e~obj_name = @lv_obj_name
          AND h~trstatus IN ('D','L')
        INTO TABLE @DATA(lt_hits)
        UP TO @lv_fetch ROWS.
    ENDIF.
    IF lt_limu IS NOT INITIAL.
      SELECT e~trkorr, e~pgmid, e~object, e~obj_name, e~lockflag
        FROM e071 AS e
        INNER JOIN e070 AS h ON h~trkorr = e~trkorr
        WHERE e~pgmid = 'LIMU' AND e~object IN @lt_limu AND e~obj_name LIKE @lv_limu_like ESCAPE '#'
          AND h~trstatus IN ('D','L')
        APPENDING TABLE @lt_hits
        UP TO @lv_fetch ROWS.
      " Class sub-objects: METH = class name padded with blanks to 30 + method,
      " CINC = class include (name padded with '=' to 30 + suffix), others = class name
      IF iv_type = 'CLAS'.
        DATA lv_pool_prefix TYPE c LENGTH 30.
        lv_pool_prefix = iv_name.
        TRANSLATE lv_pool_prefix USING ' ='.
        DELETE lt_hits WHERE pgmid = 'LIMU'
                         AND NOT ( obj_name(30) = lv_obj_name(30) OR obj_name(30) = lv_pool_prefix ).
      ENDIF.
    ENDIF.

    SORT lt_hits BY trkorr object obj_name.
    DELETE ADJACENT DUPLICATES FROM lt_hits COMPARING trkorr object obj_name.
    IF lines( lt_hits ) > iv_max.
      ev_truncated = abap_true.
      DELETE lt_hits FROM lv_fetch.
    ENDIF.

    LOOP AT lt_hits INTO DATA(ls_hit).
      DATA(ls_header) = read_header( ls_hit-trkorr ).
      APPEND ls_header TO ir_data->open_requests.
      APPEND VALUE #( request  = ls_hit-trkorr
                      pgmid    = ls_hit-pgmid
                      object   = ls_hit-object
                      obj_name = ls_hit-obj_name
                      lockflag = ls_hit-lockflag ) TO ir_data->objects.
    ENDLOOP.
    SORT ir_data->open_requests BY request.
    DELETE ADJACENT DUPLICATES FROM ir_data->open_requests COMPARING request.
  ENDMETHOD.


  METHOD read_header.
    SELECT SINGLE trkorr, trfunction, trstatus, tarsystem, as4user, as4date, as4time, strkorr
      FROM e070 WHERE trkorr = @iv_trkorr
      INTO @DATA(ls_e070).
    IF sy-subrc <> 0.
      RETURN.
    ENDIF.
    SELECT SINGLE as4text FROM e07t WHERE trkorr = @iv_trkorr AND langu = @sy-langu INTO @DATA(lv_text).
    IF sy-subrc <> 0.
      SELECT as4text FROM e07t WHERE trkorr = @iv_trkorr ORDER BY langu INTO @lv_text UP TO 1 ROWS.
      ENDSELECT.
    ENDIF.
    rs_header = VALUE #( request = ls_e070-trkorr
                         parent  = ls_e070-strkorr
                         type    = ls_e070-trfunction
                         status  = ls_e070-trstatus
                         owner   = ls_e070-as4user
                         date    = zcl_devapi_util=>iso_date( ls_e070-as4date )
                         time    = zcl_devapi_util=>iso_time( ls_e070-as4time )
                         target  = ls_e070-tarsystem
                         text    = lv_text ).
  ENDMETHOD.

ENDCLASS.

