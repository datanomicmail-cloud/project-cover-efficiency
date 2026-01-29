DROP TABLE IF EXISTS gold_service_staffing_evaluation;

CREATE TABLE gold_service_staffing_evaluation (

    -- Identidad del servicio
    restaurant_slug        TEXT NOT NULL,
    service_date           DATE NOT NULL,
    meal_shift             TEXT NOT NULL,

    -- Área operativa
    area                  TEXT NOT NULL CHECK (area IN ('SALA','COCINA')),

    /* ==========================
       CONTEXTO NEGOCIO (no se pierde nada)
       ========================== */

    total_people           INTEGER,
    peak_occupancy         INTEGER,
    peak_bucket            TIMESTAMP,

    work_mode              TEXT,  -- MUY_BAJO/BAJO/NORMAL/ALTO/PICO (si existe en gold_restaurant_service_work_modes)
    has_evento_grande      BOOLEAN NOT NULL DEFAULT FALSE,

    /* ==========================
       VENTANA TEÓRICA / ESPERADA
       ========================== */
    expected_start         TIMESTAMP,
    expected_end           TIMESTAMP,

    /* ==========================
       REAL (clockings)
       ========================== */
    real_first_in          TIMESTAMP,
    real_last_out          TIMESTAMP,

    employee_count         INTEGER,

    minutes_inside_window  INTEGER,
    minutes_before_window  INTEGER,
    minutes_after_window   INTEGER,
    total_minutes_worked   INTEGER,

    /* ==========================
       SEMÁNTICA (reglas del negocio)
       ========================== */
    entry_status           TEXT NOT NULL CHECK (entry_status IN ('OK','EARLY','LATE','NO_DATA')),
    exit_status            TEXT NOT NULL CHECK (exit_status  IN ('OK','LATE','EARLY','NO_DATA')),

    -- Minutos de desviación respecto a la ventana esperada
    minutes_early          INTEGER NOT NULL DEFAULT 0,
    minutes_late           INTEGER NOT NULL DEFAULT 0,
    minutes_extra_outside  INTEGER NOT NULL DEFAULT 0,

    -- Flags de calidad
    has_clockings          BOOLEAN NOT NULL DEFAULT FALSE,
    is_exception_service   BOOLEAN NOT NULL DEFAULT FALSE,
    exception_reason       TEXT,

    -- Auditoría
    source_system          TEXT NOT NULL DEFAULT 'ops',
    calculated_at          TIMESTAMP NOT NULL DEFAULT now(),

    CONSTRAINT pk_gold_service_staffing_evaluation
        PRIMARY KEY (restaurant_slug, service_date, meal_shift, area)
);

-- Índices para dashboards
CREATE INDEX IF NOT EXISTS idx_gsse_date
    ON gold_service_staffing_evaluation (service_date);

CREATE INDEX IF NOT EXISTS idx_gsse_restaurant
    ON gold_service_staffing_evaluation (restaurant_slug);

CREATE INDEX IF NOT EXISTS idx_gsse_area
    ON gold_service_staffing_evaluation (area);

CREATE INDEX IF NOT EXISTS idx_gsse_shift
    ON gold_service_staffing_evaluation (meal_shift);
