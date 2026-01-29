-- ============================================================
-- RAW SHIFTS PLANNED (MAPAL)
-- ============================================================
-- Tabla RAW: representa fielmente lo que devuelve la API
-- Sin lógica de negocio
-- Sin transformaciones
-- Idempotente por shift_id
-- ============================================================

CREATE TABLE IF NOT EXISTS raw_shifts_planned (
    shift_id            BIGINT PRIMARY KEY,
    business_unit_id    BIGINT NOT NULL,
    business_unit       TEXT NOT NULL,

    employee_id         BIGINT NOT NULL,
    employee_code       TEXT NOT NULL,

    entry_ts            TIMESTAMP NOT NULL,
    exit_ts             TIMESTAMP NOT NULL,

    workstation_id      BIGINT,
    workstation         TEXT,

    extracted_at        TIMESTAMP NOT NULL DEFAULT now(),
    source_system       TEXT NOT NULL DEFAULT 'mapal'
);

-- ------------------------------------------------------------
-- Índices de apoyo (consultas típicas futuras)
-- ------------------------------------------------------------

CREATE INDEX IF NOT EXISTS idx_raw_shifts_planned_employee
    ON raw_shifts_planned (employee_id);

CREATE INDEX IF NOT EXISTS idx_raw_shifts_planned_business_unit
    ON raw_shifts_planned (business_unit_id);

CREATE INDEX IF NOT EXISTS idx_raw_shifts_planned_entry
    ON raw_shifts_planned (entry_ts);

-- ============================================================
-- RAW CLOCKINGS (MAPAL)
-- ============================================================
-- Fichajes reales de empleados.
-- Representa fielmente la respuesta de la API:
-- /wap/labor/Clockings/GetClockingsByBusinessUnit
--
-- Tabla RAW:
-- - sin lógica de negocio
-- - sin normalización
-- - idempotente por clocking_id
-- ============================================================

CREATE TABLE IF NOT EXISTS raw_clockings (
    clocking_id            BIGINT PRIMARY KEY,

    employee_id            BIGINT NOT NULL,
    employee_code          TEXT NOT NULL,

    business_unit_id       BIGINT NOT NULL,
    business_unit          TEXT NOT NULL,

    entry_ts               TIMESTAMP NOT NULL,
    exit_ts                TIMESTAMP,

    business_date          DATE NOT NULL,

    total_time_sec         INTEGER,
    computable_time_sec    INTEGER,
    net_computable_time_sec INTEGER,
    payable_time_sec       INTEGER,
    night_time_sec         INTEGER,

    modified               BOOLEAN,

    work_stations_json     JSONB,

    extracted_at           TIMESTAMP NOT NULL DEFAULT now(),
    source_system          TEXT NOT NULL DEFAULT 'mapal'
);

-- ------------------------------------------------------------
-- Índices de apoyo (pensados para el futuro)
-- ------------------------------------------------------------

CREATE INDEX IF NOT EXISTS idx_raw_clockings_business_unit_date
    ON raw_clockings (business_unit_id, business_date);

CREATE INDEX IF NOT EXISTS idx_raw_clockings_employee
    ON raw_clockings (employee_id);

CREATE INDEX IF NOT EXISTS idx_raw_clockings_entry
    ON raw_clockings (entry_ts);

-- ------------------------------------------------------------
-- Tabla Raw para empleadosdetails y asi extraer las categorias de Mapal
-- ------------------------------------------------------------

CREATE TABLE IF NOT EXISTS raw_employee_details (
    employee_id        BIGINT NOT NULL,
    employee_code      TEXT   NOT NULL,

    source_system      TEXT   NOT NULL DEFAULT 'mapal',

    payload            JSONB  NOT NULL,

    extracted_at       TIMESTAMP NOT NULL DEFAULT now(),

    PRIMARY KEY (employee_id, extracted_at)
);

-- Índices útiles para el futuro
CREATE INDEX IF NOT EXISTS idx_raw_employee_details_employee
    ON raw_employee_details (employee_id);

CREATE INDEX IF NOT EXISTS idx_raw_employee_details_extracted_at
    ON raw_employee_details (extracted_at);


-- =====================================================
-- employees_clean
-- Dimensión de empleados (SCD Type 2)
-- =====================================================

CREATE TABLE IF NOT EXISTS employees_clean (
    employee_sk       BIGSERIAL PRIMARY KEY,

    -- Identidad
    employee_id       BIGINT NOT NULL,
    employee_code     TEXT   NOT NULL,

    -- Atributos de negocio (pueden cambiar en el tiempo)
    unit_id           BIGINT NOT NULL,
    unit              TEXT,

    category_id       BIGINT,
    category_name     TEXT,
    contract_type_id  BIGINT,
    contract_type     TEXT,

    -- SCD2
    valid_from        DATE NOT NULL,
    valid_to          DATE,
    is_current        BOOLEAN NOT NULL DEFAULT TRUE,

    -- Auditoría
    source_system     TEXT NOT NULL DEFAULT 'mapal',
    created_at        TIMESTAMP NOT NULL DEFAULT now(),
    updated_at        TIMESTAMP NOT NULL DEFAULT now()
);

-- -----------------------------------------------------
-- Constraints SCD2
-- Solo una fila vigente por empleado y centro
-- -----------------------------------------------------
CREATE UNIQUE INDEX IF NOT EXISTS uq_employees_clean_current
    ON employees_clean (employee_code, unit_id)
    WHERE is_current = TRUE;

CREATE UNIQUE INDEX IF NOT EXISTS uq_employees_clean_scd2
    ON employees_clean (employee_code, unit_id, valid_from);


-- -----------------------------------------------------
-- Índices de apoyo
-- -----------------------------------------------------
CREATE INDEX IF NOT EXISTS idx_employees_clean_employee
    ON employees_clean (employee_code);

CREATE INDEX IF NOT EXISTS idx_employees_clean_unit
    ON employees_clean (unit_id);

CREATE INDEX IF NOT EXISTS idx_employees_clean_validity
    ON employees_clean (valid_from, valid_to);

-- =====================================================
-- shifts_planned_clean
-- Turnos planificados enriquecidos
-- =====================================================

CREATE TABLE IF NOT EXISTS shifts_planned_clean (
    shift_id           BIGINT PRIMARY KEY,

    employee_code      TEXT NOT NULL,
    business_unit_id   BIGINT NOT NULL,
    business_unit      TEXT,

    category_name      TEXT NOT NULL,
    category_id        BIGINT,

    entry_ts           TIMESTAMP NOT NULL,
    exit_ts            TIMESTAMP NOT NULL,
    shift_date         DATE NOT NULL,

    planned_minutes    INTEGER NOT NULL,

    source_system      TEXT NOT NULL DEFAULT 'mapal',
    created_at         TIMESTAMP NOT NULL DEFAULT now()
);

-- -----------------------------------------------------
-- Índices útiles
-- -----------------------------------------------------
CREATE INDEX IF NOT EXISTS idx_shifts_planned_clean_date
    ON shifts_planned_clean (shift_date);

CREATE INDEX IF NOT EXISTS idx_shifts_planned_clean_employee
    ON shifts_planned_clean (employee_code);

CREATE INDEX IF NOT EXISTS idx_shifts_planned_clean_category
    ON shifts_planned_clean (category_name);


CREATE TABLE IF NOT EXISTS clockings_clean (
    clocking_id          BIGINT PRIMARY KEY,

    employee_code        TEXT NOT NULL,
    employee_id          BIGINT,

    business_unit_id     BIGINT NOT NULL,
    business_unit        TEXT NOT NULL,

    entry_ts             TIMESTAMP NOT NULL,
    exit_ts_raw          TIMESTAMP,
    exit_ts_corrected    TIMESTAMP,

    exit_source          TEXT NOT NULL CHECK (exit_source IN ('REAL','PLANNED','UNKNOWN')),

    worked_minutes       INTEGER,

    category_id          BIGINT,
    category_name        TEXT,
    contract_type        TEXT,

    source_system        TEXT NOT NULL DEFAULT 'mapal',
    created_at           TIMESTAMP NOT NULL DEFAULT now(),
    updated_at           TIMESTAMP NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_clockings_clean_employee
    ON clockings_clean (employee_code, entry_ts);

CREATE INDEX IF NOT EXISTS idx_clockings_clean_unit
    ON clockings_clean (business_unit_id, entry_ts);


-- =====================================================
-- mapal_business_units_clean (DIM)
-- Centros de trabajo detectados en MAPAL
-- =====================================================

CREATE TABLE IF NOT EXISTS mapal_business_units_clean (

    -- Identidad MAPAL
    business_unit_id     BIGINT PRIMARY KEY,
    business_unit_name   TEXT NOT NULL,

    -- Clasificación de negocio
    unit_type            TEXT NOT NULL CHECK (
        unit_type IN ('RESTAURANT', 'HQ', 'FACTORY', 'OTHER')
    ),
    is_restaurant        BOOLEAN NOT NULL DEFAULT FALSE,

    -- Tracking temporal
    first_seen_at        TIMESTAMP NOT NULL DEFAULT now(),
    last_seen_at         TIMESTAMP NOT NULL DEFAULT now(),

    -- Auditoría
    source_system        TEXT NOT NULL DEFAULT 'mapal',
    created_at           TIMESTAMP NOT NULL DEFAULT now(),
    updated_at           TIMESTAMP NOT NULL DEFAULT now()
);

-- Índices útiles
CREATE INDEX IF NOT EXISTS idx_mapal_units_name
    ON mapal_business_units_clean (business_unit_name);

CREATE INDEX IF NOT EXISTS idx_mapal_units_type
    ON mapal_business_units_clean (unit_type);

CREATE INDEX IF NOT EXISTS idx_mapal_units_is_restaurant
    ON mapal_business_units_clean (is_restaurant);


-- =====================================================
-- bridge_units_mapal_cover
-- Relación curada MAPAL <-> COVER (SCD2 del vínculo)
-- =====================================================

CREATE TABLE IF NOT EXISTS bridge_units_mapal_cover (

    -- Relación
    mapal_business_unit_id BIGINT NOT NULL,
    cover_restaurant_slug  TEXT   NOT NULL,

    -- Calidad del match
    confidence             TEXT NOT NULL CHECK (
        confidence IN ('MANUAL','HIGH','MEDIUM','LOW')
    ),
    match_method           TEXT NOT NULL DEFAULT 'manual',
    notes                  TEXT,

    -- SCD2 del vínculo
    valid_from             DATE NOT NULL,
    valid_to               DATE,
    is_current             BOOLEAN NOT NULL DEFAULT TRUE,

    -- Auditoría
    created_at             TIMESTAMP NOT NULL DEFAULT now(),
    updated_at             TIMESTAMP NOT NULL DEFAULT now(),

    PRIMARY KEY (mapal_business_unit_id, cover_restaurant_slug, valid_from)
);

-- Índices de apoyo
CREATE INDEX IF NOT EXISTS idx_bridge_mapal_unit
    ON bridge_units_mapal_cover (mapal_business_unit_id);

CREATE INDEX IF NOT EXISTS idx_bridge_cover_slug
    ON bridge_units_mapal_cover (cover_restaurant_slug);

CREATE INDEX IF NOT EXISTS idx_bridge_current
    ON bridge_units_mapal_cover (is_current);



CREATE TABLE gold_staffing_capacity_rules (
    max_total_people   INTEGER PRIMARY KEY,
    sala               INTEGER NOT NULL,
    cocina             INTEGER NOT NULL,

    source_system      TEXT NOT NULL DEFAULT 'ops',
    created_at         TIMESTAMP NOT NULL DEFAULT now(),
    updated_at         TIMESTAMP NOT NULL DEFAULT now()
);

CREATE TABLE gold_staffing_flow_capacity (

    sala                INTEGER NOT NULL,
    cocina              INTEGER NOT NULL,

    max_people_15min    INTEGER NOT NULL,

    source_system       TEXT NOT NULL DEFAULT 'ops',
    created_at          TIMESTAMP NOT NULL DEFAULT now(),
    updated_at          TIMESTAMP NOT NULL DEFAULT now(),

    CONSTRAINT pk_gold_staffing_flow_capacity
        PRIMARY KEY (sala, cocina)
);
