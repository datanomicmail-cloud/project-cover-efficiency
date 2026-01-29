from datetime import date, timedelta
from pathlib import Path
from src.db.connection import get_db_connection
from typing import Literal, Optional

SQL_PATH = Path(__file__).parents[1] / "logic" / "capacity.sql"
ROLLING_DAYS = 60

def load_gold_restaurant_capacity(
    mode: Literal["bootstrap", "rolling"],
    as_of_date: Optional[date] = None,
    period_start: Optional[date] = None,
    period_end: Optional[date] = None,
) -> int:
    """
    Calcula capacidad operativa REAL (P95) por restaurante.

    - bootstrap: periodo fijo (ej. sep-nov)
    - rolling: ventana móvil de N días
    """

    # --------------------------------------------------
    # Resolver periodo
    # --------------------------------------------------
    if mode == "bootstrap":
        if not period_start or not period_end:
            raise ValueError("Bootstrap requiere period_start y period_end")

    elif mode == "rolling":
        if not as_of_date:
            raise ValueError("Rolling requiere as_of_date")

        period_end = as_of_date - timedelta(days=1)
        period_start = period_end - timedelta(days=ROLLING_DAYS - 1)

    else:
        raise ValueError(f"Modo no soportado: {mode}")

    if not SQL_PATH.exists():
        raise FileNotFoundError(f"❌ SQL no encontrado: {SQL_PATH}")

    sql = SQL_PATH.read_text()

    conn = get_db_connection()

    try:
        with conn.cursor() as cur:
            cur.execute(
                sql,
                {
                    "period_start": period_start,
                    "period_end": period_end,
                },
            )

            processed = cur.rowcount

        conn.commit()

        print(
            f"[GOLD] Capacidad calculada "
            f"{period_start} → {period_end} "
            f"(mode={mode})"
        )

        return processed

    except Exception:
        conn.rollback()
        raise

    finally:
        conn.close()

