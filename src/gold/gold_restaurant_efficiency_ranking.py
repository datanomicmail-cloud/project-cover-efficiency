from datetime import date, timedelta
from typing import Literal, Optional

from src.db.connection import get_db_connection

def load_gold_restaurant_efficiency_ranking(
    start_date: date,
    end_date: date,
) -> int:
    """
    Recalcula ranking diario completo de eficiencia.
    """

    print(
        f"🟡 Cargando gold_service_efficiency_metrics "
        f"desde {start_date} hasta {end_date}"
    )

    conn = get_db_connection()
    cur = conn.cursor()

    cur.execute("TRUNCATE TABLE gold_restaurant_efficiency_ranking;")

    sql = """
        INSERT INTO gold_restaurant_efficiency_ranking (
            restaurant_slug,
            reservation_date,
            meal_shift,

            daily_rank,
            daily_avg_score,

            score_change,
            previous_day_score,
            created_at
        )
        SELECT
            r.restaurant_slug,
            r.reservation_date,
            r.meal_shift,

            r.daily_rank,
            r.daily_avg_score,

            r.score_change,
            r.previous_day_score,
            now()
        FROM vw_gold_restaurant_efficiency_ranking r
        WHERE r.reservation_date >= %(start_date)s
          AND r.reservation_date <  %(end_date)s
    """

    cur.execute(sql, {
        "start_date": start_date,
        "end_date": end_date,
    })

    processed = cur.rowcount
    conn.commit()
    cur.close()
    conn.close()

    print(f"✅ Ranking recalculado: {processed} filas")
    return processed
