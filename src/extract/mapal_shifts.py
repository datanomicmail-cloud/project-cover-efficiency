from typing import List, Dict
from src.clients.mapal_client import MapalClient


def extract_mapal_shifts(
    start_date: str,
    end_date: str
) -> List[Dict]:
    """
    Extrae turnos proyectados desde MAPAL.

    - Usa MapalClient para auth y HTTP
    - Devuelve lista de diccionarios RAW
    """

    print("🌐 Extrayendo MAPAL shifts planned")
    print(f"📅 Rango fechas: {start_date} → {end_date}")

    client = MapalClient()
    data = client.get_shifts_planned(
        start_date=start_date,
        end_date=end_date,
    )

    # Validación funcional mínima
    if not isinstance(data, list):
        raise ValueError("Respuesta MAPAL inválida: no es una lista")

    print(f"✅ Turnos recibidos: {len(data)}")

    return data

