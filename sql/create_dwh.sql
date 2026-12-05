-- Task 5: warehouse DDL. Run once; leaves ev untouched.

BEGIN;

CREATE SCHEMA IF NOT EXISTS ev_dwh;

CREATE EXTENSION IF NOT EXISTS btree_gist;

CREATE TABLE ev_dwh.dim_user (
    user_sk INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    user_nk INTEGER NOT NULL UNIQUE,
    full_name VARCHAR(150) NOT NULL,
    created_at TIMESTAMPTZ NOT NULL
);

CREATE TABLE ev_dwh.dim_vehicle (
    vehicle_sk INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    vehicle_nk INTEGER NOT NULL UNIQUE,
    make VARCHAR(100) NOT NULL,
    model VARCHAR(100) NOT NULL,
    model_year INTEGER NOT NULL,
    connector_type VARCHAR(20) NOT NULL,
    battery_kwh NUMERIC(10,3) NOT NULL
);

CREATE TABLE ev_dwh.dim_station (
    station_sk INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    station_nk INTEGER NOT NULL,
    station_name VARCHAR(150) NOT NULL,
    network_id INTEGER NOT NULL,
    network_name VARCHAR(100) NOT NULL,
    address_line VARCHAR(255) NOT NULL,
    city VARCHAR(100) NOT NULL,
    country VARCHAR(100) NOT NULL,
    latitude NUMERIC(9,6) NOT NULL,
    longitude NUMERIC(9,6) NOT NULL,
    opening_hours VARCHAR(100) NOT NULL,
    price_per_kwh NUMERIC(10,3) NOT NULL,
    valid_from TIMESTAMPTZ NOT NULL,
    valid_to TIMESTAMPTZ,
    is_current BOOLEAN NOT NULL DEFAULT TRUE,
    CHECK (price_per_kwh >= 0),
    CHECK (valid_to IS NULL OR valid_to > valid_from),
    CHECK (is_current = (valid_to IS NULL)),
    UNIQUE (station_nk, valid_from)
);

CREATE TABLE ev_dwh.dim_charger (
    charger_sk INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    charger_nk INTEGER NOT NULL UNIQUE,
    connector_type VARCHAR(20) NOT NULL,
    max_power_kw NUMERIC(8,2) NOT NULL
);

CREATE TABLE ev_dwh.dim_date (
    date_key INTEGER PRIMARY KEY,
    full_date DATE NOT NULL UNIQUE,
    day_of_week INTEGER NOT NULL,
    day_name VARCHAR(10) NOT NULL,
    day_of_month INTEGER NOT NULL,
    month_number INTEGER NOT NULL,
    month_name VARCHAR(10) NOT NULL,
    quarter INTEGER NOT NULL,
    year INTEGER NOT NULL,
    is_weekend BOOLEAN NOT NULL,
    CHECK (day_of_week BETWEEN 1 AND 7),
    CHECK (month_number BETWEEN 1 AND 12),
    CHECK (quarter BETWEEN 1 AND 4)
);

CREATE TABLE ev_dwh.dim_time (
    time_key INTEGER PRIMARY KEY,
    hour_of_day INTEGER NOT NULL,
    minute_of_hour INTEGER NOT NULL,
    CHECK (hour_of_day BETWEEN 0 AND 23),
    CHECK (minute_of_hour BETWEEN 0 AND 59),
    CHECK (time_key = hour_of_day * 100 + minute_of_hour)
);

CREATE TABLE ev_dwh.dim_payment_method (
    payment_method_sk INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    payment_method VARCHAR(20) NOT NULL UNIQUE
);

CREATE TABLE ev_dwh.dim_status (
    status_sk INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    session_status VARCHAR(20) NOT NULL,
    payment_status VARCHAR(20) NOT NULL,
    UNIQUE (session_status, payment_status)
);

CREATE TABLE ev_dwh.fact_charging_session (
    charging_session_sk INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    session_id INTEGER NOT NULL UNIQUE,
    user_sk INTEGER NOT NULL,
    vehicle_sk INTEGER NOT NULL,
    station_sk INTEGER NOT NULL,
    charger_sk INTEGER NOT NULL,
    date_key INTEGER NOT NULL,
    end_date_key INTEGER,
    time_key INTEGER NOT NULL,
    status_sk INTEGER NOT NULL,
    payment_method_sk INTEGER NOT NULL,
    energy_kwh NUMERIC(12,3) NOT NULL,
    price_per_kwh NUMERIC(10,3) NOT NULL,
    total_cost NUMERIC(12,2) NOT NULL,
    duration_minutes NUMERIC(12,3),
    payment_amount NUMERIC(12,2) NOT NULL,
    revenue NUMERIC(12,2) NOT NULL,
    CHECK (energy_kwh >= 0),
    CHECK (price_per_kwh >= 0),
    CHECK (total_cost >= 0),
    CHECK (duration_minutes >= 0),
    CHECK (payment_amount >= 0),
    CHECK (revenue IN (0, total_cost)),
    FOREIGN KEY (user_sk) REFERENCES ev_dwh.dim_user (user_sk),
    FOREIGN KEY (vehicle_sk) REFERENCES ev_dwh.dim_vehicle (vehicle_sk),
    FOREIGN KEY (station_sk) REFERENCES ev_dwh.dim_station (station_sk),
    FOREIGN KEY (charger_sk) REFERENCES ev_dwh.dim_charger (charger_sk),
    FOREIGN KEY (date_key) REFERENCES ev_dwh.dim_date (date_key),
    FOREIGN KEY (end_date_key) REFERENCES ev_dwh.dim_date (date_key),
    FOREIGN KEY (time_key) REFERENCES ev_dwh.dim_time (time_key),
    FOREIGN KEY (status_sk) REFERENCES ev_dwh.dim_status (status_sk),
    FOREIGN KEY (payment_method_sk) REFERENCES ev_dwh.dim_payment_method (payment_method_sk)
);

CREATE UNIQUE INDEX ux_dim_station_current ON ev_dwh.dim_station (station_nk) WHERE is_current;

ALTER TABLE ev_dwh.dim_station ADD CONSTRAINT no_station_version_overlap EXCLUDE USING gist (station_nk WITH =, tstzrange(valid_from, valid_to, '[)') WITH &&);

CREATE INDEX idx_fact_user_sk ON ev_dwh.fact_charging_session (user_sk);

CREATE INDEX idx_fact_vehicle_sk ON ev_dwh.fact_charging_session (vehicle_sk);

CREATE INDEX idx_fact_station_sk ON ev_dwh.fact_charging_session (station_sk);

CREATE INDEX idx_fact_charger_sk ON ev_dwh.fact_charging_session (charger_sk);

CREATE INDEX idx_fact_date_key ON ev_dwh.fact_charging_session (date_key);

CREATE INDEX idx_fact_end_date_key ON ev_dwh.fact_charging_session (end_date_key);

CREATE INDEX idx_fact_time_key ON ev_dwh.fact_charging_session (time_key);

CREATE INDEX idx_fact_status_sk ON ev_dwh.fact_charging_session (status_sk);

CREATE INDEX idx_fact_payment_method_sk ON ev_dwh.fact_charging_session (payment_method_sk);

COMMIT;
