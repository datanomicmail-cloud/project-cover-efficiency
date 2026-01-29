INSERT INTO gold_restaurant_capacity (
    restaurant_slug,
    period_start,
    period_end,

    capacity_p95,
    capacity_p75,
    capacity_median,
    max_observed_peak,

    avg_peak_occupancy,
    stddev_peak,

    services_observed,
    days_observed,

    has_enough_data,
    notes,
    calculated_at
)
WITH valid_services AS (
    SELECT
        restaurant_slug,
        service_date,
        peak_occupancy
    FROM gold_service_context
    WHERE service_date BETWEEN %(period_start)s AND %(period_end)s
      AND has_valid_service_ts = TRUE
      AND has_duration_data    = TRUE
      AND coverage_ratio       >= 90
      AND has_evento_grande    = FALSE
      AND peak_occupancy IS NOT NULL
),
stats AS (
    SELECT
        restaurant_slug,

        COUNT(*)                         AS services_observed,
        COUNT(DISTINCT service_date)     AS days_observed,

        PERCENTILE_CONT(0.50)
            WITHIN GROUP (ORDER BY peak_occupancy)::INT AS capacity_median,

        PERCENTILE_CONT(0.75)
            WITHIN GROUP (ORDER BY peak_occupancy)::INT AS capacity_p75,

        PERCENTILE_CONT(0.95)
            WITHIN GROUP (ORDER BY peak_occupancy)::INT AS capacity_p95,

        MAX(peak_occupancy)              AS max_observed_peak,
        AVG(peak_occupancy)::NUMERIC(6,2)    AS avg_peak_occupancy,
        STDDEV_POP(peak_occupancy)::NUMERIC(6,2) AS stddev_peak

    FROM valid_services
    GROUP BY restaurant_slug
)
SELECT
    restaurant_slug,
    %(period_start)s AS period_start,
    %(period_end)s   AS period_end,

    capacity_p95,
    capacity_p75,
    capacity_median,
    max_observed_peak,

    avg_peak_occupancy,
    stddev_peak,

    services_observed,
    days_observed,

    (services_observed >= 30) AS has_enough_data,
    CASE
        WHEN services_observed < 30
            THEN 'INSUFFICIENT_SERVICES'
        ELSE NULL
    END AS notes,

    now() AS calculated_at
FROM stats
ON CONFLICT (restaurant_slug, period_start, period_end)
DO UPDATE SET
    capacity_p95       = EXCLUDED.capacity_p95,
    capacity_p75       = EXCLUDED.capacity_p75,
    capacity_median    = EXCLUDED.capacity_median,
    max_observed_peak  = EXCLUDED.max_observed_peak,
    avg_peak_occupancy = EXCLUDED.avg_peak_occupancy,
    stddev_peak        = EXCLUDED.stddev_peak,
    services_observed  = EXCLUDED.services_observed,
    days_observed      = EXCLUDED.days_observed,
    has_enough_data    = EXCLUDED.has_enough_data,
    notes              = EXCLUDED.notes,
    calculated_at      = now();
