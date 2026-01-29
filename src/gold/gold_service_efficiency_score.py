from datetime import date, timedelta
from typing import Literal, Optional

from src.db.connection import get_db_connection

def load_gold_service_efficiency_score(
    start_date: date,
    end_date: date,
) -> int:
    """
    Calcula score de eficiencia (0-100) por restaurante / día / turno.
    """

    print(
        f"🟡 Cargando gold_service_efficiency_score "
        f"desde {start_date} hasta {end_date}"
    )

    conn = get_db_connection()
    cur = conn.cursor()

    sql = """
        INSERT INTO gold_service_efficiency_score (
            restaurant_slug,
            reservation_date,
            meal_shift,

            efficiency_score,
            performance_level,

            efficiency_penalty,
            dotacion_penalty,
            imbalance_penalty,
            balance_bonus,
            created_at
        )
        SELECT
            s.restaurant_slug,
            s.reservation_date,
            s.meal_shift,

            s.efficiency_score,
            s.performance_level,

            s.efficiency_penalty,
            s.dotacion_penalty,
            s.imbalance_penalty,
            s.balance_bonus,
            now()
        FROM vw_gold_service_efficiency_score s
        WHERE s.reservation_date >= %(start_date)s
          AND s.reservation_date <  %(end_date)s

        ON CONFLICT (
            restaurant_slug,
            reservation_date,
            meal_shift
        )
        DO UPDATE SET
            efficiency_score   = EXCLUDED.efficiency_score,
            performance_level  = EXCLUDED.performance_level,
            efficiency_penalty = EXCLUDED.efficiency_penalty,
            dotacion_penalty   = EXCLUDED.dotacion_penalty,
            imbalance_penalty  = EXCLUDED.imbalance_penalty,
            balance_bonus      = EXCLUDED.balance_bonus,
            created_at         = now();
    """

    cur.execute(sql, {
        "start_date": start_date,
        "end_date": end_date,
    })

    processed = cur.rowcount
    conn.commit()
    cur.close()
    conn.close()

    print(f"✅ Scores procesados: {processed}")
    return processed
