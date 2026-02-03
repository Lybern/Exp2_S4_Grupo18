/* =========================================================================
   ACTIVIDAD: Usando cursores explícitos complejos para procesar información
   Grupo 18
   DOCENTE: Eithel Klauss Rojas (PRY2206)
   ========================================================================= */

/* =========================================================
   CASO 1: SISTEMA DE PUNTOS "CÍRCULO ALL THE BEST"
   ========================================================= */

-- 1. Definición de variables BIND para parámetros de entrada
VARIABLE b_tramo1_ini NUMBER;
VARIABLE b_tramo1_fin NUMBER;
VARIABLE b_tramo2_ini NUMBER;
VARIABLE b_tramo2_fin NUMBER;

EXEC :b_tramo1_ini := 500000;
EXEC :b_tramo1_fin := 700000;
EXEC :b_tramo2_ini := 700001;
EXEC :b_tramo2_fin := 900000;

DECLARE
    -- Año de proceso dinámico (Año anterior)
    v_anio_proceso NUMBER := EXTRACT(YEAR FROM SYSDATE) - 1;

    -- 2. VARRAY para puntos (250 base, 300 extra t1, 550 extra t2, 700 extra t3)
    TYPE t_puntos_varray IS VARRAY(4) OF NUMBER;
    v_puntos t_puntos_varray := t_puntos_varray(250, 300, 550, 700);

    -- 3. Registro PL/SQL para transacciones
    TYPE r_transaccion IS RECORD (
        numrun              NUMBER,
        dvrun               VARCHAR2(1),
        nro_tarjeta         NUMBER,
        nro_transaccion     NUMBER,
        fecha_transaccion   DATE,
        tipo_transaccion    VARCHAR2(40),
        monto_transaccion   NUMBER,
        cod_tipo_cliente    NUMBER
    );
    v_reg_trans r_transaccion;

    -- 4. Cursor variable (Sin parámetro)
    TYPE ref_cursor IS REF CURSOR;
    c_trans_var ref_cursor;

    -- 5. Cursor explícito con parámetro para el resumen mensual
    CURSOR c_resumen_mensual (p_mes_anno VARCHAR2) IS
        SELECT tipo_transaccion,
               SUM(monto_transaccion) total_monto,
               SUM(puntos_allthebest) total_puntos
        FROM DETALLE_PUNTOS_TARJETA_CATB
        WHERE TO_CHAR(fecha_transaccion, 'MMYYYY') = p_mes_anno
        GROUP BY tipo_transaccion;

    -- Variables de cálculo
    v_pts_base   NUMBER;
    v_pts_extra  NUMBER;
    v_factor     NUMBER;

BEGIN
    -- Limpieza de tablas previa ejecución (Truncar)
    EXECUTE IMMEDIATE 'TRUNCATE TABLE DETALLE_PUNTOS_TARJETA_CATB';
    EXECUTE IMMEDIATE 'TRUNCATE TABLE RESUMEN_PUNTOS_TARJETA_CATB';

    -- Apertura de cursor variable para transacciones del año anterior
    OPEN c_trans_var FOR
        SELECT c.numrun, c.dvrun, t.nro_tarjeta, tr.nro_transaccion, 
               tr.fecha_transaccion, tt.nombre_tptran_tarjeta, tr.monto_transaccion,
               c.cod_tipo_cliente
        FROM transaccion_tarjeta_cliente tr
        JOIN tarjeta_cliente t ON tr.nro_tarjeta = t.nro_tarjeta
        JOIN cliente c ON t.numrun = c.numrun
        JOIN tipo_transaccion_tarjeta tt ON tr.cod_tptran_tarjeta = tt.cod_tptran_tarjeta
        WHERE EXTRACT(YEAR FROM tr.fecha_transaccion) = v_anio_proceso
        ORDER BY tr.fecha_transaccion ASC, c.numrun ASC, tr.nro_transaccion ASC;

    LOOP
        FETCH c_trans_var INTO v_reg_trans;
        EXIT WHEN c_trans_var%NOTFOUND;

        -- Cálculo base: 250 pts por cada $100.000 del monto
        v_factor := FLOOR(v_reg_trans.monto_transaccion / 100000);
        v_pts_base := v_factor * v_puntos(1);
        v_pts_extra := 0;

        -- Aplicar lógica para los puntos extras: Solo dueña de casa (30) o pensionado (40)
        IF v_reg_trans.cod_tipo_cliente IN (30, 40) THEN
            IF v_reg_trans.monto_transaccion BETWEEN :b_tramo1_ini AND :b_tramo1_fin THEN
                v_pts_extra := v_factor * v_puntos(2); -- +300 por cada 100k
            ELSIF v_reg_trans.monto_transaccion BETWEEN :b_tramo2_ini AND :b_tramo2_fin THEN
                v_pts_extra := v_factor * v_puntos(3); -- +550 por cada 100k
            ELSIF v_reg_trans.monto_transaccion > :b_tramo2_fin THEN
                v_pts_extra := v_factor * v_puntos(4); -- +700 por cada 100k
            END IF;
        END IF;

        -- Inserción en tabla de detalle
        INSERT INTO DETALLE_PUNTOS_TARJETA_CATB VALUES (
            v_reg_trans.numrun, v_reg_trans.dvrun, v_reg_trans.nro_tarjeta,
            v_reg_trans.nro_transaccion, v_reg_trans.fecha_transaccion,
            v_reg_trans.tipo_transaccion, v_reg_trans.monto_transaccion,
            (v_pts_base + v_pts_extra)
        );
    END LOOP;
    CLOSE c_trans_var;

    -- Generación de resumen mensual usando el cursor paramétrico
    FOR r_mes IN (SELECT DISTINCT TO_CHAR(fecha_transaccion, 'MMYYYY') mes FROM DETALLE_PUNTOS_TARJETA_CATB ORDER BY mes) LOOP
        
        -- Fila inicial para el mes
        INSERT INTO RESUMEN_PUNTOS_TARJETA_CATB (mes_anno, monto_total_compras, total_puntos_compras, monto_total_avances, total_puntos_avances, monto_total_savances, total_puntos_savances)
        VALUES (r_mes.mes, 0, 0, 0, 0, 0, 0);

        FOR r_res IN c_resumen_mensual(r_mes.mes) LOOP
            IF r_res.tipo_transaccion LIKE '%S%per%' THEN
                UPDATE RESUMEN_PUNTOS_TARJETA_CATB SET monto_total_savances = r_res.total_monto, 
                total_puntos_savances = r_res.total_puntos WHERE mes_anno = r_mes.mes;
            ELSIF r_res.tipo_transaccion LIKE 'Avance%' THEN
                UPDATE RESUMEN_PUNTOS_TARJETA_CATB SET monto_total_avances = r_res.total_monto, 
                total_puntos_avances = r_res.total_puntos WHERE mes_anno = r_mes.mes;
            ELSE -- Compras
                UPDATE RESUMEN_PUNTOS_TARJETA_CATB SET monto_total_compras = r_res.total_monto, 
                total_puntos_compras = r_res.total_puntos WHERE mes_anno = r_mes.mes;
            END IF;
        END LOOP;
    END LOOP;

    COMMIT;
END;
/


/* =========================================================
   CASO 2: APORTE SBIF
   ========================================================= */
DECLARE
    -- Año actual para el procesamiento
    v_anio_actual NUMBER := EXTRACT(YEAR FROM SYSDATE);

    -- Cursor 1: Detalle (Explícito sin parámetro)
    CURSOR c_detalle_sbif IS
        SELECT c.numrun, c.dvrun, tc.nro_tarjeta, ttc.nro_transaccion,
               ttc.fecha_transaccion, tt.nombre_tptran_tarjeta, ttc.monto_total_transaccion
        FROM cliente c
        JOIN tarjeta_cliente tc ON tc.numrun = c.numrun
        JOIN transaccion_tarjeta_cliente ttc ON ttc.nro_tarjeta = tc.nro_tarjeta
        JOIN tipo_transaccion_tarjeta tt ON tt.cod_tptran_tarjeta = ttc.cod_tptran_tarjeta
        WHERE EXTRACT(YEAR FROM ttc.fecha_transaccion) = v_anio_actual
          AND (tt.nombre_tptran_tarjeta LIKE '%Avance%' OR tt.nombre_tptran_tarjeta LIKE '%S%per%')
        ORDER BY ttc.fecha_transaccion ASC, c.numrun ASC;

    -- Cursor 2: Resumen (Explícito con parámetro)
    CURSOR c_resumen_sbif (p_mes_anno VARCHAR2) IS
        SELECT tipo_transaccion, 
               SUM(monto_transaccion) total_monto, 
               SUM(aporte_sbif) total_aporte
        FROM detalle_aporte_sbif
        WHERE TO_CHAR(fecha_transaccion, 'MMYYYY') = p_mes_anno
        GROUP BY tipo_transaccion;

    v_reg_sbif c_detalle_sbif%ROWTYPE;
    v_monto_aporte NUMBER;

BEGIN
    -- Limpieza de tablas caso 2
    EXECUTE IMMEDIATE 'TRUNCATE TABLE detalle_aporte_sbif';
    EXECUTE IMMEDIATE 'TRUNCATE TABLE resumen_aporte_sbif';

    -- Procesamiento de detalle mediante cursor 1
    OPEN c_detalle_sbif;
    LOOP
        FETCH c_detalle_sbif INTO v_reg_sbif;
        EXIT WHEN c_detalle_sbif%NOTFOUND;

        -- Cálculo del aporte según la tabla de tramos
        SELECT ROUND(v_reg_sbif.monto_total_transaccion * porc_aporte_sbif / 100)
        INTO v_monto_aporte
        FROM tramo_aporte_sbif
        WHERE v_reg_sbif.monto_total_transaccion BETWEEN tramo_inf_av_sav AND tramo_sup_av_sav;

        INSERT INTO detalle_aporte_sbif VALUES (
            v_reg_sbif.numrun, v_reg_sbif.dvrun, v_reg_sbif.nro_tarjeta,
            v_reg_sbif.nro_transaccion, v_reg_sbif.fecha_transaccion,
            v_reg_sbif.nombre_tptran_tarjeta, v_reg_sbif.monto_total_transaccion, v_monto_aporte
        );
    END LOOP;
    CLOSE c_detalle_sbif;

    -- Procesamiento de resumen mediante cursor 2 con parámetro
    FOR r_mes IN (SELECT DISTINCT TO_CHAR(fecha_transaccion, 'MMYYYY') mes FROM detalle_aporte_sbif ORDER BY mes) LOOP
        FOR r_res IN c_resumen_sbif(r_mes.mes) LOOP
            INSERT INTO resumen_aporte_sbif VALUES (
                r_mes.mes, r_res.tipo_transaccion, r_res.total_monto, r_res.total_aporte
            );
        END LOOP;
    END LOOP;

    COMMIT;
END;
/

-- CONSULTAS DE VERIFICACIÓN FINAL
SELECT * FROM detalle_puntos_tarjeta_catb ORDER BY fecha_transaccion, numrun;
SELECT * FROM resumen_puntos_tarjeta_catb ORDER BY mes_anno;
SELECT * FROM detalle_aporte_sbif ORDER BY fecha_transaccion, numrun;
SELECT * FROM resumen_aporte_sbif ORDER BY mes_anno, tipo_transaccion;