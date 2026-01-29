from typing import List, Dict
from src.config.settings import settings
from src.db.connection import get_db_connection


def load_raw_shifts_planned(shifts: List[Dict]) -> int:
    """
    Inserta turnos proyectados (MAPAL) en la tabla raw_shifts_planned.

    - Idempotente por shift_id
    - No transforma datos de negocio
    - Devuelve número de filas insertadas
    """

    print(f"💾 Insertando {len(shifts)} turnos en raw_shifts_planned")

    connection = get_db_connection()
    cursor = connection.cursor()

    insert_query = """
        INSERT INTO raw_shifts_planned (
            shift_id,
            business_unit_id,
            business_unit,
            employee_id,
            employee_code,
            entry_ts,
            exit_ts,
            workstation_id,
            workstation
        )
        VALUES (
            %(shift_id)s,
            %(business_unit_id)s,
            %(business_unit)s,
            %(employee_id)s,
            %(employee_code)s,
            %(entry)s,
            %(exit)s,
            %(workstation_id)s,
            %(workstation)s
        )
        ON CONFLICT (shift_id) DO NOTHING;
    """

    inserted = 0

    for shift in shifts:
        cursor.execute(insert_query, shift)
        inserted += cursor.rowcount

    connection.commit()
    cursor.close()
    connection.close()

    print(f"✅ Turnos insertados en RAW: {inserted}")

    return inserted

