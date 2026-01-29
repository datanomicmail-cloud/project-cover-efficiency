import json
from typing import List, Dict
from src.db.connection import get_db_connection


def load_raw_cover_reservations(
    reservations: List[Dict],
    restaurant_slug: str,
) -> int:
    """
    Loader RAW de reservas Cover.

    - Idempotente por reservation_id
    - Guarda payload completo en JSONB
    - No aplica lógica de negocio
    """

    if not reservations:
        print("ℹ️ No hay reservas para insertar")
        return 0

    query = """
        INSERT INTO raw_cover_reservations (
            reservation_id,
            restaurant_slug,
            reservation_date,
            payload
        )
        VALUES (%s, %s, %s, %s)
        ON CONFLICT (reservation_id)
        DO UPDATE SET
            payload = EXCLUDED.payload
    """

    conn = get_db_connection()
    cur = conn.cursor()

    inserted = 0

    for r in reservations:
        reservation_id = r.get("id_reserv") or r.get("token")
        reservation_date = r.get("date")

        if not reservation_id or not reservation_date:
            continue

        cur.execute(
            query,
            (
                reservation_id,
                restaurant_slug,
                reservation_date,
                json.dumps(r),
            )
        )
        inserted += cur.rowcount

    conn.commit()
    cur.close()
    conn.close()

    print(f"💾 RAW Cover reservations insertadas/actualizadas: {inserted}")
    return inserted
