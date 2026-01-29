from __future__ import annotations

import requests
from typing import Any, Dict, List

from src.config.settings import settings


# =========================
# Excepciones
# =========================
class CoverHTTPError(RuntimeError):
    pass


# =========================
# Cliente Cover
# =========================
class CoverClient:
    """
    Cliente HTTP para CoverManager.

    ⚠️ IMPORTANTE (regla real de Cover):
    - /list               → API key en HEADERS
    - /restaurant/get_reservs → API key SOLO en la URL (NO en headers)

    Este cliente gestiona ambos casos correctamente.
    """

    _TIMEOUT = 30

    def __init__(self) -> None:
        if not settings.cover_api_key:
            raise RuntimeError("❌ COVER_API_KEY no configurado")

        if not settings.cover_base_url:
            raise RuntimeError("❌ COVER_BASE_URL no configurado")

        self.base_url = settings.cover_base_url.rstrip("/")
        self.api_key = settings.cover_api_key

        # Sesión por defecto CON api key (solo para /list)
        self.session = requests.Session()
        self.session.headers.update(
            {
                "apikey": self.api_key,
                "Accept": "application/json",
            }
        )

    # =========================
    # HTTP helper
    # =========================
    def _get(
        self,
        path: str,
        use_api_key_header: bool = True,
    ) -> Dict[str, Any]:
        """
        Ejecuta un GET contra Cover.

        Args:
            path: path del endpoint (sin base_url)
            use_api_key_header:
                - True  → usa sesión con header apikey
                - False → llamada limpia (apikey solo en URL)

        Returns:
            JSON decodificado
        """
        url = f"{self.base_url}{path}"

        if use_api_key_header:
            response = self.session.get(url, timeout=self._TIMEOUT)
        else:
            response = requests.get(
                url,
                headers={"Accept": "application/json"},
                timeout=self._TIMEOUT,
            )

        if response.status_code != 200:
            raise CoverHTTPError(
                f"Cover HTTP {response.status_code}: {response.text}"
            )

        data = response.json()

        if data.get("resp") != 1:
            raise CoverHTTPError(
                f"Respuesta inválida de Cover: {data}"
            )

        return data

    # =========================
    # ENDPOINTS
    # =========================
    def get_restaurants(self) -> List[Dict]:
        """
        GET /list

        Devuelve todos los restaurantes accesibles
        por la API key.

        🔐 Autenticación:
        - API key en HEADERS
        """
        data = self._get("/list", use_api_key_header=True)
        return data.get("restaurants", [])

    def get_reservations(
        self,
        restaurant_slug: str,
        start_date: str,
        end_date: str,
    ) -> List[Dict]:
        """
        GET /restaurant/get_reservs/{apikey}/{slug}/{from}/{to}

        Devuelve las reservas de un restaurante
        en un rango de fechas.

        🔐 Autenticación:
        - API key SOLO en la URL
        - ❌ NO usar headers con apikey
        """
        path = (
            f"/get_reservs/"
            f"{self.api_key}/"
            f"{restaurant_slug}/"
            f"{start_date}/"
            f"{end_date}"
        )

        data = self._get(path, use_api_key_header=False)
        return data.get("reservs", [])





