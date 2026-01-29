from __future__ import annotations

import json
from typing import List, Dict

from src.db.connection import get_db_connection

def _parse_numeric(value):
    if value in (None, "", " "):
        return None
    return value


def load_cover_restaurants_clean(restaurants: List[Dict]) -> int:
    """
    Carga la dimensión cover_restaurants_clean.

    Lógica FINAL:
    - Guard clause si la API no devuelve datos
    - UPSERT por restaurant_slug
    - Si viene en la API → is_active = TRUE y last_seen_at = now()
    - NO se desactivan restaurantes por ausencia (soft delete temporal)
    """

    if not restaurants:
        print(
            "⚠️ ALERTA: La API de Cover no devolvió restaurantes. "
            "Se aborta la carga para proteger los datos."
        )
        return 0

    conn = get_db_connection()
    cur = conn.cursor()

    upsert_query = """
        INSERT INTO cover_restaurants_clean (
            restaurant_slug,
            restaurant_name,
            address,
            city,
            province,
            country,
            postal_code,
            neighbourhood,
            google_place_id,
            phone,
            currency,
            timezone,
            waiting_list,
            perm,
            latitude,
            longitude,
            iframe_url,
            logo_url,
            payload,
            is_active,
            last_seen_at,
            updated_at
        )
        VALUES (
            %(restaurant_slug)s,
            %(restaurant_name)s,
            %(address)s,
            %(city)s,
            %(province)s,
            %(country)s,
            %(postal_code)s,
            %(neighbourhood)s,
            %(google_place_id)s,
            %(phone)s,
            %(currency)s,
            %(timezone)s,
            %(waiting_list)s,
            %(perm)s,
            %(latitude)s,
            %(longitude)s,
            %(iframe_url)s,
            %(logo_url)s,
            %(payload)s,
            TRUE,
            now(),
            now()
        )
        ON CONFLICT (restaurant_slug)
        DO UPDATE SET
            restaurant_name = EXCLUDED.restaurant_name,
            address         = EXCLUDED.address,
            city            = EXCLUDED.city,
            province        = EXCLUDED.province,
            country         = EXCLUDED.country,
            postal_code     = EXCLUDED.postal_code,
            neighbourhood   = EXCLUDED.neighbourhood,
            google_place_id = EXCLUDED.google_place_id,
            phone           = EXCLUDED.phone,
            currency        = EXCLUDED.currency,
            timezone        = EXCLUDED.timezone,
            waiting_list    = EXCLUDED.waiting_list,
            perm            = EXCLUDED.perm,
            latitude        = EXCLUDED.latitude,
            longitude       = EXCLUDED.longitude,
            iframe_url      = EXCLUDED.iframe_url,
            logo_url        = EXCLUDED.logo_url,
            payload         = EXCLUDED.payload,
            is_active       = TRUE,
            last_seen_at    = now(),
            updated_at      = now()
    """

    processed = 0

    for r in restaurants:
        slug = r.get("restaurant")
        if not slug:
            continue

        cur.execute(
            upsert_query,
            {
                "restaurant_slug": slug,
                "restaurant_name": r.get("name"),
                "address": r.get("address"),
                "city": r.get("city"),
                "province": r.get("province"),
                "country": r.get("country"),
                "postal_code": r.get("postal_code_restaurant"),
                "neighbourhood": r.get("neighbourhood_restaurant"),
                "google_place_id": r.get("google_place_id"),
                "phone": r.get("phone"),
                "currency": r.get("currency"),
                "timezone": r.get("timezone"),
                "waiting_list": r.get("waiting_list") == "1",
                "perm": r.get("perm"),
                "latitude": _parse_numeric(r.get("latitude")),
                "longitude": _parse_numeric(r.get("longitude")),
                "iframe_url": r.get("iframe"),
                "logo_url": r.get("logo"),
                "payload": json.dumps(r),
            }
        )
        processed += 1

    conn.commit()
    cur.close()
    conn.close()

    print(f"✅ cover_restaurants_clean actualizado ({processed} restaurantes procesados)")
    return processed

