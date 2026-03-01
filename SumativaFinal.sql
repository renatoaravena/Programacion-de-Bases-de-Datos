-- CASO 1
CREATE OR REPLACE TRIGGER trg_total_consumos
AFTER INSERT OR UPDATE OR DELETE ON consumo
FOR EACH ROW
DECLARE
    v_existe NUMBER;
BEGIN
    IF INSERTING THEN
        -- Verificar si ya tiene registro en TOTAL_CONSUMOS
        SELECT COUNT(*) INTO v_existe
        FROM total_consumos
        WHERE id_huesped = :NEW.id_huesped;

        IF v_existe > 0 THEN
            UPDATE total_consumos
            SET monto_consumos = monto_consumos + :NEW.monto
            WHERE id_huesped = :NEW.id_huesped;
        ELSE
            INSERT INTO total_consumos (id_huesped, monto_consumos)
            VALUES (:NEW.id_huesped, :NEW.monto);
        END IF;

    ELSIF DELETING THEN
        UPDATE total_consumos
        SET monto_consumos = monto_consumos - :OLD.monto
        WHERE id_huesped = :OLD.id_huesped;

    ELSIF UPDATING THEN
        UPDATE total_consumos
        SET monto_consumos = monto_consumos - :OLD.monto + :NEW.monto
        WHERE id_huesped = :NEW.id_huesped;
    END IF;
END trg_total_consumos;
/


--Bloque anonimo para pruebas del trigger

DECLARE
    v_nuevo_id NUMBER;
BEGIN
    -- Obtener el ID siguiente al ultimo registrado
    SELECT MAX(id_consumo) + 1 INTO v_nuevo_id FROM consumo;

    -- INSERT: nuevo consumo para huesped 340006, reserva 1587, monto 150
    INSERT INTO consumo (id_consumo, id_reserva, id_huesped, monto)
    VALUES (v_nuevo_id, 1587, 340006, 150);

    -- DELETE: eliminar consumo con ID 11473
    DELETE FROM consumo
    WHERE id_consumo = 11473;

    -- UPDATE: actualizar monto del consumo ID 10688 a US$ 95
    UPDATE consumo
    SET monto = 95
    WHERE id_consumo = 10688;

    COMMIT;

    DBMS_OUTPUT.PUT_LINE('Pruebas de trigger completadas exitosamente.');
    DBMS_OUTPUT.PUT_LINE('Nuevo consumo insertado con ID: ' || v_nuevo_id);
END;
/


--CASO 2

-- 1. PACKAGE

CREATE OR REPLACE PACKAGE pkg_hotel AS

    -- Variable publica para obtener el monto de tours
    v_monto_tours NUMBER;

    -- calcula el total de tours en dolares para un huesped
    FUNCTION fn_tours (p_id_huesped IN NUMBER) RETURN NUMBER;

END pkg_hotel;
/

CREATE OR REPLACE PACKAGE BODY pkg_hotel AS

    FUNCTION fn_tours (p_id_huesped IN NUMBER) RETURN NUMBER IS
        v_total_tours NUMBER := 0;
    BEGIN
        -- Sumar (valor_tour * num_personas) por cada tour tomado 
        SELECT NVL(SUM(t.valor_tour * ht.num_personas), 0)
        INTO   v_total_tours
        FROM   huesped_tour ht
               JOIN tour t ON ht.id_tour = t.id_tour
        WHERE  ht.id_huesped = p_id_huesped;

        RETURN v_total_tours;
    END fn_tours;

END pkg_hotel;
/


-- 2. FUNCIONES ALMACENADAS

CREATE OR REPLACE FUNCTION fn_agencia (p_id_huesped IN NUMBER)
RETURN VARCHAR2
IS
    v_nom_agencia agencia.nom_agencia%TYPE;
    v_msg_error   VARCHAR2(300);  -- variable para capturar el err antes de insertar en REG_ERRORES
BEGIN
    -- Obtener el nombre de la agencia del huesped uniendo con la tabla AGENCIA
    SELECT a.nom_agencia
    INTO   v_nom_agencia
    FROM   huesped h
           JOIN agencia a ON h.id_agencia = a.id_agencia
    WHERE  h.id_huesped = p_id_huesped;

    RETURN v_nom_agencia;

EXCEPTION
    WHEN OTHERS THEN
        v_msg_error := SQLERRM;
        -- Registrar el error en REG_ERRORES
        INSERT INTO reg_errores (id_error, nomsubprograma, msg_error)
        VALUES (
            sq_error.NEXTVAL,
            'Error en la funcion FN_AGENCIA al recuperar la agencia del huesped con id ' || p_id_huesped,
            v_msg_error
        );
        COMMIT;
        RETURN 'NO REGISTRA AGENCIA';
END fn_agencia;
/


-- 3. FUNCION PARA OBTENER EL MONTO DE CONSUMOS DE UN HUESPED DESDE TOTAL_CONSUMOS

CREATE OR REPLACE FUNCTION fn_consumos (p_id_huesped IN NUMBER)
RETURN NUMBER
IS
    v_monto_consumos total_consumos.monto_consumos%TYPE;
    v_msg_error      VARCHAR2(300);  -- lo mismo que fn_agencia
BEGIN
    -- Consultar consumos acumulados desde total_consumos
    SELECT monto_consumos
    INTO   v_monto_consumos
    FROM   total_consumos
    WHERE  id_huesped = p_id_huesped;

    RETURN v_monto_consumos;

EXCEPTION
    WHEN OTHERS THEN
        v_msg_error := SQLERRM;
        INSERT INTO reg_errores (id_error, nomsubprograma, msg_error)
        VALUES (
            sq_error.NEXTVAL,
            'Error en la funcion FN_CONSUMOS al recuperar los consumos del cliente con Id ' || p_id_huesped,
            v_msg_error
        );
        COMMIT;
        RETURN 0;
END fn_consumos;
/


-- 4. PROCEDIMIENTO PRINCIPAL: sp_cobro_diario

CREATE OR REPLACE PROCEDURE sp_cobro_diario (
    p_fecha       IN DATE,
    p_tipo_cambio IN NUMBER
)
IS
    -- Variables de calculo
    v_id_huesped     huesped.id_huesped%TYPE;
    v_nombre         VARCHAR2(80);
    v_agencia        VARCHAR2(40);
    v_alojamiento    NUMBER;
    v_consumos_usd   NUMBER;
    v_consumos_pesos NUMBER;
    v_tours_usd      NUMBER;
    v_tours_pesos    NUMBER;
    v_num_personas   NUMBER;
    v_valor_personas NUMBER;
    v_subtotal       NUMBER;
    v_pct_tramo      NUMBER;
    v_desc_consumos  NUMBER;
    v_desc_agencia   NUMBER;
    v_total          NUMBER;

    -- cursor para obtener huespedes en donde coincide la fecha de salida (ingreso + estadia) con p_fecha
    CURSOR c_huespedes IS
        SELECT DISTINCT
               r.id_huesped,
               r.id_reserva,
               r.estadia,
               h.appat_huesped || ' ' || h.apmat_huesped || ' ' || h.nom_huesped AS nombre
        FROM   reserva r
               JOIN huesped h ON r.id_huesped = h.id_huesped
        WHERE  TRUNC(r.ingreso + r.estadia) = TRUNC(p_fecha);

BEGIN
    -- limpiar tabla de resultados y errores antes de iniciar
    DELETE FROM detalle_diario_huespedes;
    DELETE FROM reg_errores;
    COMMIT;

    -- procesamos cada huesped
    FOR reg IN c_huespedes LOOP

        v_id_huesped := reg.id_huesped;
        v_nombre     := reg.nombre;

        -- alojamiento en pesos segun valor de habitacion + minibar, dias de estadia y tipo de cambio
        SELECT NVL(ROUND(SUM((h.valor_habitacion + h.valor_minibar)
                             * reg.estadia) * p_tipo_cambio), 0)
        INTO   v_alojamiento
        FROM   detalle_reserva dr
               JOIN habitacion h ON dr.id_habitacion = h.id_habitacion
        WHERE  dr.id_reserva = reg.id_reserva;

        --  valor por personas segun tipo de habitacion (S=1, D=2, T=3, C=4, SE=2, SP=4, otros=1)
        SELECT NVL(SUM(
                   CASE h.tipo_habitacion
                       WHEN 'S'  THEN 1
                       WHEN 'D'  THEN 2
                       WHEN 'T'  THEN 3
                       WHEN 'C'  THEN 4
                       WHEN 'SE' THEN 2
                       WHEN 'SP' THEN 4
                       ELSE 1
                   END
               ), 0)
        INTO   v_num_personas
        FROM   detalle_reserva dr
               JOIN habitacion h ON dr.id_habitacion = h.id_habitacion
        WHERE  dr.id_reserva = reg.id_reserva;

        -- valor por persona es numero de personas * 35000 pesos
        v_valor_personas := v_num_personas * 35000;

        -- consumos en usd y pesos segun fn_consumos (que consulta total_consumos)
        v_consumos_usd   := fn_consumos(v_id_huesped);
        v_consumos_pesos := ROUND(v_consumos_usd * p_tipo_cambio);

        -- monto de tours en usd y pesos segun fn_tours (que consulta huesped_tour + tour)
        pkg_hotel.v_monto_tours := pkg_hotel.fn_tours(v_id_huesped);
        v_tours_usd   := pkg_hotel.v_monto_tours;
        v_tours_pesos := ROUND(v_tours_usd * p_tipo_cambio);

        -- subtotal = alojamiento + consumos_pesos + valor_personas
        v_subtotal := v_alojamiento + v_consumos_pesos + v_valor_personas;

        -- descuento por consumos segun tramo 
        BEGIN
            SELECT NVL(pct, 0)
            INTO   v_pct_tramo
            FROM   tramos_consumos
            WHERE  v_consumos_usd BETWEEN vmin_tramo AND vmax_tramo;
        EXCEPTION
            WHEN NO_DATA_FOUND THEN
                v_pct_tramo := 0;
        END;

        v_desc_consumos := ROUND(v_consumos_usd * v_pct_tramo * p_tipo_cambio);

        -- descuento por agencia VIAJES ALBERTI (12%) en el subtotal 
        v_agencia := fn_agencia(v_id_huesped);

        IF UPPER(v_agencia) = 'VIAJES ALBERTI' THEN
            v_desc_agencia := ROUND(v_subtotal * 0.12);
        ELSE
            v_desc_agencia := 0;
        END IF;

        -- total a pagar = subtotal - descuentos (SIN TOURSS)
        v_total := v_subtotal - v_desc_consumos - v_desc_agencia;

        -- INSERTT
        INSERT INTO detalle_diario_huespedes (
            id_huesped,
            nombre,
            agencia,
            alojamiento,
            consumos,
            tours,
            subtotal_pago,
            descuento_consumos,
            descuentos_agencia,
            total
        ) VALUES (
            v_id_huesped,
            v_nombre,
            v_agencia,
            v_alojamiento,
            v_consumos_pesos,
            v_tours_pesos,
            v_subtotal,
            v_desc_consumos,
            v_desc_agencia,
            v_total
        );

    END LOOP;

    COMMIT;

    DBMS_OUTPUT.PUT_LINE('Proceso sp_cobro_diario completado para fecha: '
                         || TO_CHAR(p_fecha, 'DD/MM/YYYY'));

EXCEPTION
    WHEN OTHERS THEN
        ROLLBACK;
        DBMS_OUTPUT.PUT_LINE('Error en sp_cobro_diario: ' || SQLERRM);
        RAISE;
END sp_cobro_diario;
/

-- ejecutamos el bloque de prueba para el procedimiento sp_cobro_diario con fecha 18/08/2021 y tipo de cambio 915

BEGIN
    sp_cobro_diario(
        p_fecha       => TO_DATE('18/08/2021', 'DD/MM/YYYY'),
        p_tipo_cambio => 915
    );
END;
/


-- CONSULTAS DE PRUEBA

-- Caso 1
SELECT id_consumo, id_reserva, id_huesped, monto
FROM   consumo
WHERE  id_huesped IN (340003, 340004, 340006, 340008, 340009)
ORDER BY id_huesped, id_consumo;

SELECT id_huesped, monto_consumos
FROM   total_consumos
WHERE  id_huesped IN (340003, 340004, 340006, 340008, 340009)
ORDER BY id_huesped;

-- Caso 2
SELECT
    id_huesped,
    SUBSTR(nombre, 1, 25)  AS nombre,
    SUBSTR(agencia, 1, 18) AS agencia,
    alojamiento,
    consumos,
    tours,
    subtotal_pago,
    descuento_consumos,
    descuentos_agencia,
    total
FROM   detalle_diario_huespedes
ORDER BY id_huesped;

-- Caso 2: errores registrados en REG_ERRORES
SELECT id_error,
       SUBSTR(nomsubprograma, 1, 80) AS subprograma,
       msg_error
FROM   reg_errores
ORDER BY id_error;