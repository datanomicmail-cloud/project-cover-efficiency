import json
from typing import List, Dict
from src.db.connection import get_db_connection


def load_raw_cover_restaurants(restaurants: List[Dict]) -> int:
    """
    Inserta o actualiza el catálogo de restaurantes de Cover (RAW).

    - 1 fila por restaurant_slug
    - Payload completo en JSONB
    - Idempotente por restaurant_slug
    """

    query = """
        INSERT INTO raw_cover_restaurants (
            restaurant_slug,
            name,
            city,
            country,
            timezone,
            perm,
            payload,
            extracted_at
        )
        VALUES (%s, %s, %s, %s, %s, %s, %s, now())
        ON CONFLICT (restaurant_slug)
        DO UPDATE SET
            name = EXCLUDED.name,
            city = EXCLUDED.city,
            country = EXCLUDED.country,
            timezone = EXCLUDED.timezone,
            perm = EXCLUDED.perm,
            payload = EXCLUDED.payload,
            extracted_at = now()
    """

    conn = get_db_connection()
    cur = conn.cursor()

    for r in restaurants:
        cur.execute(
            query,
            (
                r.get("restaurant"),      # slug
                r.get("name"),
                r.get("city"),
                r.get("country"),
                r.get("timezone"),
                r.get("perm"),
                json.dumps(r),
            )
        )

    conn.commit()
    cur.close()
    conn.close()

    print(f"💾 RAW Cover restaurants insertados/actualizados: {len(restaurants)}")
    return len(restaurants)

