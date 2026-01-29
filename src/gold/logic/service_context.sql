INSERT INTO gold_service_context (
    restaurant_slug,
    service_date,
    meal_shift,

    total_people,
    num_reservations,
    avg_party_size,

    first_active_bucket,
    last_active_bucket,
    service_duration_min,

    peak_occupancy,
    peak_bucket,
    ramp_up_bucket,
    ramp_down_bucket,

    has_evento_grande,
    evento_bucket_count,
    evento_peak_people,

    work_mode,
    capacity_p95,
    capacity_utilization,

    has_valid_service_ts,
    has_duration_data,
    coverage_ratio,

    created_at
)
WITH reservations_base AS (
    SELECT
        r.restaurant_slug,
        r.reservation_date AS service_date,
        r.meal_shift,
        r.reservation_id,
        r.people,
        r.service_ts,
        r.duration_minutes
    FROM cover_reservations_clean r
    WHERE r.went_to_restaurant = TRUE
      AND r.meal_shift IS NOT NULL
      AND r.reservation_date >= %(start_date)s
      AND r.reservation_date <  %(end_date)s
),

reservations_agg AS (
    SELECT
        restaurant_slug,
        service_date,
        meal_shift,
        COALESCE(SUM(CASE WHEN people > 0 THEN people ELSE 0 END), 0)::INT AS total_people,
        COUNT(*)::INT AS num_reservations,
        ROUND(AVG(NULLIF(people, 0))::NUMERIC, 2) AS avg_party_size,

        -- Calidad de datos (si hay algún NULL en service_ts/duration en el servicio)
        (SUM(CASE WHEN service_ts IS NULL THEN 1 ELSE 0 END) = 0) AS has_valid_service_ts,
        (SUM(CASE WHEN duration_minutes IS NULL THEN 1 ELSE 0 END) = 0) AS has_duration_data
    FROM reservations_base
    GROUP BY 1,2,3
),

occ_summary AS (
    SELECT
        s.restaurant_slug,
        s.reservation_date AS service_date,
        s.meal_shift,
        s.first_active_bucket,
        s.last_active_bucket,
        s.peak_occupancy,
        s.ramp_up_bucket,
        s.ramp_down_bucket,
        s.peak_bucket
    FROM vw_service_occupancy_summary s
    WHERE s.reservation_date >= %(start_date)s
      AND s.reservation_date <  %(end_date)s
),

events AS (
    SELECT
        p.restaurant_slug,
        p.reservation_date AS service_date,
        p.meal_shift,
        TRUE AS has_evento_grande,
        COUNT(*)::INT AS evento_bucket_count,
        MAX(p.people_inflow)::INT AS evento_peak_people
    FROM vw_restaurant_service_peak_classification p
    WHERE p.reservation_date >= %(start_date)s
      AND p.reservation_date <  %(end_date)s
      AND p.peak_type = 'EVENTO_GRANDE'
    GROUP BY 1,2,3
),

work_modes AS (
    SELECT
        w.restaurant_slug,
        w.reservation_date AS service_date,
        w.meal_shift,
        w.work_mode
    FROM vw_restaurant_service_work_modes w
    WHERE w.reservation_date >= %(start_date)s
      AND w.reservation_date <  %(end_date)s
),

occ_counts AS (
    SELECT
        o.restaurant_slug,
        o.reservation_date AS service_date,
        o.meal_shift,
        COUNT(*)::INT AS buckets_with_data
    FROM vw_service_bucket_occupancy o
    WHERE o.reservation_date >= %(start_date)s
      AND o.reservation_date <  %(end_date)s
    GROUP BY 1,2,3
),

final_base AS (
    SELECT
        ra.restaurant_slug,
        ra.service_date,
        ra.meal_shift,

        ra.total_people,
        ra.num_reservations,
        ra.avg_party_size,

        os.first_active_bucket,
        os.last_active_bucket,
        CASE
            WHEN os.first_active_bucket IS NOT NULL
             AND os.last_active_bucket  IS NOT NULL
            THEN (EXTRACT(EPOCH FROM (os.last_active_bucket - os.first_active_bucket)) / 60)::INT
            ELSE NULL
        END AS service_duration_min,

        os.peak_occupancy,
        os.peak_bucket,
        os.ramp_up_bucket,
        os.ramp_down_bucket,

        COALESCE(e.has_evento_grande, FALSE) AS has_evento_grande,
        COALESCE(e.evento_bucket_count, 0)   AS evento_bucket_count,
        e.evento_peak_people,

        wm.work_mode,

        ra.has_valid_service_ts,
        ra.has_duration_data,

        oc.buckets_with_data,

        -- Expected buckets (para coverage_ratio)
        CASE
            WHEN os.first_active_bucket IS NOT NULL
             AND os.last_active_bucket  IS NOT NULL
            THEN (
                SELECT COUNT(*)::INT
                FROM generate_series(os.first_active_bucket, os.last_active_bucket, interval '15 minutes')
            )
            ELSE NULL
        END AS expected_buckets

    FROM reservations_agg ra
    LEFT JOIN occ_summary os
      ON os.restaurant_slug = ra.restaurant_slug
     AND os.service_date    = ra.service_date
     AND os.meal_shift      = ra.meal_shift

    LEFT JOIN events e
      ON e.restaurant_slug = ra.restaurant_slug
     AND e.service_date    = ra.service_date
     AND e.meal_shift      = ra.meal_shift

    LEFT JOIN work_modes wm
      ON wm.restaurant_slug = ra.restaurant_slug
     AND wm.service_date    = ra.service_date
     AND wm.meal_shift      = ra.meal_shift

    LEFT JOIN occ_counts oc
      ON oc.restaurant_slug = ra.restaurant_slug
     AND oc.service_date    = ra.service_date
     AND oc.meal_shift      = ra.meal_shift
),

final_with_capacity AS (
    SELECT
        fb.*,

        cap.capacity_p95,

        CASE
            WHEN cap.capacity_p95 IS NOT NULL
             AND cap.capacity_p95 > 0
            THEN ROUND(100.0 * fb.total_people / cap.capacity_p95, 2)
            ELSE NULL
        END AS capacity_utilization

    FROM final_base fb

    LEFT JOIN LATERAL (
        SELECT c.capacity_p95
        FROM gold_restaurant_capacity c
        WHERE c.restaurant_slug = fb.restaurant_slug
          AND fb.service_date BETWEEN c.period_start AND c.period_end
        ORDER BY c.period_end DESC
        LIMIT 1
    ) cap ON TRUE
)

SELECT
    restaurant_slug,
    service_date,
    meal_shift,

    total_people,
    num_reservations,
    avg_party_size,

    first_active_bucket,
    last_active_bucket,
    service_duration_min,

    peak_occupancy,
    peak_bucket,
    ramp_up_bucket,
    ramp_down_bucket,

    has_evento_grande,
    evento_bucket_count,
    evento_peak_people,

    work_mode,
    capacity_p95,
    capacity_utilization,

    has_valid_service_ts,
    has_duration_data,

    CASE
        WHEN expected_buckets IS NOT NULL
         AND expected_buckets > 0
        THEN ROUND(100.0 * COALESCE(buckets_with_data, 0) / expected_buckets, 2)
        ELSE NULL
    END AS coverage_ratio,

    now() AS created_at

FROM final_with_capacity

ON CONFLICT (restaurant_slug, service_date, meal_shift)
DO UPDATE SET
    total_people         = EXCLUDED.total_people,
    num_reservations     = EXCLUDED.num_reservations,
    avg_party_size       = EXCLUDED.avg_party_size,

    first_active_bucket  = EXCLUDED.first_active_bucket,
    last_active_bucket   = EXCLUDED.last_active_bucket,
    service_duration_min = EXCLUDED.service_duration_min,

    peak_occupancy       = EXCLUDED.peak_occupancy,
    peak_bucket          = EXCLUDED.peak_bucket,
    ramp_up_bucket       = EXCLUDED.ramp_up_bucket,
    ramp_down_bucket     = EXCLUDED.ramp_down_bucket,

    has_evento_grande    = EXCLUDED.has_evento_grande,
    evento_bucket_count  = EXCLUDED.evento_bucket_count,
    evento_peak_people   = EXCLUDED.evento_peak_people,

    work_mode            = EXCLUDED.work_mode,
    capacity_p95         = EXCLUDED.capacity_p95,
    capacity_utilization = EXCLUDED.capacity_utilization,

    has_valid_service_ts = EXCLUDED.has_valid_service_ts,
    has_duration_data    = EXCLUDED.has_duration_data,
    coverage_ratio       = EXCLUDED.coverage_ratio,

    created_at           = now();
