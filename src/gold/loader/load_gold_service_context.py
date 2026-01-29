from datetime import date
from pathlib import Path

from src.db.connection import get_db_connection


# Ruta al SQL de lógica de negocio
SQL_PATH = Path(__file__).parents[1] / "logic" / "service_context.sql"


def load_gold_service_context(
    start_date: date,
    end_date: date,
) -> int:
    """
    Carga la tabla gold_service_context.

    Características:
    - Basado en SQL externo (lógica desacoplada)
    - Carga por rango de fechas
    - Idempotente (UPSERT por PK)
    - Preparado para backfill y ejecución diaria
    """

    print(
        f"💎 Cargando gold_service_context "
        f"desde {start_date} hasta {end_date}"
    )

    if not SQL_PATH.exists():
        raise FileNotFoundError(f"❌ SQL no encontrado: {SQL_PATH}")

    sql = SQL_PATH.read_text()

    conn = get_db_connection()
    cur = conn.cursor()

    cur.execute(
        sql,
        {
            "start_date": start_date,
            "end_date": end_date,
        }
    )

    processed = cur.rowcount

    conn.commit()
    cur.close()
    conn.close()

    print(f"✅ Servicios procesados: {processed}")

    return processed
