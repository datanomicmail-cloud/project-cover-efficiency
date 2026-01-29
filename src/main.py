import sys
from datetime import date

from src.extract.mapal_shifts import extract_mapal_shifts
from src.extract.extract_clockings import extract_mapal_clockings
from src.extract.extract_employee_details import extract_employee_details
from src.extract.extract_cover_restaurants import extract_cover_restaurants
from src.extract.extract_cover_reservations import extract_cover_reservations

from src.load.load_raw_shifts_planned import load_raw_shifts_planned
from src.load.load_raw_clockings import load_raw_clockings
from src.load.load_raw_employee_details import load_raw_employee_details
from src.load.load_raw_cover_reservations import load_raw_cover_reservations
from src.load.load_raw_cover_restaurants import load_raw_cover_restaurants

from src.transform.load_employees_clean import load_employees_clean
from src.transform.load_shifts_planned_clean import load_shifts_planned_clean
from src.transform.load_clockings_clean import load_clockings_clean
from src.transform.load_cover_restaurants_clean import load_cover_restaurants_clean
from src.transform.load_cover_reservations_clean import load_cover_reservations_clean
from src.transform.load_mapal_business_units_clean import load_mapal_business_units_clean

from src.gold.loader.gold_restaurant_capacity import load_gold_restaurant_capacity
from src.gold.load_gold_restaurant_work_modes import load_gold_restaurant_work_modes
from src.gold.load_gold_restaurant_service_work_modes import load_gold_restaurant_service_work_modes
from src.gold.load_gold_service_staffing_time_summary import load_gold_service_staffing_time_summary
from src.gold.gold_service_efficiency_metrics import load_gold_service_efficiency_metrics
from src.gold.gold_service_efficiency_score import load_gold_service_efficiency_score
from src.gold.gold_restaurant_efficiency_ranking import load_gold_restaurant_efficiency_ranking

from src.gold.loader.load_gold_service_context import load_gold_service_context
from src.gold.loader.load_gold_service_staffing_evaluation import load_gold_service_staffing_evaluation



from src.db.queries import get_employee_codes_from_raw
from src.db.queries import get_cover_restaurant_slugs


# ======================================================
# CONFIGURACIÓN GLOBAL DEL PIPELINE
# ======================================================

PIPELINE_START_DATE = "2026-01-01T00:00:00"
PIPELINE_END_DATE = "2026-01-31T23:59:59"


def main() -> None:
    mode = sys.argv[1] if len(sys.argv) > 1 else "full"

    print("🚀 Pipeline iniciado")
    print(f"🧭 Modo ejecución: {mode}")
    print(f"📅 Ventana temporal: {PIPELINE_START_DATE} → {PIPELINE_END_DATE}")

    # --------------------------------------------------
    # RAW: SHIFTS PLANNED
    # --------------------------------------------------
    if mode == "shifts":
        shifts = extract_mapal_shifts(
            start_date=PIPELINE_START_DATE,
            end_date=PIPELINE_END_DATE,
        )
        load_raw_shifts_planned(shifts)
        return

    # --------------------------------------------------
    # RAW: CLOCKINGS
    # --------------------------------------------------
    if mode == "clockings":
        clockings = extract_mapal_clockings(
            start_date=PIPELINE_START_DATE,
            end_date=PIPELINE_END_DATE,
            business_unit_ids=None,
        )
        load_raw_clockings(clockings)
        return

    # --------------------------------------------------
    # RAW: EMPLOYEE DETAILS (1 empleado)
    # --------------------------------------------------
    if mode == "employee_details":
        employee = extract_employee_details(
            employee_code="74239952T"
        )
        load_raw_employee_details(employee)

        print("👤 Employee ID:", employee.get("id"))
        print("📂 Payload keys:", employee.keys())
        return

    # --------------------------------------------------
    # RAW: BOOTSTRAP EMPLOYEES
    # --------------------------------------------------
    if mode == "bootstrap_employees":
        employee_codes = get_employee_codes_from_raw()
        print(f"👥 Employees detectados: {len(employee_codes)}")

        inserted = 0
        for code in employee_codes:
            try:
                employee = extract_employee_details(code)
                load_raw_employee_details(employee)
                inserted += 1
            except Exception as e:
                print(f"⚠️ Error con employee_code={code}: {e}")

        print(f"✅ Bootstrap finalizado. Employees insertados: {inserted}")
        return

    # --------------------------------------------------
    # CLEAN: EMPLOYEES
    # --------------------------------------------------
    if mode == "employees_clean":
        load_employees_clean()
        return

    # --------------------------------------------------
    # CLEAN: SHIFTS PLANNED
    # --------------------------------------------------
    if mode == "shifts_clean":
        load_shifts_planned_clean()
        return

    # --------------------------------------------------
    # CLEAN: CLOCKINGS
    # --------------------------------------------------
    if mode == "clockings_clean":
        load_clockings_clean()
        return

    # --------------------------------------------------
    # CLEAN: MAPAL BUSINESS UNITS
    # --------------------------------------------------
    if mode == "mapal_units_clean":
        load_mapal_business_units_clean()
        return

    # --------------------------------------------------
    # RAW: COVER RESTAURANTS
    # --------------------------------------------------
    if mode == "cover_restaurants":
        restaurants = extract_cover_restaurants()
        load_raw_cover_restaurants(restaurants)
        return

    # --------------------------------------------------
    # CLEAN: COVER RESTAURANTS
    # --------------------------------------------------
    if mode == "cover_restaurants_clean":
        restaurants = extract_cover_restaurants()
        load_cover_restaurants_clean(restaurants)
        return

    # --------------------------------------------------
    # RAW: COVER RESERVATIONS
    # --------------------------------------------------
    if mode == "cover_reservations_raw":
        print("🌐 Ingesta RAW Cover reservations")

        restaurant_slugs = get_cover_restaurant_slugs()
        print(f"🏪 Restaurantes encontrados: {len(restaurant_slugs)}")

        total_inserted = 0
        for slug in restaurant_slugs:
            try:
                reservations = extract_cover_reservations(
                    restaurant_slug=slug,
                    start_date="2026-01-23",
                    end_date="2026-01-31",
                )
                total_inserted += load_raw_cover_reservations(
                    reservations=reservations,
                    restaurant_slug=slug,
                )
            except Exception as e:
                print(f"⚠️ Error en restaurante {slug}: {e}")

        print(f"✅ Ingesta RAW Cover finalizada. Total registros: {total_inserted}")
        return

    # --------------------------------------------------
    # CLEAN: COVER RESERVATIONS
    # --------------------------------------------------
    if mode == "cover_reservations_clean":
        load_cover_reservations_clean()
        return

    # --------------------------------------------------
    # GOLD: RESTAURANT CAPACITY (BOOTSTRAP HISTÓRICO)
    # --------------------------------------------------
    if mode == "gold_capacity_bootstrap":
        print("💎 Bootstrap capacidad GOLD (periodo sano)")

        load_gold_restaurant_capacity(
            mode="bootstrap",
            period_start=date(2025, 9, 1),
            period_end=date(2025, 11, 30),
        )

        print("✅ Bootstrap capacidad completado")
        return


    # --------------------------------------------------
    # GOLD: RESTAURANT CAPACITY (TRIMESTRAL)
    # --------------------------------------------------
    if mode == "gold_capacity_rolling":
        print("💎 Capacidad GOLD rolling")

        load_gold_restaurant_capacity(
            mode="rolling",
            as_of_date=date.today(),
        )

        print("✅ Capacidad rolling actualizada")
        return
    
    # --------------------------------------------------
    # GOLD: SERVICE STAFFING EVALUATION (clockings vs ventana esperada)
    # --------------------------------------------------
    if mode == "gold_service_staffing_evaluation":
        print("💎 Calculando gold_service_staffing_evaluation")

        processed = load_gold_service_staffing_evaluation(
            start_date=date(2026, 1, 1),
            end_date=date(2026, 1, 31),
        )

        print(f"✅ gold_service_staffing_evaluation finalizado: {processed}")
        return

    
    # --------------------------------------------------
    # GOLD: WORK MODES (BOOTSTRAP HISTÓRICO)
    # --------------------------------------------------
    if mode == "gold_work_modes_bootstrap":
        print("💎 Calculando work modes GOLD (bootstrap histórico)")

        load_gold_restaurant_work_modes(
            mode="manual",
            period_start=date(2025, 9, 1),
            period_end=date(2025, 11, 30),
        )

        print("✅ GOLD work modes bootstrap finalizado")
        return

    # --------------------------------------------------
    # GOLD: WORK MODES (TRIMESTRAL)
    # --------------------------------------------------
    if mode == "gold_work_modes_quarterly":
        print("💎 Calculando work modes GOLD (último trimestre cerrado)")

        load_gold_restaurant_work_modes(mode="quarterly")

        print("✅ GOLD work modes trimestral finalizado")
        return
    
    # --------------------------------------------------
    # GOLD: SERVICE WORK MODES (BOOTSTRAP)
    # --------------------------------------------------
    if mode == "gold_service_work_modes_bootstrap":
        print("💎 Calculando work modes por SERVICIO (bootstrap)")

        load_gold_restaurant_service_work_modes(
            mode="manual",
            period_start=date(2025, 9, 1),
            period_end=date(2025, 11, 30),
        )

        print("✅ GOLD service work modes bootstrap finalizado")
        return
    
    # --------------------------------------------------
    # GOLD: SERVICE STAFFING TIME SUMMARY
    # --------------------------------------------------
    if mode == "gold_staffing_time_summary":
        print("💎 Calculando GOLD service staffing time summary")

        processed = load_gold_service_staffing_time_summary(
            start_date=date(2026, 1, 1),
            end_date=date(2026, 2, 1),
        )

        print(f"✅ GOLD staffing time summary finalizado ({processed} registros)")
        return

    if mode == "gold_efficiency_metrics":
        load_gold_service_efficiency_metrics(
            start_date=date(2026, 1, 1),
            end_date=date(2026, 2, 1),
        )
        return

    if mode == "gold_efficiency_score":
        load_gold_service_efficiency_score(
            start_date=date(2026, 1, 1),
            end_date=date(2026, 2, 1),
        )
        return

    if mode == "gold_efficiency_ranking":
        load_gold_restaurant_efficiency_ranking(
            start_date=date(2026, 1, 8),
            end_date=date(2026, 1, 27),
        )
        return
    
    # --------------------------------------------------
    # GOLD: SERVICE CONTEXT (PASADO REAL)
    # --------------------------------------------------
    if mode == "gold_service_context":
        load_gold_service_context(
            start_date=date(2026, 1, 1),
            end_date=date(2026, 1, 31),
        )
        return


    # --------------------------------------------------
    # FULL PIPELINE
    # --------------------------------------------------
    if mode == "full":
        print("🧱 Ejecutando FULL PIPELINE")

        shifts = extract_mapal_shifts(
            start_date=PIPELINE_START_DATE,
            end_date=PIPELINE_END_DATE,
        )
        load_raw_shifts_planned(shifts)

        clockings = extract_mapal_clockings(
            start_date=PIPELINE_START_DATE,
            end_date=PIPELINE_END_DATE,
            business_unit_ids=None,
        )
        load_raw_clockings(clockings)

        load_employees_clean()
        load_shifts_planned_clean()
        load_clockings_clean()

        print("✅ FULL PIPELINE finalizado correctamente")
        return
    
    

    # --------------------------------------------------
    # FULL: COVER PIPELINE
    # --------------------------------------------------
    if mode == "cover_full":
        print("🧱 Ejecutando COVER FULL PIPELINE")

        restaurants = extract_cover_restaurants()
        load_raw_cover_restaurants(restaurants)
        load_cover_restaurants_clean(restaurants)

        restaurant_slugs = get_cover_restaurant_slugs()

        for slug in restaurant_slugs:
            try:
                reservations = extract_cover_reservations(
                    restaurant_slug=slug,
                    start_date="2026-01-15",
                    end_date="2026-01-20",
                )
                load_raw_cover_reservations(
                    reservations=reservations,
                    restaurant_slug=slug,
                )
            except Exception as e:
                print(f"⚠️ Error en restaurante {slug}: {e}")

        load_cover_reservations_clean()

        print("✅ COVER FULL PIPELINE finalizado")
        return

    # --------------------------------------------------
    # MODO DESCONOCIDO
    # --------------------------------------------------
    raise ValueError(f"❌ Modo desconocido: {mode}")


if __name__ == "__main__":
    main()



