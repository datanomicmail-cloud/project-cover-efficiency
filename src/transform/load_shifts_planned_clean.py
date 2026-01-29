from datetime import datetime
from typing import Tuple

from src.db.connection import get_db_connection


def _minutes_between(start: datetime, end: datetime) -> int:
    """
    Calcula minutos entre dos timestamps.
    Separamos esto para:
    - claridad
    - reutilización
    - evitar lógica inline fea
    """
    delta = end - start
    return int(delta.total_seconds() // 60)


def load_shifts_planned_clean() -> int:
    """
    Loader CLEAN de turnos planificados.

    - Enriquecer con categoría real (SCD2)
    - Calcular duración
    - Insertar en shifts_planned_clean
    """

    conn = get_db_connection()
    cur = conn.cursor()

    # --------------------------------------------------
    # 1) Leer RAW
    # --------------------------------------------------
    cur.execute(
        """
        SELECT
            shift_id,
            employee_code,
            business_unit_id,
            business_unit,
            entry_ts,
            exit_ts
        FROM raw_shifts_planned
        """
    )

    rows = cur.fetchall()
    print(f"🧱 Procesando {len(rows)} turnos RAW...")

    inserted = 0
    skipped = 0

    # --------------------------------------------------
    # 2) Procesar cada turno
    # --------------------------------------------------
    for (
        shift_id,
        employee_code,
        business_unit_id,
        business_unit,
        entry_ts,
        exit_ts,
    ) in rows:

        if not employee_code or not entry_ts or not exit_ts:
            skipped += 1
            continue

        shift_date = entry_ts.date()
        planned_minutes = _minutes_between(entry_ts, exit_ts)

        # --------------------------------------------------
        # 3) Resolver categoría real (SCD2 lookup)
        # --------------------------------------------------
        cur.execute(
            """
            SELECT category_name
            FROM employees_clean
            WHERE employee_code = %s
              AND valid_from <= %s
              AND (valid_to IS NULL OR valid_to >= %s)
            LIMIT 1
            """,
            (employee_code, shift_date, shift_date),
        )

        result = cur.fetchone()

        if result is None:
            # empleado sin categoría vigente en esa fecha
            skipped += 1
            continue

        category_name = result[0]

        # --------------------------------------------------
        # 4) Insert CLEAN (idempotente por shift_id)
        # --------------------------------------------------
        cur.execute(
            """
            INSERT INTO shifts_planned_clean (
                shift_id,
                employee_code,
                business_unit_id,
                business_unit,
                category_name,
                entry_ts,
                exit_ts,
                shift_date,
                planned_minutes
            )
            VALUES (%s, %s, %s, %s, %s, %s, %s, %s, %s)
            ON CONFLICT (shift_id) DO NOTHING
            """,
            (
                shift_id,
                employee_code,
                business_unit_id,
                business_unit,
                category_name,
                entry_ts,
                exit_ts,
                shift_date,
                planned_minutes,
            ),
        )

        inserted += cur.rowcount

    conn.commit()
    cur.close()
    conn.close()

    print(
        f"✅ shifts_planned_clean listo | "
        f"inserted={inserted} | skipped={skipped}"
    )

    return inserted
