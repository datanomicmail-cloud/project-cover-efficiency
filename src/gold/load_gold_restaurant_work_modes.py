from datetime import date, timedelta
from typing import Literal, Optional

from src.db.connection import get_db_connection


# ============================================================
# Helpers de período
# ============================================================

def get_last_closed_quarter(today: date) -> tuple[date, date]:
    """
    Devuelve el inicio y fin del último trimestre COMPLETO cerrado.

    Ejemplos:
    - today = 2026-02-15 -> Q4 2025 (2025-10-01, 2025-12-31)
    - today = 2026-04-02 -> Q1 2026 (2026-01-01, 2026-03-31)
    """
    current_quarter_start_month = ((today.month - 1) // 3) * 3 + 1
    current_quarter_start = date(today.year, current_quarter_start_month, 1)

    last_quarter_end = current_quarter_start - timedelta(days=1)

    last_quarter_start_month = ((last_quarter_end.month - 1) // 3) * 3 + 1
    last_quarter_start = date(last_quarter_end.year, last_quarter_start_month, 1)

    return last_quarter_start, last_quarter_end


# ============================================================
# SQL GOLD · Umbrales percentiles para modos de trabajo
# ============================================================

GOLD_WORK_MODES_SQL = """
INSERT INTO gold_restaurant_work_modes (
    restaurant_slug,
    period_start,
    period_end,
    p25_people,
    p50_people,
    p75_people,
    p90_people
)
WITH daily_people AS (
    SELECT
        restaurant_slug,
        reservation_date,
        SUM(people) AS total_people
    FROM cover_reservations_clean
    WHERE went_to_restaurant = TRUE
      AND reservation_date BETWEEN %(period_start)s AND %(period_end)s
    GROUP BY restaurant_slug, reservation_date
),
valid_days AS (
    SELECT *
    FROM daily_people
    WHERE total_people > 0
)
SELECT
    restaurant_slug,
    %(period_start)s AS period_start,
    %(period_end)s   AS period_end,

    PERCENTILE_CONT(0.25) WITHIN GROUP (ORDER BY total_people)::INTEGER AS p25_people,
    PERCENTILE_CONT(0.50) WITHIN GROUP (ORDER BY total_people)::INTEGER AS p50_people,
    PERCENTILE_CONT(0.75) WITHIN GROUP (ORDER BY total_people)::INTEGER AS p75_people,
    PERCENTILE_CONT(0.90) WITHIN GROUP (ORDER BY total_people)::INTEGER AS p90_people

FROM valid_days
GROUP BY restaurant_slug
ON CONFLICT (restaurant_slug, period_start, period_end)
DO UPDATE SET
    p25_people    = EXCLUDED.p25_people,
    p50_people    = EXCLUDED.p50_people,
    p75_people    = EXCLUDED.p75_people,
    p90_people    = EXCLUDED.p90_people,
    calculated_at = now();
"""


# ============================================================
# Loader GOLD
# ============================================================

def load_gold_restaurant_work_modes(
    mode: Literal["manual", "quarterly"],
    period_start: Optional[date] = None,
    period_end: Optional[date] = None,
) -> None:
    """
    Calcula e inserta en GOLD los umbrales percentiles para modos de trabajo.

    Modos:
    - manual: requiere period_start y period_end (bootstrap histórico / recalcular)
    - quarterly: calcula automáticamente el último trimestre COMPLETO cerrado (producción)
    """

    # 1) Resolver período
    if mode == "manual":
        if not period_start or not period_end:
            raise ValueError("Modo 'manual' requiere period_start y period_end")
    elif mode == "quarterly":
        period_start, period_end = get_last_closed_quarter(date.today())
    else:
        raise ValueError(f"Modo no soportado: {mode}")

    # 2) Ejecutar cálculo GOLD
    conn = get_db_connection()
    try:
        with conn.cursor() as cur:
            cur.execute(
                GOLD_WORK_MODES_SQL,
                {"period_start": period_start, "period_end": period_end},
            )
        conn.commit()
        print(
            f"[GOLD] Work modes calculados correctamente "
            f"para el periodo {period_start} → {period_end}"
        )
    except Exception:
        conn.rollback()
        raise
    finally:
        conn.close()
