DROP TABLE IF EXISTS gold_service_context CASCADE;

CREATE TABLE gold_service_context (

    -- Identidad del servicio
    restaurant_slug        TEXT NOT NULL,
    service_date           DATE NOT NULL,
    meal_shift             TEXT NOT NULL CHECK (meal_shift IN ('Comida','Cena')),

    /* =========================
       DEMANDA REAL (COVER)
       ========================= */
    total_people           INTEGER NOT NULL CHECK (total_people >= 0),
    num_reservations       INTEGER NOT NULL CHECK (num_reservations >= 0),
    avg_party_size         NUMERIC(5,2),

    /* =========================
       VENTANA REAL DEL SERVICIO
       ========================= */
    first_active_bucket    TIMESTAMP,
    last_active_bucket     TIMESTAMP,
    service_duration_min   INTEGER CHECK (service_duration_min >= 0),

    /* =========================
       PICOS Y DINÁMICA
       ========================= */
    peak_occupancy         INTEGER CHECK (peak_occupancy >= 0),
    peak_bucket            TIMESTAMP,
    ramp_up_bucket         TIMESTAMP,
    ramp_down_bucket       TIMESTAMP,

    /* =========================
       EVENTOS GRANDES (CONTEXTO)
       ========================= */
    has_evento_grande      BOOLEAN NOT NULL DEFAULT FALSE,
    evento_bucket_count    INTEGER NOT NULL DEFAULT 0 CHECK (evento_bucket_count >= 0),
    evento_peak_people     INTEGER CHECK (evento_peak_people >= 0),

    /* =========================
       CONTEXTO OPERATIVO
       ========================= */
    work_mode              TEXT CHECK (work_mode IN ('MUY_BAJO','BAJO','NORMAL','ALTO','PICO')),

    capacity_p95           INTEGER CHECK (capacity_p95 >= 0),
    capacity_utilization   NUMERIC(5,2),   -- % sobre capacidad histórica (p95)

    /* =========================
       CALIDAD DEL DATO
       ========================= */
    has_valid_service_ts   BOOLEAN NOT NULL DEFAULT TRUE,
    has_duration_data      BOOLEAN NOT NULL DEFAULT TRUE,

    -- coverage_ratio puede ser > 100 si hay sobrecobertura real (ineficiencia)
    coverage_ratio         NUMERIC(6,2),

    -- Flag semántico (automático)
    is_overcovered         BOOLEAN GENERATED ALWAYS AS (
        COALESCE(coverage_ratio, 0) > 100
    ) STORED,

    /* =========================
       AUDITORÍA
       ========================= */
    created_at             TIMESTAMP NOT NULL DEFAULT now(),

    CONSTRAINT pk_gold_service_context
        PRIMARY KEY (restaurant_slug, service_date, meal_shift),

    -- Integridad coverage_ratio: permitimos NULL o >= 0 (y opcionalmente cap alto)
    CONSTRAINT gold_service_context_coverage_ratio_check
        CHECK (coverage_ratio IS NULL OR coverage_ratio >= 0)
        -- Si quieres cap para evitar locuras: AND coverage_ratio <= 300
);

-- Índices de explotación
CREATE INDEX IF NOT EXISTS idx_gold_service_context_date
    ON gold_service_context (service_date);

CREATE INDEX IF NOT EXISTS idx_gold_service_context_restaurant_date
    ON gold_service_context (restaurant_slug, service_date);

CREATE INDEX IF NOT EXISTS idx_gold_service_context_work_mode
    ON gold_service_context (work_mode);

CREATE INDEX IF NOT EXISTS idx_gold_service_context_evento
    ON gold_service_context (has_evento_grande);

CREATE INDEX IF NOT EXISTS idx_gold_service_context_overcovered
    ON gold_service_context (service_date, is_overcovered);



CREATE TABLE IF NOT EXISTS gold_service_staffing_theory (

    -- Identidad
    restaurant_slug        TEXT NOT NULL,
    service_date           DATE NOT NULL,
    meal_shift             TEXT NOT NULL CHECK (meal_shift IN ('Comida','Cena')),
    area                   TEXT NOT NULL CHECK (area IN ('SALA','COCINA')),

    /* =========================
       INPUTS DE CONTEXTO
       ========================= */
    total_people           INTEGER NOT NULL CHECK (total_people >= 0),
    peak_occupancy         INTEGER CHECK (peak_occupancy >= 0),
    work_mode              TEXT CHECK (
        work_mode IN ('MUY_BAJO','BAJO','NORMAL','ALTO','PICO')
    ),
    has_evento_grande      BOOLEAN NOT NULL DEFAULT FALSE,

    /* =========================
       STAFFING TEÓRICO
       ========================= */
    staffing_base          INTEGER NOT NULL CHECK (staffing_base >= 0),
    staffing_evento_extra  INTEGER NOT NULL DEFAULT 0 CHECK (staffing_evento_extra >= 0),
    staffing_mode_adjust   INTEGER NOT NULL DEFAULT 0,
    staffing_final         INTEGER NOT NULL CHECK (staffing_final >= 0),

    /* =========================
       VENTANA TEÓRICA
       ========================= */
    theory_start_ts        TIMESTAMP NOT NULL,
    theory_end_ts          TIMESTAMP NOT NULL,
    theory_duration_min    INTEGER NOT NULL CHECK (theory_duration_min >= 0),

    /* =========================
       EXPLICABILIDAD
       ========================= */
    theory_reason          TEXT NOT NULL,
    is_special_operation   BOOLEAN NOT NULL DEFAULT FALSE,
    is_manual_override     BOOLEAN NOT NULL DEFAULT FALSE,

    /* =========================
       VERSIONADO / AUDITORÍA
       ========================= */
    theory_version         TEXT NOT NULL DEFAULT 'v1.0',
    created_at             TIMESTAMP NOT NULL DEFAULT now(),

    /* =========================
       PK
       ========================= */
    CONSTRAINT pk_gold_service_staffing_theory
        PRIMARY KEY (restaurant_slug, service_date, meal_shift, area),

    /* =========================
       CONSISTENCIA TEMPORAL
       ========================= */
    CONSTRAINT chk_theory_window_valid
        CHECK (theory_end_ts > theory_start_ts)
);

CREATE INDEX IF NOT EXISTS idx_gold_staffing_theory_date
    ON gold_service_staffing_theory (service_date);

CREATE INDEX IF NOT EXISTS idx_gold_staffing_theory_area
    ON gold_service_staffing_theory (area);

CREATE INDEX IF NOT EXISTS idx_gold_staffing_theory_special
    ON gold_service_staffing_theory (is_special_operation);
