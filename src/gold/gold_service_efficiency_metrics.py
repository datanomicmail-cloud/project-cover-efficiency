from datetime import date
from src.db.connection import get_db_connection


def load_gold_service_efficiency_metrics(
    start_date: date,
    end_date: date,
) -> int:
    """
    Carga métricas agregadas de eficiencia por restaurante / día / turno.
    """

    print(
        f"🟡 Cargando gold_service_efficiency_metrics "
        f"desde {start_date} hasta {end_date}"
    )

    conn = get_db_connection()
    cur = conn.cursor()

    sql = """
        INSERT INTO gold_service_efficiency_metrics (
            restaurant_slug,
            reservation_date,
            meal_shift,

            sala_real,
            cocina_real,
            sala_teorica,
            cocina_teorica,

            sala_ratio,
            cocina_ratio,
            total_ratio,

            area_imbalance,
            avg_pct_inside,
            created_at
        )
        SELECT
            m.restaurant_slug,
            m.reservation_date,
            m.meal_shift,

            m.sala_real,
            m.cocina_real,
            m.sala_teorica,
            m.cocina_teorica,

            m.sala_ratio,
            m.cocina_ratio,
            m.total_ratio,

            m.area_imbalance,
            m.avg_pct_inside,
            now()
        FROM vw_gold_service_efficiency_metrics m
        WHERE m.reservation_date >= %(start_date)s
          AND m.reservation_date <  %(end_date)s

        ON CONFLICT (
            restaurant_slug,
            reservation_date,
            meal_shift
        )
        DO UPDATE SET
            sala_real      = EXCLUDED.sala_real,
            cocina_real    = EXCLUDED.cocina_real,
            sala_teorica   = EXCLUDED.sala_teorica,
            cocina_teorica = EXCLUDED.cocina_teorica,

            sala_ratio     = EXCLUDED.sala_ratio,
            cocina_ratio   = EXCLUDED.cocina_ratio,
            total_ratio    = EXCLUDED.total_ratio,

            area_imbalance = EXCLUDED.area_imbalance,
            avg_pct_inside = EXCLUDED.avg_pct_inside,
            created_at     = now();
    """

    cur.execute(sql, {
        "start_date": start_date,
        "end_date": end_date,
    })

    processed = cur.rowcount
    conn.commit()
    cur.close()
    conn.close()

    print(f"✅ Registros procesados: {processed}")
    return processed
