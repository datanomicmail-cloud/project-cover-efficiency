import json
from typing import Dict
from src.db.connection import get_db_connection


def load_raw_employee_details(employee: Dict) -> int:
    """
    Inserta un snapshot RAW de EmployeeDetails.

    - NO es idempotente (queremos histórico)
    - Guarda el payload completo en JSONB
    - Devuelve número de filas insertadas (siempre 1)
    """

    query = """
        INSERT INTO raw_employee_details (
            employee_id,
            employee_code,
            payload
        )
        VALUES (%s, %s, %s)
    """

    employee_id = employee.get("id")
    employee_code = employee.get("internal_code")

    if not employee_id or not employee_code:
        raise ValueError(
            "EmployeeDetails inválido: faltan claves principales"
        )

    conn = get_db_connection()
    cur = conn.cursor()

    cur.execute(
        query,
        (
            employee_id,
            employee_code,
            json.dumps(employee),
        )
    )

    conn.commit()
    cur.close()
    conn.close()

    print(
        f"💾 EmployeeDetails RAW insertado "
        f"(employee_id={employee_id})"
    )

    return 1
