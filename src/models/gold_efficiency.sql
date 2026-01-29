CREATE TABLE IF NOT EXISTS gold_service_real_presence_15m (

    restaurant_slug   TEXT NOT NULL,
    service_date      DATE NOT NULL,
    meal_shift        TEXT NOT NULL CHECK (meal_shift IN ('Comida','Cena')),
    area              TEXT NOT NULL CHECK (area IN ('SALA','COCINA')),

    bucket_15m        TIMESTAMP NOT NULL,
    people_present    INTEGER NOT NULL,

    source_system     TEXT NOT NULL DEFAULT 'mapal',
    created_at        TIMESTAMP NOT NULL DEFAULT now(),

    PRIMARY KEY (
        restaurant_slug,
        service_date,
        meal_shift,
        area,
        bucket_15m
    )
);

CREATE INDEX IF NOT EXISTS idx_gold_presence_restaurant_date
ON gold_service_real_presence_15m (restaurant_slug, service_date);

CREATE INDEX IF NOT EXISTS idx_gold_presence_service
ON gold_service_real_presence_15m (service_date, meal_shift);

CREATE INDEX IF NOT EXISTS idx_gold_presence_bucket
ON gold_service_real_presence_15m (bucket_15m);

CREATE TABLE IF NOT EXISTS gold_service_staffing_time_summary (

    restaurant_slug          TEXT NOT NULL,
    reservation_date         DATE NOT NULL,
    meal_shift               TEXT NOT NULL CHECK (meal_shift IN ('Comida','Cena')),
    area                     TEXT NOT NULL CHECK (area IN ('SALA','COCINA')),

    employee_count           INTEGER NOT NULL,

    total_minutes_worked     INTEGER NOT NULL,
    minutes_inside_service   INTEGER NOT NULL,
    minutes_before_service   INTEGER NOT NULL,
    minutes_after_service    INTEGER NOT NULL,

    staffing_needed          INTEGER NOT NULL,

    pct_inside_service       NUMERIC(5,2),
    pct_before_service       NUMERIC(5,2),
    pct_after_service        NUMERIC(5,2),
    pct_outside_service      NUMERIC(5,2),

    dotacion_status          TEXT NOT NULL,

    source_system            TEXT NOT NULL DEFAULT 'ops',
    created_at               TIMESTAMP NOT NULL DEFAULT now(),

    PRIMARY KEY (
        restaurant_slug,
        reservation_date,
        meal_shift,
        area
    )
);

CREATE INDEX IF NOT EXISTS idx_gold_staffing_restaurant_date
ON gold_service_staffing_time_summary (restaurant_slug, reservation_date);

CREATE INDEX IF NOT EXISTS idx_gold_staffing_service
ON gold_service_staffing_time_summary (reservation_date, meal_shift);


-- =====================================================
-- TABLA: MÉTRICAS DE EFICIENCIA (Agregadas)
-- =====================================================
-- Compara staffing real vs. teoría
-- Se materializa diariamente por el orquestador

CREATE TABLE IF NOT EXISTS gold_service_efficiency_metrics (

    restaurant_slug       TEXT NOT NULL,
    reservation_date      DATE NOT NULL,
    meal_shift            TEXT NOT NULL CHECK (meal_shift IN ('Comida','Cena')),

    sala_real             INTEGER,
    cocina_real           INTEGER,
    sala_teorica          INTEGER,
    cocina_teorica        INTEGER,

    sala_ratio            NUMERIC(5,2),     -- % real vs teorica
    cocina_ratio          NUMERIC(5,2),
    total_ratio           NUMERIC(5,2),

    area_imbalance        NUMERIC(5,2),     -- Diferencia % entre areas
    avg_pct_inside        NUMERIC(5,2),     -- Promedio efficiency

    created_at            TIMESTAMP NOT NULL DEFAULT now(),

    PRIMARY KEY (restaurant_slug, reservation_date, meal_shift)
);

CREATE INDEX IF NOT EXISTS idx_gold_metrics_restaurant_date
ON gold_service_efficiency_metrics (restaurant_slug, reservation_date);

CREATE INDEX IF NOT EXISTS idx_gold_metrics_ratio
ON gold_service_efficiency_metrics (total_ratio);


-- =====================================================
-- TABLA: PUNTUACIÓN DE EFICIENCIA (0-100)
-- =====================================================
-- Algoritmo de scoring con penalizaciones y bonificaciones
-- Se materializa diariamente por el orquestador

CREATE TABLE IF NOT EXISTS gold_service_efficiency_score (

    restaurant_slug       TEXT NOT NULL,
    reservation_date      DATE NOT NULL,
    meal_shift            TEXT NOT NULL CHECK (meal_shift IN ('Comida','Cena')),

    efficiency_score      INTEGER,         -- 0-100
    performance_level     TEXT,            -- EXCELENTE | BUENO | REGULAR | MEJORAR

    efficiency_penalty    INTEGER,         -- 0-30 (% inside service)
    dotacion_penalty      INTEGER,         -- 0-25 (ratio real/teorico)
    imbalance_penalty     INTEGER,         -- 0-20 (desbalance entre areas)
    balance_bonus         INTEGER,         -- 0-10 (equilibrio)

    created_at            TIMESTAMP NOT NULL DEFAULT now(),

    PRIMARY KEY (restaurant_slug, reservation_date, meal_shift)
);

CREATE INDEX IF NOT EXISTS idx_gold_score_performance
ON gold_service_efficiency_score (performance_level, reservation_date);

CREATE INDEX IF NOT EXISTS idx_gold_score_date
ON gold_service_efficiency_score (reservation_date);


-- =====================================================
-- TABLA: RANKING Y ANÁLISIS DE TENDENCIAS
-- =====================================================
-- Window functions: ROW_NUMBER, LAG para tendencias
-- Se trunca y recalcula completamente cada día

CREATE TABLE IF NOT EXISTS gold_restaurant_efficiency_ranking (

    restaurant_slug       TEXT NOT NULL,
    reservation_date      DATE NOT NULL,
    meal_shift            TEXT NOT NULL CHECK (meal_shift IN ('Comida','Cena')),

    daily_rank            INTEGER,         -- Posición ese día (1=mejor)
    daily_avg_score       NUMERIC(5,2),    -- Promedio del día

    score_change          NUMERIC(5,2),    -- Diferencia vs día anterior
    previous_day_score    INTEGER,         -- Score del día anterior

    pct_inside_service    NUMERIC(5,2),
    employee_count        INTEGER,
    dotacion_status       TEXT,

    created_at            TIMESTAMP NOT NULL DEFAULT now(),

    PRIMARY KEY (restaurant_slug, reservation_date, meal_shift)
);

CREATE INDEX IF NOT EXISTS idx_gold_ranking_date
ON gold_restaurant_efficiency_ranking (reservation_date);

CREATE INDEX IF NOT EXISTS idx_gold_ranking_daily_rank
ON gold_restaurant_efficiency_ranking (reservation_date, daily_rank);
