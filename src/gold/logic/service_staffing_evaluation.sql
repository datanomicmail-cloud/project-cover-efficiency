INSERT INTO gold_service_staffing_evaluation (
    restaurant_slug,
    service_date,
    meal_shift,
    area,

    total_people,
    peak_occupancy,
    peak_bucket,
    work_mode,
    has_evento_grande,

    expected_start,
    expected_end,

    real_first_in,
    real_last_out,

    employee_count,
    minutes_inside_window,
    minutes_before_window,
    minutes_after_window,
    total_minutes_worked,

    entry_status,
    exit_status,

    minutes_early,
    minutes_late,
    minutes_extra_outside,

    has_clockings,
    is_exception_service,
    exception_reason,

    calculated_at
)
WITH svc AS (
    SELECT
        restaurant_slug,
        service_date,
        meal_shift,
        total_people,
        peak_occupancy,
        peak_bucket,
        work_mode,
        has_evento_grande
    FROM gold_service_context
    WHERE service_date >= %(start_date)s
      AND service_date <  %(end_date)s
),
expected AS (
    -- Ventanas esperadas por área (las que ya definiste)
    SELECT
        restaurant_slug,
        reservation_date AS service_date,
        meal_shift,
        'SALA'::TEXT AS area,
        sala_recommended_start AS expected_start,
        sala_recommended_end   AS expected_end
    FROM vw_service_staffing_stagger_recommendation
    WHERE reservation_date >= %(start_date)s
      AND reservation_date <  %(end_date)s

    UNION ALL

    SELECT
        restaurant_slug,
        reservation_date AS service_date,
        meal_shift,
        'COCINA'::TEXT AS area,
        cocina_recommended_start AS expected_start,
        cocina_recommended_end   AS expected_end
    FROM vw_service_staffing_stagger_recommendation
    WHERE reservation_date >= %(start_date)s
      AND reservation_date <  %(end_date)s
),
real_summary AS (
    -- Resumen real por servicio y área
    SELECT
        restaurant_slug,
        reservation_date AS service_date,
        meal_shift,
        area,

        employee_count,
        total_minutes_worked,
        minutes_inside_service  AS minutes_inside_window,
        minutes_before_service  AS minutes_before_window,
        minutes_after_service   AS minutes_after_window
    FROM vw_service_staffing_time_summary
    WHERE reservation_date >= %(start_date)s
      AND reservation_date <  %(end_date)s
),
real_windows AS (
    -- Ventanas reales (first_in / last_out) por servicio y área
    SELECT
        restaurant_slug,
        service_date,
        meal_shift,
        area,
        MIN(bucket_15m) AS real_first_in,
        MAX(bucket_15m) AS real_last_out
    FROM vw_service_real_presence_15m
    WHERE service_date >= %(start_date)s
      AND service_date <  %(end_date)s
    GROUP BY 1,2,3,4
),
base AS (
    SELECT
        s.restaurant_slug,
        s.service_date,
        s.meal_shift,
        e.area,

        s.total_people,
        s.peak_occupancy,
        s.peak_bucket,
        s.work_mode,
        s.has_evento_grande,

        e.expected_start,
        e.expected_end,

        rw.real_first_in,
        rw.real_last_out,

        rs.employee_count,
        rs.minutes_inside_window,
        rs.minutes_before_window,
        rs.minutes_after_window,
        rs.total_minutes_worked,

        (rw.real_first_in IS NOT NULL AND rw.real_last_out IS NOT NULL) AS has_clockings
    FROM svc s
    JOIN expected e
      ON e.restaurant_slug = s.restaurant_slug
     AND e.service_date    = s.service_date
     AND e.meal_shift      = s.meal_shift
    LEFT JOIN real_summary rs
      ON rs.restaurant_slug = s.restaurant_slug
     AND rs.service_date    = s.service_date
     AND rs.meal_shift      = s.meal_shift
     AND rs.area            = e.area
    LEFT JOIN real_windows rw
      ON rw.restaurant_slug = s.restaurant_slug
     AND rw.service_date    = s.service_date
     AND rw.meal_shift      = s.meal_shift
     AND rw.area            = e.area
),
calc AS (
    SELECT
        b.*,

        -- Early: llegó antes de expected_start
        GREATEST(0, EXTRACT(EPOCH FROM (b.expected_start - b.real_first_in)) / 60)::INT AS minutes_early,

        -- Late: se fue después de expected_end
        GREATEST(0, EXTRACT(EPOCH FROM (b.real_last_out - b.expected_end)) / 60)::INT AS minutes_late

    FROM base b
)
SELECT
    restaurant_slug,
    service_date,
    meal_shift,
    area,

    total_people,
    peak_occupancy,
    peak_bucket,
    work_mode,
    has_evento_grande,

    expected_start,
    expected_end,

    real_first_in,
    real_last_out,

    employee_count,
    minutes_inside_window,
    minutes_before_window,
    minutes_after_window,
    total_minutes_worked,

    /* ==========================
       REGLAS SEMÁNTICAS BASE (Word se enchufa aquí)
       ========================== */

    CASE
        WHEN has_clockings = FALSE THEN 'NO_DATA'
        -- tolerancia de entrada: 15 min (ajustable)
        WHEN minutes_early <= 15 THEN 'OK'
        ELSE 'EARLY'
    END AS entry_status,

    CASE
        WHEN has_clockings = FALSE THEN 'NO_DATA'
        -- tolerancia de salida: 15 min (ajustable)
        WHEN minutes_late <= 15 THEN 'OK'
        ELSE 'LATE'
    END AS exit_status,

    minutes_early,
    minutes_late,
    (minutes_early + minutes_late) AS minutes_extra_outside,

    has_clockings,

    -- Excepción: evento grande (NO se excluye; se marca)
    CASE
        WHEN has_evento_grande THEN TRUE
        ELSE FALSE
    END AS is_exception_service,

    CASE
        WHEN has_evento_grande THEN 'EVENTO_GRANDE'
        ELSE NULL
    END AS exception_reason,

    now() AS calculated_at
FROM calc
ON CONFLICT (restaurant_slug, service_date, meal_shift, area)
DO UPDATE SET
    total_people          = EXCLUDED.total_people,
    peak_occupancy        = EXCLUDED.peak_occupancy,
    peak_bucket           = EXCLUDED.peak_bucket,
    work_mode             = EXCLUDED.work_mode,
    has_evento_grande     = EXCLUDED.has_evento_grande,

    expected_start        = EXCLUDED.expected_start,
    expected_end          = EXCLUDED.expected_end,

    real_first_in         = EXCLUDED.real_first_in,
    real_last_out         = EXCLUDED.real_last_out,

    employee_count        = EXCLUDED.employee_count,
    minutes_inside_window = EXCLUDED.minutes_inside_window,
    minutes_before_window = EXCLUDED.minutes_before_window,
    minutes_after_window  = EXCLUDED.minutes_after_window,
    total_minutes_worked  = EXCLUDED.total_minutes_worked,

    entry_status          = EXCLUDED.entry_status,
    exit_status           = EXCLUDED.exit_status,

    minutes_early         = EXCLUDED.minutes_early,
    minutes_late          = EXCLUDED.minutes_late,
    minutes_extra_outside = EXCLUDED.minutes_extra_outside,

    has_clockings         = EXCLUDED.has_clockings,
    is_exception_service  = EXCLUDED.is_exception_service,
    exception_reason      = EXCLUDED.exception_reason,

    calculated_at         = now();
