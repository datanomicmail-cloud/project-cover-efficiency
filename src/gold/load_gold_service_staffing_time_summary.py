from datetime import date
from typing import Optional

from src.db.connection import get_db_connection


def load_gold_service_staffing_time_summary(
    start_date: date,
    end_date: date,
) -> int:
    """
    Carga la tabla GOLD gold_service_staffing_time_summary
    desde la vista vw_service_staffing_time_summary.

    Características:
    - Carga por rango de fechas
    - Idempotente (UPSERT por PK)
    - Re-ejecutable
    - Preparado para orquestación

    Args:
        start_date (date): fecha inicio (inclusive)
        end_date (date): fecha fin (exclusive)

    Returns:
        int: número de registros insertados / actualizados
    """

    print(
        f"🟡 Cargando gold_service_staffing_time_summary "
        f"desde {start_date} hasta {end_date}"
    )

    conn = get_db_connection()
    cur = conn.cursor()

    insert_sql = """
        INSERT INTO gold_service_staffing_time_summary (
            restaurant_slug,
            reservation_date,
            meal_shift,
            area,

            employee_count,
            total_minutes_worked,
            minutes_inside_service,
            minutes_before_service,
            minutes_after_service,

            staffing_needed,

            pct_inside_service,
            pct_before_service,
            pct_after_service,
            pct_outside_service,

            dotacion_status,
            source_system,
            created_at
        )
        SELECT
            s.restaurant_slug,
            s.reservation_date,
            s.meal_shift,
            s.area,

            s.employee_count,
            s.total_minutes_worked,
            s.minutes_inside_service,
            s.minutes_before_service,
            s.minutes_after_service,

            s.staffing_needed,

            s.pct_inside_service,
            s.pct_before_service,
            s.pct_after_service,

            ROUND(
                100.0 * (s.minutes_before_service + s.minutes_after_service)
                / NULLIF(s.total_minutes_worked, 0),
                2
            ) AS pct_outside_service,

            s.dotacion_status,
            'ops' AS source_system,
            now() AS created_at
        FROM vw_service_staffing_time_summary s 
        WHERE s.reservation_date >= %(start_date)s AND s.area IN ('SALA','COCINA')
        AND s.reservation_date <  %(end_date)s

        ON CONFLICT (
            restaurant_slug,
            reservation_date,
            meal_shift,
            area
        )
        DO UPDATE SET
            employee_count         = EXCLUDED.employee_count,
            total_minutes_worked   = EXCLUDED.total_minutes_worked,
            minutes_inside_service = EXCLUDED.minutes_inside_service,
            minutes_before_service = EXCLUDED.minutes_before_service,
            minutes_after_service  = EXCLUDED.minutes_after_service,

            staffing_needed        = EXCLUDED.staffing_needed,

            pct_inside_service     = EXCLUDED.pct_inside_service,
            pct_before_service     = EXCLUDED.pct_before_service,
            pct_after_service      = EXCLUDED.pct_after_service,
            pct_outside_service    = EXCLUDED.pct_outside_service,

            dotacion_status        = EXCLUDED.dotacion_status,
            source_system          = 'ops',
            created_at             = now();
    """

    cur.execute(
        insert_sql,
        {
            "start_date": start_date,
            "end_date": end_date,
        }
    )

    processed = cur.rowcount

    conn.commit()
    cur.close()
    conn.close()

    print(f"✅ Registros procesados: {processed}")

    return processed
