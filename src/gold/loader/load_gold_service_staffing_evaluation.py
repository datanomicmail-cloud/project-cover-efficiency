from datetime import date
from pathlib import Path

from src.db.connection import get_db_connection

SQL_PATH = Path(__file__).parents[1] / "logic" / "service_staffing_evaluation.sql"


def load_gold_service_staffing_evaluation(start_date: date, end_date: date) -> int:
    print(f"💎 Cargando gold_service_staffing_evaluation {start_date} → {end_date}")

    if not SQL_PATH.exists():
        raise FileNotFoundError(f"❌ SQL no encontrado: {SQL_PATH}")

    sql = SQL_PATH.read_text(encoding="utf-8")

    conn = get_db_connection()
    try:
        with conn.cursor() as cur:
            cur.execute(sql, {"start_date": start_date, "end_date": end_date})
            processed = cur.rowcount

        conn.commit()
        print(f"✅ Filas procesadas: {processed}")
        return processed

    except Exception:
        conn.rollback()
        raise

    finally:
        conn.close()
