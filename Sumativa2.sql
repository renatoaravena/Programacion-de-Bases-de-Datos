
SET SERVEROUTPUT ON;

-- Variable BIND para el año de proceso
VARIABLE b_anno_proceso NUMBER;
EXEC :b_anno_proceso := EXTRACT(YEAR FROM SYSDATE);

DECLARE
    -- 1. Registro
    TYPE r_transaccion IS RECORD (
        numrun          CLIENTE.numrun%TYPE,
        dvrun           CLIENTE.dvrun%TYPE,
        nro_tarjeta     TRANSACCION_TARJETA_CLIENTE.nro_tarjeta%TYPE,
        nro_transaccion TRANSACCION_TARJETA_CLIENTE.nro_transaccion%TYPE,
        fecha           TRANSACCION_TARJETA_CLIENTE.fecha_transaccion%TYPE,
        monto           TRANSACCION_TARJETA_CLIENTE.monto_total_transaccion%TYPE,
        tipo_nom        TIPO_TRANSACCION_TARJETA.nombre_tptran_tarjeta%TYPE,
        cod_tipo        TRANSACCION_TARJETA_CLIENTE.cod_tptran_tarjeta%TYPE
    );
    v_reg r_transaccion;

    -- 2. VARRAY para tipos de transacción válidos
    TYPE t_varray_tipos IS VARRAY(2) OF NUMBER;
    v_tipos_validos t_varray_tipos := t_varray_tipos(102, 103);

    -- Variables de trabajo
    v_porc_aporte   NUMBER;
    v_monto_aporte  NUMBER;
    v_iteraciones   NUMBER := 0;
    v_total_esperado NUMBER;
    v_total_monto_resumen NUMBER;
    v_total_aporte_resumen NUMBER;

    -- 3. Cursor explicito para el detalle(sin parametros)
    CURSOR c_detalle(p_anno NUMBER) IS
        SELECT c.numrun, c.dvrun, t.nro_tarjeta, t.nro_transaccion, 
               t.fecha_transaccion, t.monto_total_transaccion, tp.nombre_tptran_tarjeta, t.cod_tptran_tarjeta
        FROM CLIENTE c
        JOIN TARJETA_CLIENTE tc ON c.numrun = tc.numrun
        JOIN TRANSACCION_TARJETA_CLIENTE t ON tc.nro_tarjeta = t.nro_tarjeta
        JOIN TIPO_TRANSACCION_TARJETA tp ON t.cod_tptran_tarjeta = tp.cod_tptran_tarjeta
        WHERE EXTRACT(YEAR FROM t.fecha_transaccion) = p_anno
        AND t.cod_tptran_tarjeta IN (v_tipos_validos(1), v_tipos_validos(2))
        ORDER BY t.fecha_transaccion ASC, c.numrun ASC;

    -- Cursor explícito para el resumen (con parámetros)
    CURSOR c_resumen(p_mes_anno VARCHAR2, p_nombre_tipo VARCHAR2) IS
        SELECT SUM(monto_transaccion), SUM(aporte_sbif)
        FROM DETALLE_APORTE_SBIF
        WHERE TO_CHAR(fecha_transaccion, 'MMYYYY') = p_mes_anno
          AND tipo_transaccion = p_nombre_tipo;

    -- Excepciones
    e_error_tabla EXCEPTION;
    PRAGMA EXCEPTION_INIT(e_error_tabla, -00942);
    
    e_sin_datos EXCEPTION;

BEGIN
    -- Truncado
    BEGIN
        EXECUTE IMMEDIATE 'TRUNCATE TABLE DETALLE_APORTE_SBIF';
        EXECUTE IMMEDIATE 'TRUNCATE TABLE RESUMEN_APORTE_SBIF';
    EXCEPTION 
        WHEN e_error_tabla THEN
            DBMS_OUTPUT.PUT_LINE('Error: Verifique que las tablas existan.');
            RAISE;
    END;

    -- Obtener cantidad total
    SELECT COUNT(*) INTO v_total_esperado
    FROM TRANSACCION_TARJETA_CLIENTE
    WHERE EXTRACT(YEAR FROM fecha_transaccion) = :b_anno_proceso
      AND cod_tptran_tarjeta IN (102, 103);


    -- =============================================
    -- Procesamiento
    OPEN c_detalle(:b_anno_proceso);
    LOOP
        FETCH c_detalle INTO v_reg;
        EXIT WHEN c_detalle%NOTFOUND;

        BEGIN
            SELECT (porc_aporte_sbif / 100)
            INTO v_porc_aporte
            FROM TRAMO_APORTE_SBIF
            WHERE v_reg.monto BETWEEN tramo_inf_av_sav AND tramo_sup_av_sav;
        EXCEPTION
            WHEN NO_DATA_FOUND THEN
                v_porc_aporte := 0;
        END;

        v_monto_aporte := ROUND(v_reg.monto * v_porc_aporte);

        INSERT INTO DETALLE_APORTE_SBIF (
            numrun, dvrun, nro_tarjeta, nro_transaccion, 
            fecha_transaccion, tipo_transaccion, monto_transaccion, aporte_sbif
        ) VALUES (
            v_reg.numrun, v_reg.dvrun, v_reg.nro_tarjeta, v_reg.nro_transaccion,
            v_reg.fecha, v_reg.tipo_nom, v_reg.monto, v_monto_aporte
        );

        v_iteraciones := v_iteraciones + 1;
    END LOOP;
    CLOSE c_detalle;

    
    IF v_iteraciones = 0 THEN
        RAISE e_sin_datos;
    END IF;

    -- =============================================
    FOR r_grupo IN (
        SELECT DISTINCT TO_CHAR(fecha_transaccion, 'MMYYYY') as mes_fmt, tipo_transaccion
        FROM DETALLE_APORTE_SBIF
        ORDER BY mes_fmt
    ) LOOP
        -- Uso del cursor con parametros
        OPEN c_resumen(r_grupo.mes_fmt, r_grupo.tipo_transaccion);
        FETCH c_resumen INTO v_total_monto_resumen, v_total_aporte_resumen;
        CLOSE c_resumen;

        -- Insertar en tabla resumen
        INSERT INTO RESUMEN_APORTE_SBIF (
            mes_anno, tipo_transaccion, monto_total_transacciones, aporte_total_sbif
        ) VALUES (
            r_grupo.mes_fmt, r_grupo.tipo_transaccion, v_total_monto_resumen, v_total_aporte_resumen
        );
    END LOOP;

    -- Confirmación de transacción
    IF v_iteraciones = v_total_esperado THEN
        COMMIT;
        DBMS_OUTPUT.PUT_LINE('Proceso finalizado correctamente.');
        DBMS_OUTPUT.PUT_LINE('Filas procesadas: ' || v_iteraciones);
    ELSE
        ROLLBACK;
        DBMS_OUTPUT.PUT_LINE('Error: Cantidad de filas no coincide.');
    END IF;

EXCEPTION
    WHEN e_sin_datos THEN
        DBMS_OUTPUT.PUT_LINE('Error: No se encontraron transacciones para el año ' || :b_anno_proceso);
        DBMS_OUTPUT.PUT_LINE('Error: Asegúrese de que el script haya insertado datos (códigos 102 y 103).');
    WHEN OTHERS THEN
        ROLLBACK;
        DBMS_OUTPUT.PUT_LINE('Error: ' || SQLERRM);
END;