from typing import List, Dict
from src.clients.cover_client import CoverClient


def extract_cover_reservations(
    restaurant_slug: str,
    start_date: str,
    end_date: str,
) -> List[Dict]:
    """
    Extractor RAW de reservas Cover.

    - No transforma
    - No escribe en BD
    - Devuelve el payload tal cual lo entrega la API
    """

    client = CoverClient()

    print(f"🌐 Extrayendo reservas Cover")
    print(f"🏪 Restaurante: {restaurant_slug}")
    print(f"📅 Rango fechas: {start_date} → {end_date}")

    reservations = client.get_reservations(
        restaurant_slug=restaurant_slug,
        start_date=start_date,
        end_date=end_date,
    )

    print(f"✅ Reservas recibidas: {len(reservations)}")

    if reservations:
        print("🔍 Ejemplo de reserva:")
        print(reservations[0])

    return reservations
