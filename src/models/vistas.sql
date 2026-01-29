CREATE OR REPLACE VIEW restaurant_day_work_mode AS
WITH daily_people AS (
    SELECT
        restaurant_slug,
        reservation_date,
        SUM(people) AS total_people
    FROM cover_reservations_clean
    WHERE went_to_restaurant = TRUE
    GROUP BY restaurant_slug, reservation_date
)
SELECT
    d.restaurant_slug,
    d.reservation_date,
    d.total_people,

    w.period_start,
    w.period_end,

    CASE
        WHEN d.total_people < w.p25_people THEN 'MUY_BAJO'
        WHEN d.total_people < w.p50_people THEN 'BAJO'
        WHEN d.total_people < w.p75_people THEN 'NORMAL'
        WHEN d.total_people < w.p90_people THEN 'ALTO'
        ELSE 'PICO'
    END AS work_mode

FROM daily_people d
JOIN gold_restaurant_work_modes w
  ON d.restaurant_slug = w.restaurant_slug
 AND d.reservation_date BETWEEN w.period_start AND w.period_end;

CREATE OR REPLACE VIEW vw_restaurant_service_work_modes AS

WITH service_daily AS (
    SELECT
        restaurant_slug,
        reservation_date,
        meal_shift,
        SUM(people) AS total_people
    FROM cover_reservations_clean
    WHERE went_to_restaurant = TRUE
      AND meal_shift IS NOT NULL
      AND people > 0
    GROUP BY restaurant_slug, reservation_date, meal_shift
)

SELECT
    sd.restaurant_slug,
    sd.reservation_date,
    sd.meal_shift,
    sd.total_people,

    g.p25_people,
    g.p50_people,
    g.p75_people,
    g.p90_people,

    CASE
        WHEN sd.total_people < g.p25_people THEN 'MUY_BAJO'
        WHEN sd.total_people < g.p50_people THEN 'BAJO'
        WHEN sd.total_people < g.p75_people THEN 'NORMAL'
        WHEN sd.total_people < g.p90_people THEN 'ALTO'
        ELSE 'PICO'
    END AS work_mode

FROM service_daily sd
JOIN gold_restaurant_service_work_modes g
  ON sd.restaurant_slug = g.restaurant_slug
 AND sd.meal_shift = g.meal_shift
 AND sd.reservation_date BETWEEN g.period_start AND g.period_end;

CREATE OR REPLACE VIEW vw_restaurant_service_staffing_base AS

WITH service_load AS (
    SELECT
        restaurant_slug,
        reservation_date,
        meal_shift,
        total_people,
        work_mode
    FROM vw_restaurant_service_work_modes
),

staffing_match AS (
    SELECT
        sl.restaurant_slug,
        sl.reservation_date,
        sl.meal_shift,
        sl.total_people,
        sl.work_mode,

        r.sala,
        r.cocina,
        r.max_total_people,

        ROW_NUMBER() OVER (
            PARTITION BY
                sl.restaurant_slug,
                sl.reservation_date,
                sl.meal_shift
            ORDER BY r.max_total_people
        ) AS rule_rank

    FROM service_load sl
    JOIN gold_staffing_capacity_rules r
      ON r.max_total_people >= sl.total_people
)

SELECT
    restaurant_slug,
    reservation_date,
    meal_shift,
    work_mode,
    total_people,

    sala   AS sala_recomendada,
    cocina AS cocina_recomendada,

    max_total_people AS regla_capacidad_usada

FROM staffing_match
WHERE rule_rank = 1;


CREATE OR REPLACE VIEW vw_restaurant_service_flow_15m AS

SELECT
    restaurant_slug,
    reservation_date,
    meal_shift,

    date_trunc('hour', service_ts)
        + floor(date_part('minute', service_ts) / 15) * interval '15 minutes'
        AS bucket_15m,

    SUM(people) AS people_inflow

FROM cover_reservations_clean
WHERE went_to_restaurant = TRUE
  AND people > 0
  AND service_ts IS NOT NULL
  AND meal_shift IS NOT NULL

GROUP BY
    restaurant_slug,
    reservation_date,
    meal_shift,
    bucket_15m;

CREATE OR REPLACE VIEW vw_restaurant_service_flow_staffing AS

WITH base_staffing AS (
    SELECT
        restaurant_slug,
        reservation_date,
        meal_shift,
        sala_recomendada,
        cocina_recomendada
    FROM vw_restaurant_service_staffing_base
),

flow AS (
    SELECT *
    FROM vw_restaurant_service_flow_15m
)

SELECT
    f.restaurant_slug,
    f.reservation_date,
    f.meal_shift,
    f.bucket_15m,
    f.people_inflow,

    b.sala_recomendada,
    b.cocina_recomendada,

    c.max_people_15min AS capacity_15m,

    GREATEST(
        f.people_inflow - c.max_people_15min,
        0
    ) AS overflow_people

FROM flow f
JOIN base_staffing b
  ON f.restaurant_slug = b.restaurant_slug
 AND f.reservation_date = b.reservation_date
 AND f.meal_shift = b.meal_shift

JOIN gold_staffing_flow_capacity c
  ON c.sala = b.sala_recomendada
 AND c.cocina = b.cocina_recomendada;


CREATE OR REPLACE VIEW vw_restaurant_service_theoretical_demand AS

SELECT
    restaurant_slug,
    reservation_date,
    meal_shift,
    bucket_15m,

    people_inflow,
    capacity_15m,
    overflow_people,

    CASE
        WHEN overflow_people > 0
        THEN CEIL(overflow_people / 5.0)::INTEGER
        ELSE 0
    END AS extra_sala_needed,

    CASE
        WHEN overflow_people > 0
        THEN CEIL(overflow_people / 10.0)::INTEGER
        ELSE 0
    END AS extra_cocina_needed

FROM vw_restaurant_service_flow_staffing;

CREATE OR REPLACE VIEW vw_restaurant_service_flow_15m_enriched AS

SELECT
    restaurant_slug,
    reservation_date,
    meal_shift,

    -- Bucket de 15 minutos calculado
    date_trunc('hour', service_ts)
      + floor(date_part('minute', service_ts) / 15) * interval '15 minutes'
        AS bucket_15m,

    COUNT(*)                  AS num_reservations,
    SUM(people)               AS people_inflow,
    AVG(people)::NUMERIC(5,2) AS avg_party_size

FROM cover_reservations_clean
WHERE went_to_restaurant = TRUE
  AND people > 0
  AND service_ts IS NOT NULL
  AND meal_shift IS NOT NULL

GROUP BY
    restaurant_slug,
    reservation_date,
    meal_shift,
    bucket_15m;

CREATE OR REPLACE VIEW vw_restaurant_service_peak_classification AS

SELECT
    restaurant_slug,
    reservation_date,
    meal_shift,
    bucket_15m,

    people_inflow,
    num_reservations,
    avg_party_size,

    -- Clasificación principal
    CASE
        WHEN num_reservations = 1 AND people_inflow >= 30
            THEN 'EVENTO_GRANDE'
        WHEN avg_party_size >= 6
            THEN 'LEGITIMO'
        WHEN avg_party_size <= 3
            THEN 'ARTIFICIAL'
        ELSE 'MIXTO'
    END AS peak_type

FROM vw_restaurant_service_flow_15m_enriched;

CREATE OR REPLACE VIEW vw_staffing_vs_peaks AS

SELECT
    p.restaurant_slug,
    p.reservation_date,
    p.meal_shift,
    p.bucket_15m,

    p.people_inflow,
    p.peak_type,

    -- Staffing teórico requerido
    r.sala   AS sala_needed,
    r.cocina AS cocina_needed

FROM vw_restaurant_service_peak_classification p

JOIN gold_staffing_capacity_rules r
  ON r.max_total_people = (
      SELECT MIN(r2.max_total_people)
      FROM gold_staffing_capacity_rules r2
      WHERE r2.max_total_people >= p.people_inflow
  )

WHERE p.peak_type != 'EVENTO_GRANDE';



