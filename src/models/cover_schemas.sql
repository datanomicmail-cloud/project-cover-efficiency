-- ============================================================
-- RAW COVER RESERVATIONS
-- Fuente: CoverManager API
-- Dominio: Reservas / Comensales
--
-- Esta tabla almacena el payload COMPLETO de Cover
-- sin transformaciones ni interpretación de negocio.
-- ============================================================

CREATE TABLE IF NOT EXISTS raw_cover_reservations (
    
    -- Identificador único de la reserva en Cover
    reservation_id        TEXT PRIMARY KEY,

    -- Restaurante (slug de Cover)
    restaurant_slug       TEXT NOT NULL,

    -- Fecha de la reserva (día del servicio)
    reservation_date      DATE NOT NULL,

    -- Payload completo devuelto por Cover
    payload               JSONB NOT NULL,

    -- Metadata técnica
    extracted_at          TIMESTAMP NOT NULL DEFAULT now(),
    source_system         TEXT NOT NULL DEFAULT 'cover'
);

-- ------------------------------------------------------------
-- Índices de apoyo (pensados para el futuro)
-- ------------------------------------------------------------

-- Búsquedas por fecha de servicio
CREATE INDEX IF NOT EXISTS idx_raw_cover_reservations_date
    ON raw_cover_reservations (reservation_date);

-- Búsquedas por restaurante
CREATE INDEX IF NOT EXISTS idx_raw_cover_reservations_restaurant
    ON raw_cover_reservations (restaurant_slug);

-- Búsquedas JSON (status, meal_shift, etc.)
CREATE INDEX IF NOT EXISTS idx_raw_cover_reservations_payload
    ON raw_cover_reservations
    USING GIN (payload);

-- ============================================================
-- COVER — RAW
-- Tabla: raw_cover_restaurants
-- Guarda el catálogo de restaurantes accesibles por API key
-- ============================================================

CREATE TABLE IF NOT EXISTS raw_cover_restaurants (
    restaurant_slug   TEXT PRIMARY KEY,     -- ej: "restaurante-saonateixeira"
    name              TEXT,
    city              TEXT,
    country           TEXT,
    timezone          TEXT,
    perm              TEXT,

    payload           JSONB NOT NULL,        -- snapshot completo (auditable)

    extracted_at      TIMESTAMP NOT NULL DEFAULT now(),
    source_system     TEXT NOT NULL DEFAULT 'cover'
);

-- ------------------------------------------------------------
-- Índices útiles
-- ------------------------------------------------------------

CREATE INDEX IF NOT EXISTS idx_raw_cover_restaurants_city
    ON raw_cover_restaurants (city);

CREATE INDEX IF NOT EXISTS idx_raw_cover_restaurants_country
    ON raw_cover_restaurants (country);

-- =====================================================
-- COVER RESERVATIONS · CLEAN
-- Dominio: Reservas consolidadas (negocio)
-- =====================================================

DROP TABLE IF EXISTS cover_reservations_clean;

CREATE TABLE cover_reservations_clean (

    -- Identidad
    reservation_id        TEXT PRIMARY KEY,

    restaurant_slug       TEXT NOT NULL,

    -- Fecha / hora del servicio
    reservation_date      DATE NOT NULL,
    reservation_time      TIME,
    service_ts            TIMESTAMP,

    meal_shift            TEXT,

    -- Status Cover
    status_code           TEXT NOT NULL,
    status_name           TEXT NOT NULL,

    -- Flags de negocio CLAVE
    went_to_restaurant    BOOLEAN NOT NULL,
    is_cancelled          BOOLEAN NOT NULL,
    cancelled_by          TEXT CHECK (cancelled_by IN ('client','restaurant')),
    is_no_show            BOOLEAN NOT NULL,

    -- Métricas
    people                INTEGER,
    duration_minutes      INTEGER,

    -- Metadata Cover
    source                TEXT,
    provenance            TEXT,

    created_date          DATE,
    last_update_status    TIMESTAMP,

    -- Auditoría
    source_system         TEXT NOT NULL DEFAULT 'cover',
    created_at            TIMESTAMP NOT NULL DEFAULT now(),
    updated_at            TIMESTAMP NOT NULL DEFAULT now()
);

-- -----------------------------------------------------
-- Índices útiles
-- -----------------------------------------------------

CREATE INDEX idx_cover_reservations_clean_date
    ON cover_reservations_clean (reservation_date);

CREATE INDEX idx_cover_reservations_clean_restaurant
    ON cover_reservations_clean (restaurant_slug);

CREATE INDEX idx_cover_reservations_clean_went
    ON cover_reservations_clean (went_to_restaurant);

CREATE INDEX idx_cover_reservations_clean_cancelled
    ON cover_reservations_clean (is_cancelled);


-- ============================================================
-- COVER RESTAURANTS CLEAN
-- Dimensión de restaurantes (Cover)
-- - 1 fila por restaurante (slug)
-- - preparada para mapeo con Mapal
-- - campos clave materializados + payload completo opcional
-- ============================================================

CREATE TABLE IF NOT EXISTS cover_restaurants_clean (

    -- Identidad (Cover)
    restaurant_slug      TEXT PRIMARY KEY,
    restaurant_name      TEXT NOT NULL,

    -- Localización / contexto
    address              TEXT,
    city                 TEXT,
    province             TEXT,
    country              TEXT,
    postal_code          TEXT,
    neighbourhood        TEXT,
    google_place_id      TEXT,

    -- Contacto
    phone                TEXT,

    -- Operativa
    currency             TEXT,
    timezone             TEXT,
    waiting_list         BOOLEAN,
    perm                 TEXT,

    -- Geo (útil para clustering y validaciones)
    latitude             NUMERIC,
    longitude            NUMERIC,

    -- URLs útiles (no para métricas, sí para debugging)
    iframe_url           TEXT,
    logo_url             TEXT,

    -- Snapshot (flexibilidad futura)
    payload              JSONB NOT NULL,

    -- Auditoría / tracking
    first_seen_at        TIMESTAMP NOT NULL DEFAULT now(),
    last_seen_at         TIMESTAMP NOT NULL DEFAULT now(),
    is_active            BOOLEAN NOT NULL DEFAULT TRUE,

    source_system        TEXT NOT NULL DEFAULT 'cover',
    created_at           TIMESTAMP NOT NULL DEFAULT now(),
    updated_at           TIMESTAMP NOT NULL DEFAULT now()
);

-- ------------------------------------------------------------
-- Índices útiles
-- ------------------------------------------------------------
CREATE INDEX IF NOT EXISTS idx_cover_restaurants_clean_city
    ON cover_restaurants_clean (city);

CREATE INDEX IF NOT EXISTS idx_cover_restaurants_clean_active
    ON cover_restaurants_clean (is_active);

CREATE INDEX IF NOT EXISTS idx_cover_restaurants_clean_payload
    ON cover_restaurants_clean
    USING GIN (payload);


DROP TABLE IF EXISTS gold_restaurant_capacity;

CREATE TABLE gold_restaurant_capacity (

    -- Identidad
    restaurant_slug      TEXT NOT NULL,

    -- Ventana temporal usada para el cálculo
    period_start         DATE NOT NULL,
    period_end           DATE NOT NULL,

    /* =====================================================
       MÉTRICA PRINCIPAL (LA QUE SE USARÁ EN EFICIENCIA)
       ===================================================== */
    capacity_p95         INTEGER NOT NULL,

    /* =====================================================
       MÉTRICAS DE SOPORTE (NO para scoring, sí para contexto)
       ===================================================== */
    capacity_p75         INTEGER NOT NULL,
    capacity_median      INTEGER NOT NULL,
    max_observed_peak    INTEGER NOT NULL,

    avg_peak_occupancy   NUMERIC(6,2),
    stddev_peak          NUMERIC(6,2),

    services_observed    INTEGER NOT NULL,
    days_observed        INTEGER NOT NULL,

    /* =====================================================
       CALIDAD DEL CÁLCULO
       ===================================================== */
    has_enough_data      BOOLEAN NOT NULL,
    notes                TEXT,

    /* =====================================================
       AUDITORÍA
       ===================================================== */
    source_system        TEXT NOT NULL DEFAULT 'ops',
    calculated_at        TIMESTAMP NOT NULL DEFAULT now(),

    /* =====================================================
       CONSTRAINTS
       ===================================================== */
    CONSTRAINT pk_gold_restaurant_capacity
        PRIMARY KEY (restaurant_slug, period_start, period_end),

    CONSTRAINT chk_capacity_positive
        CHECK (capacity_p95 > 0),

    CONSTRAINT chk_period_valid
        CHECK (period_end >= period_start),

    CONSTRAINT chk_services_positive
        CHECK (services_observed >= 0),

    CONSTRAINT chk_days_positive
        CHECK (days_observed >= 0)
);

-- Índices de explotación
CREATE INDEX idx_gold_capacity_restaurant
    ON gold_restaurant_capacity (restaurant_slug);

CREATE INDEX idx_gold_capacity_period
    ON gold_restaurant_capacity (period_start, period_end);



CREATE TABLE gold_restaurant_work_modes (

    -- Identidad
    restaurant_slug      TEXT NOT NULL,
    period_start         DATE NOT NULL,
    period_end           DATE NOT NULL,

    -- Umbrales (personas por día)
    p25_people           INTEGER NOT NULL,
    p50_people           INTEGER NOT NULL,
    p75_people           INTEGER NOT NULL,
    p90_people           INTEGER NOT NULL,

    -- Auditoría
    source_system        TEXT NOT NULL DEFAULT 'cover',
    calculated_at        TIMESTAMP NOT NULL DEFAULT now(),

    -- PK
    CONSTRAINT pk_gold_restaurant_work_modes
        PRIMARY KEY (restaurant_slug, period_start, period_end),

    -- Validación estadística básica
    CONSTRAINT chk_percentiles_order
        CHECK (
            p25_people <= p50_people
            AND p50_people <= p75_people
            AND p75_people <= p90_people
        )
);


CREATE TABLE gold_restaurant_service_work_modes (

    -- Identidad
    restaurant_slug      TEXT NOT NULL,
    meal_shift           TEXT NOT NULL,   -- Comida / Cena
    period_start         DATE NOT NULL,
    period_end           DATE NOT NULL,

    -- Percentiles por servicio (personas por servicio)
    p25_people           INTEGER NOT NULL,
    p50_people           INTEGER NOT NULL,
    p75_people           INTEGER NOT NULL,
    p90_people           INTEGER NOT NULL,

    -- Calidad del cálculo
    services_observed    INTEGER NOT NULL,

    -- Auditoría
    source_system        TEXT NOT NULL DEFAULT 'cover',
    calculated_at        TIMESTAMP NOT NULL DEFAULT now(),

    -- PK
    CONSTRAINT pk_gold_restaurant_service_work_modes
        PRIMARY KEY (restaurant_slug, meal_shift, period_start, period_end),

    -- Checks
    CONSTRAINT chk_service_percentiles_order
        CHECK (
            p25_people <= p50_people
            AND p50_people <= p75_people
            AND p75_people <= p90_people
        )
);


