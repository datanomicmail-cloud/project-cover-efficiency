from datetime import date, timedelta
from typing import Literal, Optional

from src.db.connection import get_db_connection


# ============================================================
# Helpers de período
# ============================================================

def get_last_closed_quarter(today: date) -> tuple[date, date]:
    current_quarter_start_month = ((today.month - 1) // 3) * 3 + 1
    current_quarter_start = date(today.year, current_quarter_start_month, 1)
    last_quarter_end = current_quarter_start - timedelta(days=1)
    last_quarter_start_month = ((last_quarter_end.month - 1) // 3) * 3 + 1
    last_quarter_start = date(last_quarter_end.year, last_quarter_start_month, 1)
    return last_quarter_start, last_quarter_end


# ============================================================
# SQL
# ============================================================

GOLD_SERVICE_WORK_MODES_SQL = """
INSERT INTO gold_restaurant_service_work_modes (
    restaurant_slug,
    meal_shift,
    period_start,
    period_end,
    p25_people,
    p50_people,
    p75_people,
    p90_people,
    services_observed
)
WITH service_daily AS (
    SELECT
        restaurant_slug,
        meal_shift,
        reservation_date,
        SUM(people) AS total_people
    FROM cover_reservations_clean
    WHERE went_to_restaurant = TRUE
      AND meal_shift IS NOT NULL
      AND reservation_date BETWEEN %(period_start)s AND %(period_end)s
    GROUP BY restaurant_slug, meal_shift, reservation_date
),
valid_services AS (
    SELECT *
    FROM service_daily
    WHERE total_people > 0
)
SELECT
    restaurant_slug,
    meal_shift,
    %(period_start)s AS period_start,
    %(period_end)s   AS period_end,

    PERCENTILE_CONT(0.25) WITHIN GROUP (ORDER BY total_people)::INTEGER AS p25_people,
    PERCENTILE_CONT(0.50) WITHIN GROUP (ORDER BY total_people)::INTEGER AS p50_people,
    PERCENTILE_CONT(0.75) WITHIN GROUP (ORDER BY total_people)::INTEGER AS p75_people,
    PERCENTILE_CONT(0.90) WITHIN GROUP (ORDER BY total_people)::INTEGER AS p90_people,

    COUNT(*) AS services_observed
FROM valid_services
GROUP BY restaurant_slug, meal_shift
ON CONFLICT (restaurant_slug, meal_shift, period_start, period_end)
DO UPDATE SET
    p25_people        = EXCLUDED.p25_people,
    p50_people        = EXCLUDED.p50_people,
    p75_people        = EXCLUDED.p75_people,
    p90_people        = EXCLUDED.p90_people,
    services_observed = EXCLUDED.services_observed,
    calculated_at     = now();
"""


# ============================================================
# Loader
# ============================================================

def load_gold_restaurant_service_work_modes(
    mode: Literal["manual", "quarterly"],
    period_start: Optional[date] = None,
    period_end: Optional[date] = None,
) -> None:

    if mode == "manual":
        if not period_start or not period_end:
            raise ValueError("Modo 'manual' requiere period_start y period_end")
    elif mode == "quarterly":
        period_start, period_end = get_last_closed_quarter(date.today())
    else:
        raise ValueError(f"Modo no soportado: {mode}")

    conn = get_db_connection()
    try:
        with conn.cursor() as cur:
            cur.execute(
                GOLD_SERVICE_WORK_MODES_SQL,
                {"period_start": period_start, "period_end": period_end},
            )
        conn.commit()
        print(
            f"[GOLD] Service work modes calculados "
            f"para {period_start} → {period_end}"
        )
    except Exception:
        conn.rollback()
        raise
    finally:
        conn.close()
