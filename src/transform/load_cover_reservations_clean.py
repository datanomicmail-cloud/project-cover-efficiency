from __future__ import annotations

from datetime import datetime
from typing import Dict, Any, Optional

from src.db.connection import get_db_connection


# ============================================================
# Helpers
# ============================================================

def _parse_service_ts(payload: Dict[str, Any]) -> Optional[datetime]:
    """
    Construye el timestamp del servicio combinando fecha + hora
    """
    date_str = payload.get("date")
    time_str = payload.get("time")

    if not date_str or not time_str:
        return None

    try:
        return datetime.fromisoformat(f"{date_str} {time_str}")
    except ValueError:
        return None


def _parse_people(payload: Dict[str, Any]) -> Optional[int]:
    """
    Extrae el número de personas de una reserva Cover.

    Prioridad:
    1) payload["for"]
    2) payload["pays"][0]["people"]
    """

    # PRIORIDAD 1: campo estándar "for"
    people_raw = payload.get("for")
    if people_raw and str(people_raw).isdigit():
        return int(people_raw)

    # PRIORIDAD 2: pagos (si existen)
    pays = payload.get("pays")
    if isinstance(pays, list) and len(pays) > 0:
        pay_people = pays[0].get("people")
        if pay_people and str(pay_people).isdigit():
            return int(pay_people)

    return None


# ============================================================
# Loader CLEAN
# ============================================================

def load_cover_reservations_clean() -> int:
    """
    Transforma raw_cover_reservations → cover_reservations_clean

    Reglas de negocio:
    - status < 0 → NO fueron
    - status >= 0 o 'SIN' → SÍ fueron
    """

    conn = get_db_connection()
    cur = conn.cursor()

    cur.execute(
        """
        SELECT
            reservation_id,
            restaurant_slug,
            reservation_date,
            payload
        FROM raw_cover_reservations
        """
    )

    rows = cur.fetchall()
    print(f"🧱 Procesando {len(rows)} reservas Cover RAW...")

    processed = 0

    for reservation_id, restaurant_slug, reservation_date, payload in rows:

        if not payload:
            continue

        status_code = str(payload.get("status"))
        status_name = payload.get("status_name", "UNKNOWN")

        # -------------------------------
        # REGLAS DE NEGOCIO
        # -------------------------------

        went_to_restaurant = (
            status_code == "SIN"
            or (status_code.lstrip("-").isdigit() and int(status_code) >= 0)
        )

        is_cancelled = (
            status_code.lstrip("-").isdigit()
            and int(status_code) < 0
        )

        is_no_show = status_code == "-3"

        cancelled_by = None
        if status_code == "-2":
            cancelled_by = "client"
        elif status_code == "-1":
            cancelled_by = "restaurant"

        service_ts = _parse_service_ts(payload)
        people = _parse_people(payload)

        # -------------------------------
        # UPSERT
        # -------------------------------

        cur.execute(
            """
            INSERT INTO cover_reservations_clean (
                reservation_id,
                restaurant_slug,
                reservation_date,
                reservation_time,
                service_ts,
                meal_shift,
                status_code,
                status_name,
                went_to_restaurant,
                is_cancelled,
                cancelled_by,
                is_no_show,
                people,
                duration_minutes,
                source,
                provenance,
                created_date,
                last_update_status,
                updated_at
            )
            VALUES (
                %s, %s, %s, %s, %s,
                %s, %s, %s,
                %s, %s, %s, %s,
                %s, %s,
                %s, %s,
                %s, %s,
                now()
            )
            ON CONFLICT (reservation_id)
            DO UPDATE SET
                reservation_time = EXCLUDED.reservation_time,
                status_code = EXCLUDED.status_code,
                status_name = EXCLUDED.status_name,
                went_to_restaurant = EXCLUDED.went_to_restaurant,
                is_cancelled = EXCLUDED.is_cancelled,
                cancelled_by = EXCLUDED.cancelled_by,
                is_no_show = EXCLUDED.is_no_show,
                people = EXCLUDED.people,
                updated_at = now()
            """,
            (
                reservation_id,
                restaurant_slug,
                reservation_date,
                payload.get("time"),
                service_ts,
                payload.get("meal_shift"),
                status_code,
                status_name,
                went_to_restaurant,
                is_cancelled,
                cancelled_by,
                is_no_show,
                people,
                payload.get("duration"),
                payload.get("source"),
                payload.get("provenance"),
                payload.get("date_add"),
                payload.get("last_update_status"),
            )
        )

        processed += 1

    conn.commit()
    cur.close()
    conn.close()

    print(f"✅ cover_reservations_clean listo ({processed} registros)")
    return processed

