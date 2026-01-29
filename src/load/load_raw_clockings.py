import json
from typing import List, Dict

from src.db.connection import get_db_connection


def load_raw_clockings(clockings: List[Dict]) -> int:
    """
    Inserta fichajes reales (clockings) en la tabla raw_clockings.

    Características:
    - Idempotente por clocking_id
    - Usa UPSERT (los clockings pueden modificarse)
    - No transforma datos de negocio
    - Devuelve número de filas procesadas
    """

    print(f"💾 Insertando {len(clockings)} clockings en raw_clockings")

    connection = get_db_connection()
    cursor = connection.cursor()

    insert_query = """
        INSERT INTO raw_clockings (
            clocking_id,
            employee_id,
            employee_code,
            business_unit_id,
            business_unit,
            entry_ts,
            exit_ts,
            business_date,
            total_time_sec,
            computable_time_sec,
            net_computable_time_sec,
            payable_time_sec,
            night_time_sec,
            modified,
            work_stations_json
        )
        VALUES (
            %(clocking_id)s,
            %(employee_id)s,
            %(employee_code)s,
            %(business_unit_id)s,
            %(business_unit)s,
            %(entry_ts)s,
            %(exit_ts)s,
            %(business_date)s,
            %(total_time_sec)s,
            %(computable_time_sec)s,
            %(net_computable_time_sec)s,
            %(payable_time_sec)s,
            %(night_time_sec)s,
            %(modified)s,
            %(work_stations_json)s::jsonb
        )
        ON CONFLICT (clocking_id)
        DO UPDATE SET
            employee_id = EXCLUDED.employee_id,
            employee_code = EXCLUDED.employee_code,
            business_unit_id = EXCLUDED.business_unit_id,
            business_unit = EXCLUDED.business_unit,
            entry_ts = EXCLUDED.entry_ts,
            exit_ts = EXCLUDED.exit_ts,
            business_date = EXCLUDED.business_date,
            total_time_sec = EXCLUDED.total_time_sec,
            computable_time_sec = EXCLUDED.computable_time_sec,
            net_computable_time_sec = EXCLUDED.net_computable_time_sec,
            payable_time_sec = EXCLUDED.payable_time_sec,
            night_time_sec = EXCLUDED.night_time_sec,
            modified = EXCLUDED.modified,
            work_stations_json = EXCLUDED.work_stations_json,
            extracted_at = now();
    """

    processed = 0

    for clocking in clockings:
        payload = _map_clocking_to_row(clocking)
        cursor.execute(insert_query, payload)
        processed += 1

    connection.commit()
    cursor.close()
    connection.close()

    print(f"✅ Clockings procesados (insert/update): {processed}")

    return processed

def _map_clocking_to_row(clocking: Dict) -> Dict:
    """
    Mapea el payload RAW de la API de MAPAL
    a las columnas de raw_clockings.

    IMPORTANTE:
    - No hay lógica de negocio
    - No hay validaciones complejas
    - Solo adaptación de nombres / formatos
    """

    return {
        "clocking_id": clocking.get("clocking_id"),
        "employee_id": clocking.get("employee_id"),
        "employee_code": clocking.get("employee_code"),
        "business_unit_id": clocking.get("business_unit_id"),
        "business_unit": clocking.get("business_unit"),
        "entry_ts": clocking.get("entry"),
        "exit_ts": clocking.get("exit"),
        "business_date": (
            clocking.get("business_date")[:10]
            if clocking.get("business_date")
            else None
        ),
        "total_time_sec": clocking.get("total_time"),
        "computable_time_sec": clocking.get("computable_time"),
        "net_computable_time_sec": clocking.get("net_computable_time"),
        "payable_time_sec": clocking.get("payable_time"),
        "night_time_sec": clocking.get("night_time"),
        "modified": clocking.get("modified"),
        "work_stations_json": json.dumps(
            clocking.get("work_stations", [])
        ),
    }

