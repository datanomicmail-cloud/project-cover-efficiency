from __future__ import annotations

from typing import Dict

from src.db.connection import get_db_connection


# --------------------------------------------------
# CLASIFICACIÓN DE NEGOCIO (FUENTE DE VERDAD)
# --------------------------------------------------
MAPAL_UNIT_CLASSIFICATION: Dict[int, str] = {
    14: "RESTAURANT",
    37: "RESTAURANT",
    31: "RESTAURANT",
    64: "RESTAURANT",
    35: "RESTAURANT",
    4: "RESTAURANT",
    57: "RESTAURANT",
    11: "RESTAURANT",
    66: "RESTAURANT",
    72: "RESTAURANT",
    43: "RESTAURANT",
    38: "RESTAURANT",
    48: "RESTAURANT",
    17: "RESTAURANT",
    29: "RESTAURANT",
    15: "RESTAURANT",
    22: "RESTAURANT",
    36: "RESTAURANT",
    13: "RESTAURANT",
    7: "RESTAURANT",
    50: "RESTAURANT",
    2: "RESTAURANT",
    32: "RESTAURANT",
    59: "RESTAURANT",
    33: "RESTAURANT",
    34: "RESTAURANT",
    44: "RESTAURANT",
    9: "RESTAURANT",
    53: "RESTAURANT",
    62: "RESTAURANT",
    5: "RESTAURANT",
    63: "RESTAURANT",
    30: "RESTAURANT",
    51: "RESTAURANT",
    55: "RESTAURANT",
    18: "RESTAURANT",
    67: "RESTAURANT",
    25: "FACTORY",     # 👈 Sa cuina
    58: "RESTAURANT",
    42: "RESTAURANT",
    39: "RESTAURANT",
    16: "RESTAURANT",
    69: "RESTAURANT",
    8: "RESTAURANT",
    20: "RESTAURANT",
    70: "RESTAURANT",
    12: "RESTAURANT",
    73: "RESTAURANT",
    27: "RESTAURANT",
    1: "RESTAURANT",
    19: "RESTAURANT",
    56: "RESTAURANT",
    49: "RESTAURANT",
    71: "RESTAURANT",
    46: "RESTAURANT",
    6: "RESTAURANT",
}


def load_mapal_business_units_clean() -> int:
    """
    Construye la dimensión mapal_business_units_clean.

    Fuente:
    - raw_shifts_planned (centros realmente usados)

    Clasificación:
    - Basada en conocimiento de negocio explícito
    """

    conn = get_db_connection()
    cur = conn.cursor()

    # --------------------------------------------------
    # 1️⃣ Detectar centros reales desde RAW
    # --------------------------------------------------
    cur.execute(
        """
        SELECT DISTINCT
            business_unit_id,
            business_unit
        FROM raw_shifts_planned
        """
    )

    units = cur.fetchall()
    print(f"🧱 Centros MAPAL detectados: {len(units)}")

    upserted = 0

    # --------------------------------------------------
    # 2️⃣ UPSERT limpio y controlado
    # --------------------------------------------------
    for business_unit_id, business_unit_name in units:

        unit_type = MAPAL_UNIT_CLASSIFICATION.get(
            business_unit_id,
            "OTHER"
        )

        is_restaurant = unit_type == "RESTAURANT"

        cur.execute(
            """
            INSERT INTO mapal_business_units_clean (
                business_unit_id,
                business_unit_name,
                unit_type,
                is_restaurant,
                last_seen_at,
                updated_at
            )
            VALUES (%s, %s, %s, %s, now(), now())
            ON CONFLICT (business_unit_id)
            DO UPDATE SET
                business_unit_name = EXCLUDED.business_unit_name,
                unit_type = EXCLUDED.unit_type,
                is_restaurant = EXCLUDED.is_restaurant,
                last_seen_at = now(),
                updated_at = now()
            """,
            (
                business_unit_id,
                business_unit_name,
                unit_type,
                is_restaurant,
            )
        )

        upserted += 1

    conn.commit()
    cur.close()
    conn.close()

    print(f"✅ mapal_business_units_clean actualizado ({upserted} centros)")
    return upserted

