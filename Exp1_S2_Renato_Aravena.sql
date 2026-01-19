TRUNCATE TABLE USUARIO_CLAVE;
/


DECLARE

    v_fecha_proceso DATE := SYSDATE;

    -- SECCIÓN DE DECLARACIÓN DE VARIABLES
    -- Aquí definimos todas las variables que usaremos

    -- Variables para datos del empleado (usando %TYPE para que coincidan con la BD)
    v_id_emp EMPLEADO.ID_EMP%TYPE;
    v_numrun_emp EMPLEADO.NUMRUN_EMP%TYPE;
    v_dvrun_emp EMPLEADO.DVRUN_EMP%TYPE;
    v_pnombre_emp EMPLEADO.PNOMBRE_EMP%TYPE;
    v_snombre_emp EMPLEADO.SNOMBRE_EMP%TYPE;
    v_apmaterno_emp EMPLEADO.APMATERNO_EMP%TYPE;
    v_appaterno_emp EMPLEADO.APPATERNO_EMP%TYPE;
    v_sueldo_base EMPLEADO.SUELDO_BASE%TYPE;
    v_fecha_nac EMPLEADO.FECHA_NAC%TYPE;
    v_fecha_contrato EMPLEADO.FECHA_CONTRATO%TYPE;
    v_id_estado_civil EMPLEADO.ID_ESTADO_CIVIL%TYPE;

    -- Variables para almacenar nombre completo del empleado
    v_nombre_completo VARCHAR2(200);

    -- Variables para estado civil
    v_nombre_estado_civil ESTADO_CIVIL.NOMBRE_ESTADO_CIVIL%TYPE;
    v_letra_estado_civil VARCHAR2(1);

    -- Variables para construcción del nombre de usuario
    v_nombre_usuario VARCHAR2(20);
    v_tres_letras_nombre VARCHAR2(3);
    v_largo_nombre NUMBER(2);
    v_ultimo_digito_sueldo VARCHAR2(1);
    v_anios_trabajados NUMBER(3);

    -- Variables para construcción de la clave
    v_clave_usuario VARCHAR2(30);
    v_tercer_digito_run VARCHAR2(1);
    v_anio_nac_mas_dos NUMBER(4);
    v_ultimos_tres_sueldo VARCHAR2(3);
    v_dos_letras_apellido VARCHAR2(2);
    v_mes_anio_actual VARCHAR2(6);

    -- Variables para control de iteraciones
    v_contador_iteraciones NUMBER(3) := 0;
    v_total_empleados NUMBER(3) := 0;





BEGIN

    SAVEPOINT inicio_proceso;  -- Punto de guardado al inicio

    -- SECCIÓN DE EJECUCIÓN

    -- Contar total de empleados
    -- Esta consulta SELECT cuenta cuántos empleados hay entre ID 100 y 320
    SELECT COUNT(*)
    INTO v_total_empleados
    FROM EMPLEADO
    WHERE ID_EMP BETWEEN 100 AND 320;

    -- Mostrar mensaje en consola
    DBMS_OUTPUT.PUT_LINE('EMPLEADOS ');
    DBMS_OUTPUT.PUT_LINE('Total de empleados a procesar: ' || v_total_empleados);
    DBMS_OUTPUT.PUT_LINE('Fecha de proceso: ' || TO_CHAR(v_fecha_proceso, 'DD/MM/YYYY'));
    DBMS_OUTPUT.PUT_LINE('');

    -- PASO 2: Procesar cada empleado
    FOR i IN 100..320 LOOP

        -- Verificar si existe un empleado con este ID
        BEGIN
            -- PASO 3: OBTENER DATOS
            SELECT
                E.ID_EMP,
                E.NUMRUN_EMP,
                E.DVRUN_EMP,
                E.PNOMBRE_EMP,
                E.SNOMBRE_EMP,
                E.APPATERNO_EMP,
                E.APMATERNO_EMP,
                E.SUELDO_BASE,
                E.FECHA_NAC,
                E.FECHA_CONTRATO,
                E.ID_ESTADO_CIVIL,
                EC.NOMBRE_ESTADO_CIVIL
            INTO
                v_id_emp,
                v_numrun_emp,
                v_dvrun_emp,
                v_pnombre_emp,
                v_snombre_emp,
                v_appaterno_emp,
                v_apmaterno_emp,
                v_sueldo_base,
                v_fecha_nac,
                v_fecha_contrato,
                v_id_estado_civil,
                v_nombre_estado_civil
            FROM EMPLEADO E
            INNER JOIN ESTADO_CIVIL EC ON E.ID_ESTADO_CIVIL = EC.ID_ESTADO_CIVIL
            WHERE E.ID_EMP = i;

            v_contador_iteraciones := v_contador_iteraciones + 1;

            -- CONSTRUCCIÓN DEL NOMBRE DE USUARIO

            -- 1. Primera letra del estado civil en minúscula
            -- LOWER convierte a minúsculas
            -- SUBSTR(txt, posi, cantidad) extrae caracteres
            v_letra_estado_civil := LOWER(SUBSTR(v_nombre_estado_civil, 1, 1));

            -- 2. Tres primeras letras del primer nombre en minúsculas
            v_tres_letras_nombre := UPPER(SUBSTR(v_pnombre_emp, 1, 3));

            -- 3. Largo del primer nombre
            v_largo_nombre := LENGTH(v_pnombre_emp);

            -- 4. Último dígito del sueldo
            -- MOD(número, 10) obtiene el residuo de dividir entre 10 (último dígito)
            v_ultimo_digito_sueldo := TO_CHAR(MOD(v_sueldo_base, 10));

            -- 5. Calcular años trabajados
            -- TRUNC quita los decimales
            v_anios_trabajados := TRUNC(MONTHS_BETWEEN(v_fecha_proceso, v_fecha_contrato) / 12);

            -- 6. Construir nombre de usuario
            -- || es el operador de concatenación (une textos)
            v_nombre_usuario := v_letra_estado_civil ||
                                v_tres_letras_nombre ||
                                TO_CHAR(v_largo_nombre) ||
                                '*' ||
                                v_ultimo_digito_sueldo ||
                                v_dvrun_emp ||
                                TO_CHAR(v_anios_trabajados);

            -- 7. Agregar X si lleva menos de 10 años
            IF v_anios_trabajados < 10 THEN
                v_nombre_usuario := v_nombre_usuario || 'X';
            END IF;

            -- CONSTRUCCIÓN DE LA CLAVE

            -- 1. Tercer dígito del RUN
            -- Convertimos el RUN a texto y extraemos el 3er carácter
            v_tercer_digito_run := SUBSTR(TO_CHAR(v_numrun_emp), 3, 1);

            -- 2. Año de nacimiento + 2
            -- EXTRACT saca el año de una fecha
            v_anio_nac_mas_dos := EXTRACT(YEAR FROM v_fecha_nac) + 2;

            -- 3. Últimos tres dígitos del sueldo - 1
            -- MOD(sueldo, 1000) obtiene los últimos 3 dígitos
            v_ultimos_tres_sueldo := LPAD(TO_CHAR(MOD(v_sueldo_base, 1000) - 1), 3, '0');

            -- 4. Dos letras del apellido según estado civil
            -- CASE es como un menú de opciones
            CASE
                -- CASADO o ACUERDO DE UNION CIVIL: primeras dos letras
                WHEN v_id_estado_civil IN (10, 60) THEN
                    v_dos_letras_apellido := LOWER(SUBSTR(v_appaterno_emp, 1, 2));

                -- DIVORCIADO o SOLTERO: primera y última letra
                WHEN v_id_estado_civil IN (20, 30) THEN
                    v_dos_letras_apellido := LOWER(SUBSTR(v_appaterno_emp, 1, 1) ||
                                                   SUBSTR(v_appaterno_emp, -1, 1));

                -- VIUDO: antepenúltima y penúltima
                WHEN v_id_estado_civil = 40 THEN
                    v_dos_letras_apellido := LOWER(SUBSTR(v_appaterno_emp, -3, 1) ||
                                                   SUBSTR(v_appaterno_emp, -2, 1));

                -- SEPARADO: últimas dos letras
                WHEN v_id_estado_civil = 50 THEN
                    v_dos_letras_apellido := LOWER(SUBSTR(v_appaterno_emp, -2, 2));

                -- Si no coincide con ninguno (no debería pasar)
                ELSE
                    v_dos_letras_apellido := 'xx';
            END CASE;

            -- 5. Mes y año actual en formato MMAAAA
            v_mes_anio_actual := TO_CHAR(v_fecha_proceso, 'MMYYYY');

            -- 6. Construir la clave completa
            v_clave_usuario := v_tercer_digito_run ||          -- 3er dígito RUN
                              TO_CHAR(v_anio_nac_mas_dos) ||   -- Año nac + 2
                              v_ultimos_tres_sueldo ||         -- Últimos 3 sueldo - 1
                              v_dos_letras_apellido ||         -- 2 letras apellido
                              TO_CHAR(v_id_emp) ||             -- ID empleado
                              v_mes_anio_actual;               -- Mes y año actual

            -- CONSTRUCCIÓN DEL NOMBRE COMPLETO
            -- Unimos apellidos y nombres con espacios
            v_nombre_completo := UPPER(TRIM(v_pnombre_emp || ' ' || v_snombre_emp || ' ' ||
                                            v_appaterno_emp || ' ' || v_apmaterno_emp));

            --  INSERTAR EN LA TABLA
            INSERT INTO USUARIO_CLAVE (
                ID_EMP,
                NUMRUN_EMP,
                DVRUN_EMP,
                NOMBRE_EMPLEADO,
                NOMBRE_USUARIO,
                CLAVE_USUARIO
            ) VALUES (
                v_id_emp,
                v_numrun_emp,
                v_dvrun_emp,
                v_nombre_completo,
                v_nombre_usuario,
                v_clave_usuario
            );

            -- Mostrar progreso cada 5 empleados
            IF MOD(v_contador_iteraciones, 5) = 0 THEN
                DBMS_OUTPUT.PUT_LINE('Procesados: ' || v_contador_iteraciones || ' empleados...');
            END IF;

        EXCEPTION
            -- Si hay un error (por ejemplo, el empleado no existe)
            WHEN NO_DATA_FOUND THEN
                -- NO_DATA_FOUND se activa cuando SELECT no encuentra datos
                NULL;  -- NULL significa "no hacer nada"

            WHEN OTHERS THEN
                -- OTHERS captura cualquier otro error
                DBMS_OUTPUT.PUT_LINE('Error procesando empleado ID ' || i || ': ' || SQLERRM);
        END;

    END LOOP;  -- Fin del ciclo FOR

    -- ===== VERIFICACIÓN Y CONFIRMACIÓN =====

    DBMS_OUTPUT.PUT_LINE('');
    DBMS_OUTPUT.PUT_LINE('RESUMEN DEL PROCESO');
    DBMS_OUTPUT.PUT_LINE('Total esperado: ' || v_total_empleados);
    DBMS_OUTPUT.PUT_LINE('Total procesado: ' || v_contador_iteraciones);

    -- Verificar que se procesaron todos los empleados
    IF v_contador_iteraciones = v_total_empleados THEN
        -- COMMIT confirma los cambios en la base de datos
        COMMIT;
        DBMS_OUTPUT.PUT_LINE('PROCESO COMPLETADO EXITOSAMENTE');
        DBMS_OUTPUT.PUT_LINE('Ejecutando Commit...');
    ELSE
        -- ROLLBACK deshace los cambios
        ROLLBACK;
        DBMS_OUTPUT.PUT_LINE('ERROR: No se procesaron todos los empleados');
        DBMS_OUTPUT.PUT_LINE('Ejecutando Rollback...');
    END IF;

EXCEPTION
    -- Capturar errores generales del bloque
    WHEN OTHERS THEN
        ROLLBACK;
        DBMS_OUTPUT.PUT_LINE('ERROR GENERAL: ' || SQLERRM);
END;
/


-- Esta consulta muestra todos los registros creados
SELECT
    ID_EMP,
    NUMRUN_EMP || '-' || DVRUN_EMP AS RUN_EMPLEADO,
    NOMBRE_EMPLEADO,
    NOMBRE_USUARIO,
    CLAVE_USUARIO
FROM USUARIO_CLAVE
ORDER BY ID_EMP;