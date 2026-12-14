-- ============================================================
-- COMPARATIVA ANTES vs. DESPUÉS: CRITERIO C1 NOMINAL vs. INPC (BASE 2025)
-- ============================================================
-- Ejecutar sobre la base PostgreSQL `obras_publicas` después de cargar
-- `db/arquitectura/INPC_Y_C1_REAL.sql`.

\echo '=== 1. CATALOGO INPC OFICIAL INEGI (2020-2025, BASE 2025) ==='
SELECT
    anio,
    inpc_promedio_anual,
    factor_deflacion_2025,
    base_referencia
FROM warehouse.dim_inpc
ORDER BY anio;

\echo ''
\echo '=== 2. COMPARATIVA C1 POR ANIO: ANTES (NOMINAL) vs. DESPUES (REAL INPC 2025) ==='
WITH por_anio AS (
    SELECT
        anio::TEXT AS periodo,
        COUNT(*) AS registros,
        COUNT(*) FILTER (WHERE c1_nominal) AS c1_antes_nominal,
        COUNT(*) FILTER (WHERE c1_real_inpc) AS c1_despues_inpc,
        COUNT(*) FILTER (WHERE c1_real_inpc) - COUNT(*) FILTER (WHERE c1_nominal) AS delta_alertas,
        COUNT(*) FILTER (WHERE NOT c1_nominal AND c1_real_inpc) AS nuevas_alertas_reales,
        COUNT(*) FILTER (WHERE c1_nominal AND NOT c1_real_inpc) AS falsos_positivos_inflacion,
        ROUND(AVG(z_costo_nominal), 4) AS z_promedio_antes,
        ROUND(AVG(z_costo_real_inpc), 4) AS z_promedio_despues
    FROM warehouse.v_anomalias_c1_inpc
    GROUP BY anio
),
total AS (
    SELECT
        'TOTAL'::TEXT AS periodo,
        COUNT(*) AS registros,
        COUNT(*) FILTER (WHERE c1_nominal) AS c1_antes_nominal,
        COUNT(*) FILTER (WHERE c1_real_inpc) AS c1_despues_inpc,
        COUNT(*) FILTER (WHERE c1_real_inpc) - COUNT(*) FILTER (WHERE c1_nominal) AS delta_alertas,
        COUNT(*) FILTER (WHERE NOT c1_nominal AND c1_real_inpc) AS nuevas_alertas_reales,
        COUNT(*) FILTER (WHERE c1_nominal AND NOT c1_real_inpc) AS falsos_positivos_inflacion,
        ROUND(AVG(z_costo_nominal), 4) AS z_promedio_antes,
        ROUND(AVG(z_costo_real_inpc), 4) AS z_promedio_despues
    FROM warehouse.v_anomalias_c1_inpc
)
SELECT * FROM por_anio
UNION ALL
SELECT * FROM total
ORDER BY periodo;

\echo ''
\echo '=== 3. EJEMPLOS DE OBRAS CUYA CLASIFICACION C1 CAMBIO AL AJUSTAR POR INFLACION ==='
SELECT
    anio,
    mes,
    obra_id,
    tipo_obra,
    costo_nominal,
    costo_real_2025,
    z_costo_nominal AS z_antes,
    z_costo_real_inpc AS z_despues,
    delta_z,
    c1_nominal AS c1_antes,
    c1_real_inpc AS c1_despues
FROM warehouse.v_anomalias_c1_inpc
WHERE cambio_clasificacion = TRUE
ORDER BY anio, ABS(delta_z) DESC, obra_id
LIMIT 15;
