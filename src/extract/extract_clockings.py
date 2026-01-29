from typing import List, Dict
from src.clients.mapal_client import MapalClient


def extract_mapal_clockings(
    start_date: str,
    end_date: str,
    business_unit_ids: str | None = None,
) -> List[Dict]:
    """
    Extrae fichajes reales (clockings) desde MAPAL.

    - Usa MapalClient para auth y HTTP
    - Devuelve lista de diccionarios RAW
    """

    print("🌐 Extrayendo MAPAL Clockings")
    print(f"📅 Rango fechas: {start_date} → {end_date}")
    print(f"🏢 Business units: {business_unit_ids}")

    client = MapalClient()
    data = client.get_clockings(
        start_date=start_date,
        end_date=end_date,
        business_unit_ids=business_unit_ids,
    )

    # Validación funcional mínima
    if not isinstance(data, list):
        raise ValueError(
            "Respuesta inválida de MAPAL Clockings: no es una lista"
        )

    print(f"✅ Clockings recibidos: {len(data)}")

    # Sanity check (solo log, no lógica)
    if data:
        print("🔍 Ejemplo de clocking:")
        print(data[0])

    return data



