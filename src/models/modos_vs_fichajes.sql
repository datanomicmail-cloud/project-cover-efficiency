DROP VIEW IF EXISTS vw_service_staffing_vs_clockings;

CREATE VIEW vw_service_staffing_vs_clockings AS
WITH clockings_mapped AS (
    SELECT
        b.cover_restaurant_slug AS restaurant_slug,
        c.employee_code,
        c.entry_ts,
        COALESCE(c.exit_ts_corrected, c.exit_ts_raw) AS exit_ts,
        c.category_name
    FROM clockings_clean c
    JOIN bridge_units_mapal_cover b
      ON b.mapal_business_unit_id = c.business_unit_id
     AND b.is_current = TRUE
    WHERE COALESCE(c.exit_ts_corrected, c.exit_ts_raw) IS NOT NULL
),

clockings_with_area AS (
    SELECT
        cm.restaurant_slug,
        cm.employee_code,
        cm.entry_ts,
        cm.exit_ts,
        a.area
    FROM clockings_mapped cm
    JOIN gold_staffing_category_area a
      ON cm.category_name = a.category_name
    WHERE a.area IN ('SALA','COCINA')
),

service_clockings AS (
    SELECT
        restaurant_slug,
        entry_ts::date AS service_date,
        area,
        MIN(entry_ts) AS real_first_in,
        MAX(exit_ts)  AS real_last_out
    FROM clockings_with_area
    GROUP BY 1,2,3
),

base AS (
    SELECT
        s.restaurant_slug,
        s.reservation_date AS service_date,
        s.meal_shift,

        sc.area,

        CASE WHEN sc.area = 'SALA'   THEN s.sala_recommended_start
             WHEN sc.area = 'COCINA' THEN s.cocina_recommended_start
        END AS theoretical_start,

        CASE WHEN sc.area = 'SALA'   THEN s.sala_recommended_end
             WHEN sc.area = 'COCINA' THEN s.cocina_recommended_end
        END AS theoretical_end,

        sc.real_first_in,
        sc.real_last_out,

        s.total_people,
        s.sala_teorica,
        s.cocina_teorica

    FROM vw_service_staffing_stagger_recommendation s
    JOIN service_clockings sc
      ON sc.restaurant_slug = s.restaurant_slug
     AND sc.service_date    = s.reservation_date
)

SELECT
    *,
    GREATEST(0, EXTRACT(EPOCH FROM (theoretical_start - real_first_in)) / 60)::INT AS minutes_early,
    GREATEST(0, EXTRACT(EPOCH FROM (real_last_out - theoretical_end)) / 60)::INT AS minutes_late,
    (
      GREATEST(0, EXTRACT(EPOCH FROM (theoretical_start - real_first_in)) / 60)
      +
      GREATEST(0, EXTRACT(EPOCH FROM (real_last_out - theoretical_end)) / 60)
    )::INT AS minutes_extra_outside_window
FROM base;



CREATE OR REPLACE VIEW vw_service_real_presence_15m AS
WITH clockings_expanded AS (
    SELECT
        b.cover_restaurant_slug AS restaurant_slug,
        c.entry_ts,
        COALESCE(c.exit_ts_corrected, c.exit_ts_raw) AS exit_ts,
        c.category_name
    FROM clockings_clean c
    JOIN bridge_units_mapal_cover b
      ON b.mapal_business_unit_id = c.business_unit_id
     AND b.is_current = TRUE
    WHERE c.worked_minutes > 0
      AND COALESCE(c.exit_ts_corrected, c.exit_ts_raw) IS NOT NULL
),

clockings_with_area AS (
    SELECT
        ce.restaurant_slug,
        ce.entry_ts,
        ce.exit_ts,
        ce.entry_ts::date AS service_date,
        CASE
            WHEN ce.entry_ts::time >= TIME '06:00'
             AND ce.entry_ts::time <  TIME '18:00'
                THEN 'Comida'
            ELSE 'Cena'
        END AS meal_shift,
        a.area
    FROM clockings_expanded ce
    JOIN gold_staffing_category_area a
      ON ce.category_name = a.category_name
    WHERE a.area IN ('SALA','COCINA')
),

bucketed AS (
    SELECT
        restaurant_slug,
        service_date,
        meal_shift,
        area,
        generate_series(
            date_trunc('minute', entry_ts),
            date_trunc('minute', exit_ts),
            interval '15 minutes'
        ) AS bucket_15m
    FROM clockings_with_area
)

SELECT
    restaurant_slug,
    service_date,
    meal_shift,
    area,
    bucket_15m,
    COUNT(*) AS people_present
FROM bucketed
GROUP BY 1,2,3,4,5
ORDER BY 1,2,3,4,5;



CREATE TABLE gold_staffing_category_area (
    category_name TEXT PRIMARY KEY,
    area          TEXT NOT NULL CHECK (area IN ('SALA','COCINA','OTHER')),

    source_system TEXT NOT NULL DEFAULT 'ops',
    created_at    TIMESTAMP NOT NULL DEFAULT now(),
    updated_at    TIMESTAMP NOT NULL DEFAULT now()
);

