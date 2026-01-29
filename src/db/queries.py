from typing import List
from src.db.connection import get_db_connection


def get_employee_codes_from_raw() -> List[str]:
    """
    Devuelve la lista de employee_code únicos
    presentes en raw_shifts_planned y raw_clockings.
    """

    query = """
        SELECT DISTINCT employee_code
        FROM raw_shifts_planned
        WHERE employee_code IS NOT NULL

        UNION

        SELECT DISTINCT employee_code
        FROM raw_clockings
        WHERE employee_code IS NOT NULL
    """

    conn = get_db_connection()
    cur = conn.cursor()

    cur.execute(query)
    rows = cur.fetchall()

    cur.close()
    conn.close()

    # rows = [(code1,), (code2,), ...]
    employee_codes = [r[0] for r in rows]

    print(f"👥 Employee codes detectados: {len(employee_codes)}")

    return employee_codes

def get_cover_restaurant_slugs() -> List[str]:
    """
    Devuelve la lista de restaurant_slug disponibles en RAW Cover.
    """

    conn = get_db_connection()
    cur = conn.cursor()

    cur.execute(
        """
        SELECT restaurant_slug
        FROM raw_cover_restaurants
        ORDER BY restaurant_slug
        """
    )

    rows = cur.fetchall()

    cur.close()
    conn.close()

    return [r[0] for r in rows]