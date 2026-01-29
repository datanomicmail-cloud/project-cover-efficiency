-- efficiency_scoring.sql
-- 🎯 Análisis de eficiencia operativa por servicio
-- Dependencias: vw_service_staffing_time_summary, vw_service_theoretical_staffing

-- ========================================
-- VISTA 1: Métricas detalladas de eficiencia
-- ========================================
CREATE OR REPLACE VIEW vw_gold_service_efficiency_metrics AS
WITH base AS (
    SELECT
        restaurant_slug,
        reservation_date,
        meal_shift,

        area,
        employee_count,
        staffing_needed,
        pct_inside_service
    FROM gold_service_staffing_time_summary
    WHERE area IN ('SALA', 'COCINA')
)

SELECT
    restaurant_slug,
    reservation_date,
    meal_shift,

    -- Dotación real
    SUM(employee_count) FILTER (WHERE area = 'SALA')   AS sala_real,
    SUM(employee_count) FILTER (WHERE area = 'COCINA') AS cocina_real,

    -- Dotación teórica
    SUM(staffing_needed) FILTER (WHERE area = 'SALA')   AS sala_teorica,
    SUM(staffing_needed) FILTER (WHERE area = 'COCINA') AS cocina_teorica,

    -- Ratios (%)
    ROUND(
        100.0 * SUM(employee_count) FILTER (WHERE area = 'SALA')
        / NULLIF(SUM(staffing_needed) FILTER (WHERE area = 'SALA'), 0),
        2
    ) AS sala_ratio,

    ROUND(
        100.0 * SUM(employee_count) FILTER (WHERE area = 'COCINA')
        / NULLIF(SUM(staffing_needed) FILTER (WHERE area = 'COCINA'), 0),
        2
    ) AS cocina_ratio,

    ROUND(
        100.0 * SUM(employee_count)
        / NULLIF(SUM(staffing_needed), 0),
        2
    ) AS total_ratio,

    -- Desbalance entre áreas
    ROUND(
        ABS(
            (
                100.0 * SUM(employee_count) FILTER (WHERE area = 'SALA')
                / NULLIF(SUM(staffing_needed) FILTER (WHERE area = 'SALA'), 0)
            )
            -
            (
                100.0 * SUM(employee_count) FILTER (WHERE area = 'COCINA')
                / NULLIF(SUM(staffing_needed) FILTER (WHERE area = 'COCINA'), 0)
            )
        ),
        2
    ) AS area_imbalance,

    -- Eficiencia media del servicio
    ROUND(AVG(pct_inside_service), 2) AS avg_pct_inside

FROM base
GROUP BY
    restaurant_slug,
    reservation_date,
    meal_shift;


-- ========================================
-- VISTA 2: Score de eficiencia (0-100)
-- ========================================
CREATE OR REPLACE VIEW vw_gold_service_efficiency_score AS
WITH base AS (
    SELECT
        restaurant_slug,
        reservation_date,
        meal_shift,

        sala_real,
        cocina_real,
        sala_teorica,
        cocina_teorica,

        total_ratio,
        avg_pct_inside,
        area_imbalance
    FROM gold_service_efficiency_metrics
),

penalties AS (
    SELECT
        *,

        -- Penalización por eficiencia operativa (0-30)
        CASE
            WHEN avg_pct_inside >= 85 THEN 0
            WHEN avg_pct_inside >= 75 THEN 5
            WHEN avg_pct_inside >= 65 THEN 12
            WHEN avg_pct_inside >= 55 THEN 20
            ELSE 30
        END AS efficiency_penalty,

        -- Penalización por dotación vs teórica (0-25)
        CASE
            WHEN total_ratio BETWEEN 95 AND 105 THEN 0
            WHEN total_ratio BETWEEN 90 AND 110 THEN 5
            WHEN total_ratio BETWEEN 85 AND 115 THEN 10
            WHEN total_ratio < 80 OR total_ratio > 120 THEN 25
            ELSE 15
        END AS dotacion_penalty,

        -- Penalización por desbalance entre áreas (0-20)
        CASE
            WHEN area_imbalance <= 5 THEN 0
            WHEN area_imbalance <= 10 THEN 3
            WHEN area_imbalance <= 15 THEN 8
            WHEN area_imbalance <= 20 THEN 15
            ELSE 20
        END AS imbalance_penalty,

        -- Bonus por equilibrio
        CASE
            WHEN area_imbalance <= 5 THEN 10
            WHEN area_imbalance <= 10 THEN 5
            ELSE 0
        END AS balance_bonus
    FROM base
)

SELECT
    restaurant_slug,
    reservation_date,
    meal_shift,

    -- Score final (0-100)
    GREATEST(
        0,
        LEAST(
            100,
            100
            - efficiency_penalty
            - dotacion_penalty
            - imbalance_penalty
            + balance_bonus
        )
    ) AS efficiency_score,

    -- Clasificación
    CASE
        WHEN
            100 - efficiency_penalty - dotacion_penalty - imbalance_penalty + balance_bonus >= 85
            THEN '⭐⭐⭐ EXCELENTE'
        WHEN
            100 - efficiency_penalty - dotacion_penalty - imbalance_penalty + balance_bonus >= 70
            THEN '⭐⭐ BUENO'
        WHEN
            100 - efficiency_penalty - dotacion_penalty - imbalance_penalty + balance_bonus >= 50
            THEN '⭐ REGULAR'
        ELSE '❌ MEJORAR'
    END AS performance_level,

    -- Desglose
    efficiency_penalty,
    dotacion_penalty,
    imbalance_penalty,
    balance_bonus

FROM penalties;

-- ========================================
-- VISTA 3: Ranking y benchmarking
-- ========================================

CREATE OR REPLACE VIEW vw_gold_restaurant_efficiency_ranking AS
SELECT
    s.restaurant_slug,
    s.reservation_date,
    s.meal_shift,

    -- Ranking diario
    ROW_NUMBER() OVER (
        PARTITION BY s.reservation_date, s.meal_shift
        ORDER BY s.efficiency_score DESC
    ) AS daily_rank,

    -- Media diaria
    ROUND(
        AVG(s.efficiency_score) OVER (
            PARTITION BY s.reservation_date, s.meal_shift
        ),
        2
    ) AS daily_avg_score,

    -- Día anterior
    LAG(s.efficiency_score) OVER (
        PARTITION BY s.restaurant_slug, s.meal_shift
        ORDER BY s.reservation_date
    ) AS previous_day_score,

    -- Cambio vs día anterior
    ROUND(
        s.efficiency_score
        - LAG(s.efficiency_score) OVER (
            PARTITION BY s.restaurant_slug, s.meal_shift
            ORDER BY s.reservation_date
        ),
        2
    ) AS score_change

FROM gold_service_efficiency_score s;
