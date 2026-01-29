from __future__ import annotations

from datetime import datetime
from typing import Optional

from src.db.connection import get_db_connection


def load_clockings_clean() -> int:
    """
    Construye la tabla clockings_clean aplicando reglas de negocio:

    - Corrige salidas no fichadas usando el turno planificado
    - Resuelve categoría vía employees_clean (SCD2)
    - Mantiene trazabilidad (exit_ts_raw vs corrected)
    - Idempotente por clocking_id (UPSERT)
    """

    conn = get_db_connection()
    cur = conn.cursor()

    # 1️⃣ Leemos clockings RAW
    cur.execute(
        """
        SELECT
            c.clocking_id,
            c.employee_id,
            c.employee_code,
            c.business_unit_id,
            c.business_unit,
            c.entry_ts,
            c.exit_ts
        FROM raw_clockings c
        """
    )

    rows = cur.fetchall()
    print(f"🧱 Procesando {len(rows)} clockings...")

    upserted = 0

    for (
        clocking_id,
        employee_id,
        employee_code,
        business_unit_id,
        business_unit,
        entry_ts,
        exit_ts_raw,
    ) in rows:

        # --------------------------------------------------
        # 3️⃣ Detectar salida no fichada
        # --------------------------------------------------
        exit_ts_corrected: Optional[datetime] = None
        exit_source = "REAL"

        if exit_ts_raw and exit_ts_raw == entry_ts:
            # Caso problemático: salida no fichada
            exit_source = "PLANNED"

            cur.execute(
                """
                SELECT exit_ts
                FROM shifts_planned_clean
                WHERE employee_code = %s
                  AND business_unit_id = %s
                  AND %s BETWEEN entry_ts AND exit_ts
                ORDER BY entry_ts
                LIMIT 1
                """,
                (employee_code, business_unit_id, entry_ts),
            )

            row = cur.fetchone()
            if row:
                exit_ts_corrected = row[0]
            else:
                exit_ts_corrected = None
                exit_source = "UNKNOWN"

        else:
            # Salida correcta
            exit_ts_corrected = exit_ts_raw

        # --------------------------------------------------
        # 4️⃣ Resolver categoría (SCD2)
        # --------------------------------------------------
        cur.execute(
            """
            SELECT
                category_id,
                category_name,
                contract_type
            FROM employees_clean
            WHERE employee_code = %s
              AND %s BETWEEN valid_from
                  AND COALESCE(valid_to, '9999-12-31')
            LIMIT 1
            """,
            (employee_code, entry_ts.date()),
        )

        emp = cur.fetchone()
        if emp:
            category_id, category_name, contract_type = emp
        else:
            category_id = category_name = contract_type = None

        # --------------------------------------------------
        # 5️⃣ Calcular minutos trabajados
        # --------------------------------------------------
        if exit_ts_corrected:
            worked_minutes = int(
                (exit_ts_corrected - entry_ts).total_seconds() / 60
            )
        else:
            worked_minutes = None

        # --------------------------------------------------
        # 6️⃣ UPSERT en CLEAN
        # --------------------------------------------------
        cur.execute(
            """
            INSERT INTO clockings_clean (
                clocking_id,
                employee_id,
                employee_code,
                business_unit_id,
                business_unit,
                entry_ts,
                exit_ts_raw,
                exit_ts_corrected,
                exit_source,
                worked_minutes,
                category_id,
                category_name,
                contract_type,
                updated_at
            )
            VALUES (%s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, now())
            ON CONFLICT (clocking_id)
            DO UPDATE SET
                exit_ts_raw        = EXCLUDED.exit_ts_raw,
                exit_ts_corrected  = EXCLUDED.exit_ts_corrected,
                exit_source        = EXCLUDED.exit_source,
                worked_minutes     = EXCLUDED.worked_minutes,
                category_id        = EXCLUDED.category_id,
                category_name      = EXCLUDED.category_name,
                contract_type      = EXCLUDED.contract_type,
                updated_at         = now()
            """,
            (
                clocking_id,
                employee_id,
                employee_code,
                business_unit_id,
                business_unit,
                entry_ts,
                exit_ts_raw,
                exit_ts_corrected,
                exit_source,
                worked_minutes,
                category_id,
                category_name,
                contract_type,
            ),
        )

        upserted += 1

    conn.commit()
    cur.close()
    conn.close()

    print(f"✅ clockings_clean actualizado ({upserted} registros)")
    return upserted

