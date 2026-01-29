from __future__ import annotations

from datetime import datetime, timedelta, date
from typing import Dict, List

from src.db.connection import get_db_connection
from src.utils.mapal_categories import MAPAL_CATEGORY_BY_ID


def _parse_iso_date(value: str) -> date | None:
    """
    Convierte string ISO (con o sin Z) a date.
    """
    if not value or not isinstance(value, str):
        return None

    value = value.replace("Z", "")
    try:
        return datetime.fromisoformat(value).date()
    except ValueError:
        return None


def load_employees_clean() -> int:
    """
    Reconstruye employees_clean como SCD Type 2 REAL.

    Reglas:
    - Siempre usamos el último snapshot RAW por empleado
    - Se borran previamente las filas del empleado (idempotencia limpia)
    - Se recalcula toda la línea temporal
    """

    conn = get_db_connection()
    cur = conn.cursor()

    # 1️⃣ Último snapshot por empleado
    cur.execute(
        """
        SELECT DISTINCT ON (employee_code)
               employee_id,
               employee_code,
               payload
        FROM raw_employee_details
        ORDER BY employee_code, extracted_at DESC
        """
    )

    raw_rows = cur.fetchall()
    print(f"🧱 Reconstruyendo historial para {len(raw_rows)} empleados...")

    total_rows = 0

    for employee_id, employee_code, payload in raw_rows:
        if not payload or not isinstance(payload, dict):
            continue

        # 2️⃣ BORRADO PREVIO SOLO DEL EMPLEADO
        # Evita huérfanos cuando Mapal cambia fechas retroactivamente
        cur.execute(
            """
            DELETE FROM employees_clean
            WHERE employee_code = %s
            """,
            (employee_code,)
        )

        # 3️⃣ Extraemos TODAS las situaciones laborales
        active_periods = payload.get("active_periods", []) or []
        situations: List[Dict] = []

        for period in active_periods:
            for ls in (period or {}).get("laboral_situation", []) or []:
                if ls.get("date"):
                    situations.append(ls)

        if not situations:
            continue

        # 4️⃣ Orden cronológico real
        situations.sort(key=lambda x: x.get("date"))

        # 5️⃣ Construcción SCD2
        for idx, ls in enumerate(situations):
            unit_id = ls.get("unit_id")
            if not unit_id:
                continue

            valid_from = _parse_iso_date(ls.get("date"))
            if not valid_from:
                continue

            # Cierre automático del tramo
            if idx + 1 < len(situations):
                next_date = _parse_iso_date(situations[idx + 1].get("date"))
                valid_to = next_date - timedelta(days=1) if next_date else None
                is_current = False
            else:
                valid_to = None
                is_current = True

            category_id = ls.get("category_id")
            category_name = MAPAL_CATEGORY_BY_ID.get(category_id, "UNKNOWN")

            cur.execute(
                """
                INSERT INTO employees_clean (
                    employee_id,
                    employee_code,
                    unit_id,
                    unit,
                    category_id,
                    category_name,
                    contract_type_id,
                    contract_type,
                    valid_from,
                    valid_to,
                    is_current,
                    source_system,
                    created_at,
                    updated_at
                )
                VALUES (
                    %s, %s, %s, %s,
                    %s, %s, %s, %s,
                    %s, %s, %s,
                    'mapal',
                    now(),
                    now()
                )
                """,
                (
                    employee_id,
                    employee_code,
                    unit_id,
                    ls.get("unit"),
                    category_id,
                    category_name,
                    ls.get("contract_type_id"),
                    ls.get("contract_type"),
                    valid_from,
                    valid_to,
                    is_current,
                )
            )

            total_rows += 1

    conn.commit()
    cur.close()
    conn.close()

    print(f"✅ employees_clean reconstruido correctamente ({total_rows} filas)")
    return total_rows



