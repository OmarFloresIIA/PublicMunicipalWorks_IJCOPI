-- ============================================================
-- MEJORA 1: CATÁLOGO INPC (INEGI 2020-2025) Y CRITERIO C1 REAL
-- ============================================================
-- Extensión aditiva del Data Warehouse (`warehouse`):
--   1. Crea `warehouse.dim_inpc` con el INPC promedio anual oficial del INEGI
--      (base 2a quincena de julio 2018 = 100) para 2020-2025 y el factor de
--      deflación a pesos constantes de 2025 (INPC_2025 / INPC_anio).
--   2. Crea `warehouse.v_anomalias_c1_inpc` para reevaluar el criterio de costo
--      C1 (|z-score| > 3 por tipo de obra) sobre montos reales en pesos
--      constantes de 2025, conservando intactas `warehouse.v_anomalias_deteccion`
--      y todas las tablas y vistas existentes.
-- ============================================================

CREATE TABLE IF NOT EXISTS warehouse.dim_inpc (
    anio                  SMALLINT PRIMARY KEY,
    inpc_promedio_anual   NUMERIC(8,2) NOT NULL CHECK (inpc_promedio_anual > 0),
    anio_base             SMALLINT NOT NULL DEFAULT 2025,
    factor_deflacion_2025 NUMERIC(10,6) NOT NULL CHECK (factor_deflacion_2025 > 0),
    base_referencia       TEXT NOT NULL DEFAULT '2a quincena julio 2018 = 100',
    fuente                TEXT NOT NULL DEFAULT 'INEGI - Índice Nacional de Precios al Consumidor (INPC)',
    creado_en             TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

INSERT INTO warehouse.dim_inpc (anio, inpc_promedio_anual, anio_base, factor_deflacion_2025)
VALUES
    (2020, 107.61, 2025, ROUND(140.70 / 107.61, 6)),
    (2021, 113.73, 2025, ROUND(140.70 / 113.73, 6)),
    (2022, 122.71, 2025, ROUND(140.70 / 122.71, 6)),
    (2023, 129.49, 2025, ROUND(140.70 / 129.49, 6)),
    (2024, 135.58, 2025, ROUND(140.70 / 135.58, 6)),
    (2025, 140.70, 2025, ROUND(140.70 / 140.70, 6))
ON CONFLICT (anio) DO UPDATE SET
    inpc_promedio_anual   = EXCLUDED.inpc_promedio_anual,
    anio_base             = EXCLUDED.anio_base,
    factor_deflacion_2025 = EXCLUDED.factor_deflacion_2025;

-- Vista analítica: reevaluación de C1 (|z-score| > 3 por tipo de obra)
-- comparando montos nominales vs. montos reales en pesos constantes de 2025.
CREATE OR REPLACE VIEW warehouse.v_anomalias_c1_inpc AS
WITH base AS (
    SELECT
        fom.tiempo_key,
        t.anio,
        t.mes,
        fom.obra_key,
        o.obra_id,
        o.nombre_obra,
        regexp_replace(o.nombre_obra, ' #[0-9]+$', '') AS tipo_obra,
        fom.presupuesto_total AS presupuesto_nominal,
        fom.costo_acumulado AS costo_nominal,
        i.inpc_promedio_anual,
        i.factor_deflacion_2025,
        ROUND(fom.presupuesto_total * i.factor_deflacion_2025, 2) AS presupuesto_real_2025,
        ROUND(fom.costo_acumulado * i.factor_deflacion_2025, 2) AS costo_real_2025
    FROM warehouse.fact_obra_mensual fom
    JOIN warehouse.dim_tiempo t
      ON t.tiempo_key = fom.tiempo_key
    JOIN warehouse.dim_obra o
      ON o.obra_key = fom.obra_key
     AND o.es_actual = TRUE
    JOIN warehouse.dim_inpc i
      ON i.anio = t.anio
),
estadisticas AS (
    SELECT
        b.*,
        AVG(b.costo_nominal) OVER (PARTITION BY b.tipo_obra) AS media_nominal_tipo,
        STDDEV_POP(b.costo_nominal) OVER (PARTITION BY b.tipo_obra) AS desv_nominal_tipo,
        AVG(b.costo_real_2025) OVER (PARTITION BY b.tipo_obra) AS media_real_tipo,
        STDDEV_POP(b.costo_real_2025) OVER (PARTITION BY b.tipo_obra) AS desv_real_tipo
    FROM base b
),
puntajes AS (
    SELECT
        e.tiempo_key,
        e.anio,
        e.mes,
        e.obra_key,
        e.obra_id,
        e.nombre_obra,
        e.tipo_obra,
        e.presupuesto_nominal,
        e.costo_nominal,
        e.inpc_promedio_anual,
        e.factor_deflacion_2025,
        e.presupuesto_real_2025,
        e.costo_real_2025,
        CASE WHEN e.desv_nominal_tipo > 0
             THEN ROUND((ABS(e.costo_nominal - e.media_nominal_tipo) / e.desv_nominal_tipo)::numeric, 4)
             ELSE 0::numeric END AS z_costo_nominal,
        CASE WHEN e.desv_real_tipo > 0
             THEN ROUND((ABS(e.costo_real_2025 - e.media_real_tipo) / e.desv_real_tipo)::numeric, 4)
             ELSE 0::numeric END AS z_costo_real_inpc
    FROM estadisticas e
)
SELECT
    p.*,
    ROUND(p.z_costo_real_inpc - p.z_costo_nominal, 4) AS delta_z,
    (p.z_costo_nominal > 3.0) AS c1_nominal,
    (p.z_costo_real_inpc > 3.0) AS c1_real_inpc,
    ((p.z_costo_nominal > 3.0) IS DISTINCT FROM (p.z_costo_real_inpc > 3.0)) AS cambio_clasificacion
FROM puntajes p;
