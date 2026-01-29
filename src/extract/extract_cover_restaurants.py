from typing import List, Dict
from src.clients.cover_client import CoverClient


def extract_cover_restaurants() -> List[Dict]:
    """
    Extractor RAW de restaurantes Cover.

    - NO guarda en BD
    - NO transforma
    - SOLO obtiene datos
    """

    client = CoverClient()

    print("🌐 Extrayendo lista de restaurantes desde Cover")
    restaurants = client.get_restaurants()

    print(f"✅ Restaurantes recibidos: {len(restaurants)}")
    return restaurants

