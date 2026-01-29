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

CREATE OR REPLACE VIEW vw_service_time_buckets_15m AS

SELECT
    r.restaurant_slug,
    r.reservation_date,
    r.meal_shift,

    generate_series(
        date_trunc('hour', MIN(r.service_ts)),
        date_trunc('hour', MAX(r.service_ts + (r.duration_minutes || ' minutes')::interval)),
        interval '15 minutes'
    ) AS bucket_15m

FROM cover_reservations_clean r
WHERE r.went_to_restaurant = TRUE
  AND r.service_ts IS NOT NULL
  AND r.duration_minutes IS NOT NULL
GROUP BY
    r.restaurant_slug,
    r.reservation_date,
    r.meal_shift;

CREATE OR REPLACE VIEW vw_service_bucket_occupancy_base AS

SELECT
    b.restaurant_slug,
    b.reservation_date,
    b.meal_shift,
    b.bucket_15m,

    r.reservation_id,
    r.people,

    CASE
        WHEN p.peak_type = 'EVENTO_GRANDE' THEN TRUE
        ELSE FALSE
    END AS is_evento_grande

FROM vw_service_time_buckets_15m b
JOIN cover_reservations_clean r
  ON b.restaurant_slug = r.restaurant_slug
 AND b.reservation_date = r.reservation_date
 AND b.meal_shift = r.meal_shift
 AND b.bucket_15m >= r.service_ts
 AND b.bucket_15m < r.service_ts + (r.duration_minutes || ' minutes')::interval

LEFT JOIN vw_restaurant_service_peak_classification p
  ON r.restaurant_slug = p.restaurant_slug
 AND r.reservation_date = p.reservation_date
 AND r.meal_shift = p.meal_shift
 AND date_trunc('hour', r.service_ts)
     + floor(date_part('minute', r.service_ts) / 15) * interval '15 minutes'
     = p.bucket_15m

WHERE r.went_to_restaurant = TRUE
  AND r.people > 0;


CREATE OR REPLACE VIEW vw_service_bucket_occupancy AS

SELECT
    restaurant_slug,
    reservation_date,
    meal_shift,
    bucket_15m,

    -- Ocupación total (incluye eventos)
    SUM(people) AS occupancy_total_people,

    -- Ocupación estándar (excluye eventos grandes)
    SUM(
        CASE
            WHEN is_evento_grande = FALSE THEN people
            ELSE 0
        END
    ) AS occupancy_standard_people

FROM vw_service_bucket_occupancy_base
GROUP BY
    restaurant_slug,
    reservation_date,
    meal_shift,
    bucket_15m;

CREATE OR REPLACE VIEW vw_service_theoretical_staffing AS
WITH service_totals AS (

    SELECT
        restaurant_slug,
        reservation_date,
        meal_shift,
        SUM(people) AS total_people
    FROM cover_reservations_clean
    WHERE went_to_restaurant = TRUE
      AND people > 0
      AND meal_shift IS NOT NULL
    GROUP BY
        restaurant_slug,
        reservation_date,
        meal_shift
),

staffing_match AS (

    SELECT
        s.restaurant_slug,
        s.reservation_date,
        s.meal_shift,
        s.total_people,

        r.sala,
        r.cocina,

        ROW_NUMBER() OVER (
            PARTITION BY
                s.restaurant_slug,
                s.reservation_date,
                s.meal_shift
            ORDER BY r.max_total_people
        ) AS rule_rank

    FROM service_totals s
    JOIN gold_staffing_capacity_rules r
      ON r.max_total_people >= s.total_people
)

SELECT
    restaurant_slug,
    reservation_date,
    meal_shift,
    total_people,

    sala   AS sala_teorica,
    cocina AS cocina_teorica

FROM staffing_match
WHERE rule_rank = 1;

CREATE OR REPLACE VIEW vw_service_occupancy_summary AS
WITH occ AS (
    SELECT
        restaurant_slug,
        reservation_date,
        meal_shift,
        bucket_15m,
        occupancy_standard_people
    FROM vw_service_bucket_occupancy
),

service_peaks AS (
    SELECT
        restaurant_slug,
        reservation_date,
        meal_shift,
        MAX(occupancy_standard_people) AS peak_occupancy
    FROM occ
    GROUP BY 1,2,3
),

occ_with_peak AS (
    SELECT
        o.*,
        p.peak_occupancy,
        (p.peak_occupancy * 0.60) AS threshold_60
    FROM occ o
    JOIN service_peaks p
      ON o.restaurant_slug = p.restaurant_slug
     AND o.reservation_date = p.reservation_date
     AND o.meal_shift = p.meal_shift
)

SELECT
    restaurant_slug,
    reservation_date,
    meal_shift,

    MIN(bucket_15m) FILTER (WHERE occupancy_standard_people > 0) AS first_active_bucket,
    MAX(bucket_15m) FILTER (WHERE occupancy_standard_people > 0) AS last_active_bucket,

    MAX(peak_occupancy) AS peak_occupancy,

    MIN(bucket_15m) FILTER (WHERE occupancy_standard_people >= threshold_60) AS ramp_up_bucket,
    MAX(bucket_15m) FILTER (WHERE occupancy_standard_people >= threshold_60) AS ramp_down_bucket,

    -- peak time (bucket donde ocurre el máximo)
    MIN(bucket_15m) FILTER (WHERE occupancy_standard_people = peak_occupancy) AS peak_bucket

FROM occ_with_peak
GROUP BY 1,2,3;


CREATE OR REPLACE VIEW vw_service_staffing_stagger_recommendation AS
SELECT
    s.restaurant_slug,
    s.reservation_date,
    s.meal_shift,

    -- Dotación teórica del servicio
    t.total_people,
    t.sala_teorica,
    t.cocina_teorica,

    -- Ocupación
    s.peak_occupancy,
    s.first_active_bucket,
    s.peak_bucket,
    s.last_active_bucket,

    s.ramp_up_bucket,
    s.ramp_down_bucket,

    /* ============================
       REGLAS OPERATIVAS REALES
       ============================ */

    -- SALA
    -- Entra ~1h antes del primer cliente
    (s.first_active_bucket - interval '60 minutes')
        AS sala_recommended_start,

    -- Sale ~45 min después del último cliente
    (s.last_active_bucket + interval '45 minutes')
        AS sala_recommended_end,

    -- COCINA
    -- Entra ~3h antes del primer cliente
    (s.first_active_bucket - interval '180 minutes')
        AS cocina_recommended_start,

    -- Sale como máximo al mismo tiempo que el último cliente
    s.last_active_bucket
        AS cocina_recommended_end

FROM vw_service_occupancy_summary s
JOIN vw_service_theoretical_staffing t
  ON s.restaurant_slug   = t.restaurant_slug
 AND s.reservation_date  = t.reservation_date
 AND s.meal_shift        = t.meal_shift;

-- ========================================
-- VISTA: Clockings reales mapeados a servicios
-- ========================================
CREATE OR REPLACE VIEW vw_service_real_clockings AS
WITH clockings_mapped AS (
    SELECT
        b.cover_restaurant_slug AS restaurant_slug,
        c.employee_code,
        c.entry_ts,
        COALESCE(c.exit_ts_corrected, c.exit_ts_raw) AS exit_ts,
        c.category_name,
        c.worked_minutes,
        c.entry_ts::date AS service_date
    FROM clockings_clean c
    JOIN bridge_units_mapal_cover b
      ON b.mapal_business_unit_id = c.business_unit_id
     AND b.is_current = TRUE
    WHERE COALESCE(c.exit_ts_corrected, c.exit_ts_raw) IS NOT NULL
      AND c.worked_minutes > 0
)

SELECT
    restaurant_slug,
    employee_code,
    service_date,
    -- Inferir meal_shift por horario (Comida 6-18, Cena resto)
    CASE
        WHEN EXTRACT(HOUR FROM entry_ts) >= 6 
         AND EXTRACT(HOUR FROM entry_ts) < 18
            THEN 'Comida'
        ELSE 'Cena'
    END AS meal_shift,
    entry_ts,
    exit_ts,
    category_name,
    worked_minutes
FROM clockings_mapped;

CREATE OR REPLACE VIEW vw_service_clocking_time_breakdown AS
SELECT
    s.restaurant_slug,
    s.reservation_date,
    s.meal_shift,
    p.area,

    c.employee_code,
    c.entry_ts,
    c.exit_ts,

    -- Ventanas teóricas
    CASE
        WHEN p.area = 'SALA'   THEN s.sala_recommended_start
        WHEN p.area = 'COCINA' THEN s.cocina_recommended_start
    END AS service_start,

    CASE
        WHEN p.area = 'SALA'   THEN s.sala_recommended_end
        WHEN p.area = 'COCINA' THEN s.cocina_recommended_end
    END AS service_end,

    /* ==========================
       MINUTOS DENTRO SERVICIO
       ========================== */
    GREATEST(
        0,
        EXTRACT(EPOCH FROM (
            LEAST(c.exit_ts,
                CASE
                    WHEN p.area = 'SALA'   THEN s.sala_recommended_end
                    WHEN p.area = 'COCINA' THEN s.cocina_recommended_end
                END
            )
            -
            GREATEST(c.entry_ts,
                CASE
                    WHEN p.area = 'SALA'   THEN s.sala_recommended_start
                    WHEN p.area = 'COCINA' THEN s.cocina_recommended_start
                END
            )
        )) / 60
    )::INT AS minutes_inside_service,

    /* ==========================
       MINUTOS ANTES DEL SERVICIO
       ========================== */
    GREATEST(
        0,
        EXTRACT(EPOCH FROM (
            LEAST(
                CASE
                    WHEN p.area = 'SALA'   THEN s.sala_recommended_start
                    WHEN p.area = 'COCINA' THEN s.cocina_recommended_start
                END,
                c.exit_ts
            ) - c.entry_ts
        )) / 60
    )::INT AS minutes_before_service,

    /* ==========================
       MINUTOS DESPUÉS DEL SERVICIO
       ========================== */
    GREATEST(
        0,
        EXTRACT(EPOCH FROM (
            c.exit_ts -
            GREATEST(
                CASE
                    WHEN p.area = 'SALA'   THEN s.sala_recommended_end
                    WHEN p.area = 'COCINA' THEN s.cocina_recommended_end
                END,
                c.entry_ts
            )
        )) / 60
    )::INT AS minutes_after_service

FROM vw_service_staffing_stagger_recommendation s
JOIN vw_service_real_clockings c
  ON c.restaurant_slug = s.restaurant_slug
 AND c.service_date    = s.reservation_date
 AND c.meal_shift      = s.meal_shift
JOIN gold_staffing_category_area p
  ON c.category_name = p.category_name
WHERE c.worked_minutes > 0;

-- ========================================
-- VISTA: Resumen de horas por servicio (Operaciones)
-- ========================================
CREATE OR REPLACE VIEW vw_service_staffing_time_summary AS
WITH clocking_summary AS (
    SELECT
        restaurant_slug,
        reservation_date,
        meal_shift,
        area,
        
        -- Conteo de empleados
        COUNT(DISTINCT employee_code) AS employee_count,
        
        -- Minutos agregados
        SUM(minutes_inside_service)   AS minutes_inside_service,
        SUM(minutes_before_service)   AS minutes_before_service,
        SUM(minutes_after_service)    AS minutes_after_service,
        
        -- Total trabajado
        SUM(
            minutes_inside_service
          + minutes_before_service
          + minutes_after_service
        ) AS total_minutes_worked
        
    FROM vw_service_clocking_time_breakdown
    GROUP BY 1,2,3,4
)

SELECT
    cs.restaurant_slug,
    cs.reservation_date,
    cs.meal_shift,
    cs.area,
    
    -- REAL: Empleados y minutos
    cs.employee_count,
    cs.total_minutes_worked,
    cs.minutes_inside_service,
    cs.minutes_before_service,
    cs.minutes_after_service,
    
    -- TEÓRICO: Lo que debería ser
    CASE WHEN cs.area = 'SALA'   THEN t.sala_teorica
         WHEN cs.area = 'COCINA' THEN t.cocina_teorica
    END AS staffing_needed,
    
    -- COMPARATIVA
    ROUND(
        100.0 * cs.minutes_inside_service
        / NULLIF(cs.total_minutes_worked, 0),
        1
    ) AS pct_inside_service,
    
    ROUND(
        100.0 * cs.minutes_before_service
        / NULLIF(cs.total_minutes_worked, 0),
        1
    ) AS pct_before_service,
    
    ROUND(
        100.0 * cs.minutes_after_service
        / NULLIF(cs.total_minutes_worked, 0),
        1
    ) AS pct_after_service,
    
    -- Horas fuera del servicio (total)
    ROUND(
        100.0 * (cs.minutes_before_service + cs.minutes_after_service)
        / NULLIF(cs.total_minutes_worked, 0),
        1
    ) AS pct_outside_service,
    
    -- ANÁLISIS: ¿Sobre o bajo dotados?
    CASE
        WHEN cs.employee_count > CASE WHEN cs.area = 'SALA' THEN t.sala_teorica
                                      WHEN cs.area = 'COCINA' THEN t.cocina_teorica
                                 END
            THEN '⚠️ SOBRE DOTACIÓN'
        WHEN cs.employee_count < CASE WHEN cs.area = 'SALA' THEN t.sala_teorica
                                      WHEN cs.area = 'COCINA' THEN t.cocina_teorica
                                 END
            THEN '⚠️ BAJO DOTACIÓN'
        ELSE '✅ OK'
    END AS dotacion_status
    
FROM clocking_summary cs
JOIN vw_service_theoretical_staffing t
  ON cs.restaurant_slug  = t.restaurant_slug
 AND cs.reservation_date = t.reservation_date
 AND cs.meal_shift       = t.meal_shift;

-- ========================================
-- VISTA: Alertas operativas por servicio
-- ========================================
CREATE OR REPLACE VIEW vw_service_staffing_alerts AS
WITH alert_candidates AS (
    SELECT
        restaurant_slug,
        reservation_date,
        meal_shift,
        area,
        employee_count,
        staffing_needed,
        total_minutes_worked,
        minutes_before_service,
        minutes_after_service,
        pct_inside_service,
        pct_before_service,
        pct_after_service,
        dotacion_status,
        
        -- Ratio de eficiencia (minutos dentro / total)
        CASE
            WHEN pct_inside_service < 70 THEN 'BAJA_EFICIENCIA'
            ELSE NULL
        END AS efficiency_alert,
        
        -- Alertas por área
        CASE
            WHEN area = 'COCINA' AND minutes_before_service > 180 THEN 'COCINA_ENTRADA_EXCESIVA'
            WHEN area = 'COCINA' AND minutes_before_service < 60 THEN 'COCINA_ENTRA_TARDE'
            WHEN area = 'SALA' AND minutes_after_service > 120 THEN 'SALA_CIERRE_LENTO'
            WHEN area = 'SALA' AND minutes_after_service < 30 THEN 'SALA_CIERRE_RAPIDO'
            ELSE NULL
        END AS area_alert,
        
        -- Alertas por dotación
        CASE
            WHEN dotacion_status LIKE '%SOBRE%' THEN 'EXCESO_PERSONAL'
            WHEN dotacion_status LIKE '%BAJO%' THEN 'FALTA_PERSONAL'
            ELSE NULL
        END AS dotacion_alert
    
    FROM vw_service_staffing_time_summary
)

SELECT
    restaurant_slug,
    reservation_date,
    meal_shift,
    area,
    employee_count,
    staffing_needed,
    pct_inside_service,
    minutes_before_service,
    minutes_after_service,
    
    -- Alert priority (1=crítica, 2=advertencia, 3=info)
    CASE
        WHEN dotacion_alert IS NOT NULL THEN 1
        WHEN efficiency_alert IS NOT NULL THEN 2
        WHEN area_alert IS NOT NULL THEN 2
        ELSE 3
    END AS alert_priority,
    
    -- Mensaje consolidado
    COALESCE(
        dotacion_alert || ' | ',
        ''
    ) || COALESCE(
        efficiency_alert || ' | ',
        ''
    ) || COALESCE(
        area_alert,
        'OK'
    ) AS alert_message

FROM alert_candidates
WHERE dotacion_alert IS NOT NULL
   OR efficiency_alert IS NOT NULL
   OR area_alert IS NOT NULL;




