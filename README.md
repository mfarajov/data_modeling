# Data Modeling for an EV Charging App

# Conceptual Data Model

At this stage, we identify the business entities and their relationships.
We will create your conceptual Entity Relationship Diagram (ERD) in draw.io

### Data
![data](screenshots/data.png)

Based on the business requirements, we have 11 entities

Open draw.io: app.diagrams.net
![conceptual_diagram](screenshots/conceptual_diagram.png)


# Logical Data Model

Now we convert the conceptual entities into relational tables.

At this stage, we introduce:
- Primary keys (PK)
- Foreign keys (FK)
- Generic data types
- Unique constraints
- Junction tables
- Third Normal Form (3NF)

The logical model is still independent of the database technology.

Identify primary and foreign keys

![pk_fk](screenshots/pk_fk.png)


Normalize the data to 3NF

Design decision 1 — Connector types
Each charger has exactly one connector type.
We should store connector types in the station table like this:

![connector_type_station_table](screenshots/connector_type_station_table.png)


Design decision 2 — Ordered trip stops
Instead of storing all stations in a single trip column, we use a separate trip_stops table.
The composite key (trip_id, stop_number) prevents two stops from having the same position in the same trip.

![ordered_trip_stops](screenshots/ordered_trip_stops.png)


# Physical Data Model with drawDB

We now convert the logical model into a real PostgreSQL 16 database.


Start Docker Desktop
Start EV Charging project

```bash

systemctl --user start docker-desktop
docker compose up -d
docker compose ps

```
![docker_compose_up_d](screenshots/docker_compose_up_d.png)


Map logical types to PostgreSQL types.
Verify PostgreSQL.

```bash

docker exec -it ev_postgresql psql -U train -d evdb

```
![verify_postgresql](screenshots/verify_postgresql.png)


Verify the CSV files

```bash

docker exec -it ev_postgresql ls -lh /data

```

![verify_csv_files.png](screenshots/verify_csv_files.png)



Connect DBeaver to PostgreSQL

```bash

dbeaver

```
Create PostgreSQL connection

![create_posgresql_connection](screenshots/create_posgresql_connection.png)


Verify the time zone

![verify_timezone_set_to_istanbul](screenshots/verify_timezone_set_to_istanbul.png)


Create the operational schema

![create_operational_schema](screenshots/create_operational_schema.png)

The ev schema will contain our 11 operational tables.


Create the physical diagram using drawDB. Open http://localhost:3000

Create the first table — networks
![networks_drawdb](screenshots/networks_drawdb.png)


```sql

CREATE TABLE ev.networks (
    network_id INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    name VARCHAR(100) NOT NULL,
    website VARCHAR(255)
);

```

![networks_dbeaver](screenshots/networks_dbeaver.png)

Create the second table — users

![users_drawdb](screenshots/users_drawdb.png)

```sql

CREATE TABLE ev.users (
    user_id INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    full_name VARCHAR(150) NOT NULL,
    email VARCHAR(255) NOT NULL UNIQUE,
    phone VARCHAR(30),
    password_hash VARCHAR(255) NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

```

![users_dbeaver](screenshots/users_dbeaver.png)



Create the third table — stations

![stations_drawdb](screenshots/stations_drawdb.png)


Corresponding PostgreSQL DDL
```sql

CREATE TABLE ev.stations (
    station_id INTEGER
        GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    network_id INTEGER NOT NULL,

    name VARCHAR(150) NOT NULL,
    address_line VARCHAR(255) NOT NULL,
    city VARCHAR(100) NOT NULL,
    country VARCHAR(100) NOT NULL,

    latitude NUMERIC(9,6) NOT NULL,
    longitude NUMERIC(9,6) NOT NULL,

    opening_hours VARCHAR(100) NOT NULL,
    price_per_kwh NUMERIC(10,3) NOT NULL,
    phone VARCHAR(30),

    CONSTRAINT fk_stations_network
        FOREIGN KEY (network_id)
        REFERENCES ev.networks(network_id)
        ON DELETE RESTRICT,

    CONSTRAINT chk_stations_latitude
        CHECK (latitude BETWEEN -90 AND 90),

    CONSTRAINT chk_stations_longitude
        CHECK (longitude BETWEEN -180 AND 180),

    CONSTRAINT chk_stations_price
        CHECK (price_per_kwh >= 0)
);

```

Create an index on the foreign key

```sql

CREATE INDEX idx_stations_network_id
ON ev.stations(network_id);

```
![stations_dbeaver](screenshots/stations_dbeaver.png)



I will run all the rest of the tables in one script:

```sql
-- EV Charging physical model. Run once as a complete script.
-- Load sessions and payments in the SAME transaction (deferred constraint).
BEGIN;
CREATE SCHEMA IF NOT EXISTS ev;
SET search_path TO ev, public;

CREATE TABLE ev.chargers (
    charger_id INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    station_id INTEGER NOT NULL,
    connector_type VARCHAR(20) NOT NULL CHECK (connector_type IN ('CCS', 'CHAdeMO', 'Type 2', 'NACS')),
    max_power_kw NUMERIC(8,2) NOT NULL CHECK (max_power_kw > 0),
    status VARCHAR(20) NOT NULL CHECK (status IN ('Available', 'Occupied', 'Out of Service')),
    CONSTRAINT fk_chargers_station_id FOREIGN KEY (station_id) REFERENCES ev.stations(station_id) ON DELETE RESTRICT
);
CREATE INDEX idx_chargers_station_id ON ev.chargers (station_id);

CREATE TABLE ev.vehicles (
    vehicle_id INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    user_id INTEGER NOT NULL,
    make VARCHAR(100) NOT NULL,
    model VARCHAR(100) NOT NULL,
    model_year INTEGER NOT NULL CHECK (model_year > 0),
    connector_type VARCHAR(20) NOT NULL CHECK (connector_type IN ('CCS', 'CHAdeMO', 'Type 2', 'NACS')),
    battery_kwh NUMERIC(10,3) NOT NULL CHECK (battery_kwh > 0),
    CONSTRAINT fk_vehicles_user_id FOREIGN KEY (user_id) REFERENCES ev.users(user_id) ON DELETE RESTRICT
);
CREATE INDEX idx_vehicles_user_id ON ev.vehicles (user_id);

CREATE TABLE ev.reservations (
    reservation_id INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    user_id INTEGER NOT NULL,
    vehicle_id INTEGER NOT NULL,
    charger_id INTEGER NOT NULL,
    start_time TIMESTAMPTZ NOT NULL,
    end_time TIMESTAMPTZ NOT NULL CHECK (end_time > start_time),
    status VARCHAR(20) NOT NULL CHECK (status IN ('Confirmed', 'Completed', 'Cancelled', 'No Show')),
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT fk_reservations_user_id FOREIGN KEY (user_id) REFERENCES ev.users(user_id) ON DELETE RESTRICT,
    CONSTRAINT fk_reservations_vehicle_id FOREIGN KEY (vehicle_id) REFERENCES ev.vehicles(vehicle_id) ON DELETE RESTRICT,
    CONSTRAINT fk_reservations_charger_id FOREIGN KEY (charger_id) REFERENCES ev.chargers(charger_id) ON DELETE RESTRICT
);
CREATE INDEX idx_reservations_user_id ON ev.reservations (user_id);
CREATE INDEX idx_reservations_vehicle_id ON ev.reservations (vehicle_id);
CREATE INDEX idx_reservations_charger_id ON ev.reservations (charger_id);

CREATE TABLE ev.charging_sessions (
    session_id INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    user_id INTEGER NOT NULL,
    vehicle_id INTEGER NOT NULL,
    charger_id INTEGER NOT NULL,
    reservation_id INTEGER UNIQUE,
    start_time TIMESTAMPTZ NOT NULL,
    end_time TIMESTAMPTZ CHECK (end_time > start_time),
    energy_kwh NUMERIC(12,3) NOT NULL CHECK (energy_kwh >= 0),
    price_per_kwh NUMERIC(10,3) NOT NULL CHECK (price_per_kwh >= 0),
    total_cost NUMERIC(12,2) NOT NULL CHECK (total_cost >= 0 AND total_cost = round(energy_kwh * price_per_kwh, 2)),
    status VARCHAR(20) NOT NULL CHECK (status IN ('In Progress', 'Completed', 'Interrupted')),
    CONSTRAINT fk_charging_sessions_user_id FOREIGN KEY (user_id) REFERENCES ev.users(user_id) ON DELETE RESTRICT,
    CONSTRAINT fk_charging_sessions_vehicle_id FOREIGN KEY (vehicle_id) REFERENCES ev.vehicles(vehicle_id) ON DELETE RESTRICT,
    CONSTRAINT fk_charging_sessions_charger_id FOREIGN KEY (charger_id) REFERENCES ev.chargers(charger_id) ON DELETE RESTRICT,
    CONSTRAINT fk_charging_sessions_reservation_id FOREIGN KEY (reservation_id) REFERENCES ev.reservations(reservation_id) ON DELETE RESTRICT
);
CREATE INDEX idx_charging_sessions_user_id ON ev.charging_sessions (user_id);
CREATE INDEX idx_charging_sessions_vehicle_id ON ev.charging_sessions (vehicle_id);
CREATE INDEX idx_charging_sessions_charger_id ON ev.charging_sessions (charger_id);

CREATE TABLE ev.payments (
    payment_id INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    session_id INTEGER NOT NULL UNIQUE,
    method VARCHAR(20) NOT NULL CHECK (method IN ('Credit Card', 'Debit Card', 'Mobile Wallet')),
    amount NUMERIC(12,2) NOT NULL CHECK (amount >= 0),
    status VARCHAR(20) NOT NULL CHECK (status IN ('Pending', 'Paid', 'Failed', 'Refunded')),
    transaction_reference VARCHAR(255),
    paid_at TIMESTAMPTZ,
    CONSTRAINT fk_payments_session_id FOREIGN KEY (session_id) REFERENCES ev.charging_sessions(session_id) ON DELETE RESTRICT
);


CREATE TABLE ev.station_reviews (
    review_id INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    user_id INTEGER NOT NULL,
    station_id INTEGER NOT NULL,
    rating INTEGER NOT NULL CHECK (rating BETWEEN 1 AND 5),
    comment TEXT,
    review_date TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT fk_station_reviews_user_id FOREIGN KEY (user_id) REFERENCES ev.users(user_id) ON DELETE RESTRICT,
    CONSTRAINT fk_station_reviews_station_id FOREIGN KEY (station_id) REFERENCES ev.stations(station_id) ON DELETE RESTRICT,
    CONSTRAINT uq_station_reviews_user_id_station_id UNIQUE (user_id, station_id)
);
CREATE INDEX idx_station_reviews_user_id ON ev.station_reviews (user_id);
CREATE INDEX idx_station_reviews_station_id ON ev.station_reviews (station_id);

CREATE TABLE ev.trips (
    trip_id INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    user_id INTEGER NOT NULL,
    vehicle_id INTEGER NOT NULL,
    origin VARCHAR(255) NOT NULL,
    destination VARCHAR(255) NOT NULL,
    departure_time TIMESTAMPTZ NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT fk_trips_user_id FOREIGN KEY (user_id) REFERENCES ev.users(user_id) ON DELETE RESTRICT,
    CONSTRAINT fk_trips_vehicle_id FOREIGN KEY (vehicle_id) REFERENCES ev.vehicles(vehicle_id) ON DELETE RESTRICT
);
CREATE INDEX idx_trips_user_id ON ev.trips (user_id);
CREATE INDEX idx_trips_vehicle_id ON ev.trips (vehicle_id);

CREATE TABLE ev.trip_stops (
    trip_id INTEGER NOT NULL,
    stop_number INTEGER NOT NULL CHECK (stop_number > 0),
    station_id INTEGER NOT NULL,
    planned_arrival TIMESTAMPTZ NOT NULL,
    PRIMARY KEY (trip_id, stop_number),
    CONSTRAINT fk_trip_stops_trip_id FOREIGN KEY (trip_id) REFERENCES ev.trips(trip_id) ON DELETE RESTRICT,
    CONSTRAINT fk_trip_stops_station_id FOREIGN KEY (station_id) REFERENCES ev.stations(station_id) ON DELETE RESTRICT
);
CREATE INDEX idx_trip_stops_station_id ON ev.trip_stops (station_id);

-- Cross-row temporal rules (not represented by drawDB).
CREATE EXTENSION IF NOT EXISTS btree_gist;
ALTER TABLE ev.reservations ADD CONSTRAINT no_overlapping_reservations
    EXCLUDE USING gist (charger_id WITH =, tstzrange(start_time, end_time, '[)') WITH &&)
    WHERE (status IN ('Confirmed', 'Completed'));
ALTER TABLE ev.charging_sessions ADD CONSTRAINT no_overlapping_charger_sessions
    EXCLUDE USING gist (charger_id WITH =, tstzrange(start_time, end_time, '[)') WITH &&);
ALTER TABLE ev.charging_sessions ADD CONSTRAINT no_overlapping_vehicle_sessions
    EXCLUDE USING gist (vehicle_id WITH =, tstzrange(start_time, end_time, '[)') WITH &&);
-- Ensure vehicle belongs to the user on every relevant row.
ALTER TABLE ev.vehicles ADD CONSTRAINT uq_vehicle_owner UNIQUE (vehicle_id, user_id);
ALTER TABLE ev.reservations ADD CONSTRAINT fk_reservations_vehicle_owner FOREIGN KEY (vehicle_id, user_id) REFERENCES ev.vehicles(vehicle_id, user_id);
ALTER TABLE ev.charging_sessions ADD CONSTRAINT fk_charging_sessions_vehicle_owner FOREIGN KEY (vehicle_id, user_id) REFERENCES ev.vehicles(vehicle_id, user_id);
ALTER TABLE ev.trips ADD CONSTRAINT fk_trips_vehicle_owner FOREIGN KEY (vehicle_id, user_id) REFERENCES ev.vehicles(vehicle_id, user_id);
-- A linked session must match the reservation's user, vehicle and charger.
ALTER TABLE ev.reservations ADD CONSTRAINT uq_reservation_details UNIQUE (reservation_id, user_id, vehicle_id, charger_id);
ALTER TABLE ev.charging_sessions ADD CONSTRAINT fk_session_reservation_details FOREIGN KEY (reservation_id, user_id, vehicle_id, charger_id) REFERENCES ev.reservations(reservation_id, user_id, vehicle_id, charger_id);
-- Cross-table connector compatibility at session insertion/update.
CREATE FUNCTION ev.check_session_connector() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM ev.vehicles v CROSS JOIN ev.chargers c
                   WHERE v.vehicle_id = NEW.vehicle_id AND c.charger_id = NEW.charger_id
                     AND v.connector_type = c.connector_type) THEN
        RAISE EXCEPTION 'Vehicle and charger connectors must match';
    END IF;
    RETURN NEW;
END;
$$;
CREATE TRIGGER trg_session_connector BEFORE INSERT OR UPDATE OF vehicle_id, charger_id ON ev.charging_sessions
FOR EACH ROW EXECUTE FUNCTION ev.check_session_connector();
-- Every session must have exactly one payment by transaction commit.
CREATE FUNCTION ev.check_session_payment() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE sid integer;
BEGIN
    IF TG_TABLE_NAME = 'charging_sessions' THEN
        sid := NEW.session_id;
    ELSE
        sid := OLD.session_id;
    END IF;
    IF EXISTS (SELECT 1 FROM ev.charging_sessions WHERE session_id = sid)
       AND NOT EXISTS (SELECT 1 FROM ev.payments WHERE session_id = sid) THEN
        RAISE EXCEPTION 'Session % requires a payment', sid;
    END IF;
    RETURN NULL;
END;
$$;
CREATE CONSTRAINT TRIGGER trg_session_payment AFTER INSERT ON ev.charging_sessions
DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION ev.check_session_payment();
CREATE CONSTRAINT TRIGGER trg_payment_removed AFTER DELETE OR UPDATE OF session_id ON ev.payments
DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION ev.check_session_payment();

COMMIT;


```

![all_the_rest_of_the_tables_dbeaver](screenshots/all_the_rest_of_the_tables_dbeaver.png)


![physical_data_model](screenshots/physical_data_model.png)



Export the PostgreSQL DDL from drawDB

![drawdb_export_sql](screenshots/drawdb_export_sql.png)

Verify the physical database

```sql

SELECT COUNT(*) AS total_tables
FROM information_schema.tables
WHERE table_schema = 'ev'
  AND table_type = 'BASE TABLE';

```

Output: 11


Verify the constraints

```sql
SELECT
    table_name,
    constraint_type,
    constraint_name
FROM information_schema.table_constraints
WHERE table_schema = 'ev'
ORDER BY table_name, constraint_type;

```

Verify the indexes

```sql
SELECT
    tablename,
    indexname,
    indexdef
FROM pg_indexes
WHERE schemaname = 'ev'
ORDER BY tablename, indexname;

```

Verify the btree_gist extension

```sql
SELECT extname, extversion
FROM pg_extension
WHERE extname = 'btree_gist';

```



# Load and Validate the Data.

Now that the physical tables exist, we need to populate them with the 11 CSV files provided.

Load all 11 CSV files and reset identity sequences

```sql

BEGIN;
SET LOCAL TIME ZONE 'Europe/Istanbul';
DO $$ DECLARE t text; n bigint; BEGIN
  FOREACH t IN ARRAY ARRAY['networks','users','stations','vehicles','chargers','reservations','charging_sessions','payments','station_reviews','trips','trip_stops'] LOOP
    EXECUTE format('SELECT count(*) FROM ev.%I', t) INTO n;
    IF n <> 0 THEN RAISE EXCEPTION 'Table % is not empty', t; END IF;
  END LOOP;
END $$;

COPY ev.networks (network_id, name, website) FROM '/data/networks.csv' WITH (FORMAT CSV, HEADER TRUE);
COPY ev.users (user_id, full_name, email, phone, password_hash, created_at) FROM '/data/users.csv' WITH (FORMAT CSV, HEADER TRUE);
COPY ev.stations (station_id, network_id, name, address_line, city, country, latitude, longitude, opening_hours, price_per_kwh, phone) FROM '/data/stations.csv' WITH (FORMAT CSV, HEADER TRUE);
COPY ev.vehicles (vehicle_id, user_id, make, model, model_year, connector_type, battery_kwh) FROM '/data/vehicles.csv' WITH (FORMAT CSV, HEADER TRUE);
COPY ev.chargers (charger_id, station_id, connector_type, max_power_kw, status) FROM '/data/chargers.csv' WITH (FORMAT CSV, HEADER TRUE);
COPY ev.reservations (reservation_id, user_id, vehicle_id, charger_id, start_time, end_time, status, created_at) FROM '/data/reservations.csv' WITH (FORMAT CSV, HEADER TRUE);
COPY ev.charging_sessions (session_id, user_id, vehicle_id, charger_id, reservation_id, start_time, end_time, energy_kwh, price_per_kwh, total_cost, status) FROM '/data/charging_sessions.csv' WITH (FORMAT CSV, HEADER TRUE);
COPY ev.payments (payment_id, session_id, method, amount, status, transaction_reference, paid_at) FROM '/data/payments.csv' WITH (FORMAT CSV, HEADER TRUE);
COPY ev.station_reviews (review_id, user_id, station_id, rating, comment, review_date) FROM '/data/station_reviews.csv' WITH (FORMAT CSV, HEADER TRUE);
COPY ev.trips (trip_id, user_id, vehicle_id, origin, destination, departure_time, created_at) FROM '/data/trips.csv' WITH (FORMAT CSV, HEADER TRUE);
COPY ev.trip_stops (trip_id, stop_number, station_id, planned_arrival) FROM '/data/trip_stops.csv' WITH (FORMAT CSV, HEADER TRUE);

-- Validate deferred payment constraints before resetting sequences.
SET CONSTRAINTS ALL IMMEDIATE;
SELECT setval(pg_get_serial_sequence('ev.networks', 'network_id'), (SELECT MAX(network_id) FROM ev.networks));
SELECT setval(pg_get_serial_sequence('ev.users', 'user_id'), (SELECT MAX(user_id) FROM ev.users));
SELECT setval(pg_get_serial_sequence('ev.stations', 'station_id'), (SELECT MAX(station_id) FROM ev.stations));
SELECT setval(pg_get_serial_sequence('ev.vehicles', 'vehicle_id'), (SELECT MAX(vehicle_id) FROM ev.vehicles));
SELECT setval(pg_get_serial_sequence('ev.chargers', 'charger_id'), (SELECT MAX(charger_id) FROM ev.chargers));
SELECT setval(pg_get_serial_sequence('ev.reservations', 'reservation_id'), (SELECT MAX(reservation_id) FROM ev.reservations));
SELECT setval(pg_get_serial_sequence('ev.charging_sessions', 'session_id'), (SELECT MAX(session_id) FROM ev.charging_sessions));
SELECT setval(pg_get_serial_sequence('ev.payments', 'payment_id'), (SELECT MAX(payment_id) FROM ev.payments));
SELECT setval(pg_get_serial_sequence('ev.station_reviews', 'review_id'), (SELECT MAX(review_id) FROM ev.station_reviews));
SELECT setval(pg_get_serial_sequence('ev.trips', 'trip_id'), (SELECT MAX(trip_id) FROM ev.trips));
COMMIT;


```




Verify that CSV files are accessible

```bash

docker exec -it ev_postgresql ls -lh /data

```

![verify_csv_files_accessible](screenshots/verify_csv_files_accessible.png)



Execute the data loading script

```bash

docker exec -i ev_postgresql psql \
  -U train \
  -d evdb \
  -v ON_ERROR_STOP=1 \
  < sql/load_data.sql

```

![execute_data_loading_scripts](screenshots/execute_data_loading_scripts.png)
![execute_data_loading_scripts_](screenshots/execute_data_loading_scripts_.png)


Verify the loaded data in DBeaver

![verify_data_loaded_in_dbeaver](screenshots/verify_data_loaded_in_dbeaver.png)


Validate business rules


Validate business rules, row counts and financial totals


```sql

SET TIME ZONE 'Europe/Istanbul';

SELECT 'networks' AS table_name, 3 AS expected, COUNT(*) AS actual, COUNT(*) = 3 AS ok FROM ev.networks
UNION ALL
SELECT 'users' AS table_name, 30 AS expected, COUNT(*) AS actual, COUNT(*) = 30 AS ok FROM ev.users
UNION ALL
SELECT 'stations' AS table_name, 12 AS expected, COUNT(*) AS actual, COUNT(*) = 12 AS ok FROM ev.stations
UNION ALL
SELECT 'vehicles' AS table_name, 40 AS expected, COUNT(*) AS actual, COUNT(*) = 40 AS ok FROM ev.vehicles
UNION ALL
SELECT 'chargers' AS table_name, 36 AS expected, COUNT(*) AS actual, COUNT(*) = 36 AS ok FROM ev.chargers
UNION ALL
SELECT 'reservations' AS table_name, 698 AS expected, COUNT(*) AS actual, COUNT(*) = 698 AS ok FROM ev.reservations
UNION ALL
SELECT 'charging_sessions' AS table_name, 2234 AS expected, COUNT(*) AS actual, COUNT(*) = 2234 AS ok FROM ev.charging_sessions
UNION ALL
SELECT 'payments' AS table_name, 2234 AS expected, COUNT(*) AS actual, COUNT(*) = 2234 AS ok FROM ev.payments
UNION ALL
SELECT 'station_reviews' AS table_name, 140 AS expected, COUNT(*) AS actual, COUNT(*) = 140 AS ok FROM ev.station_reviews
UNION ALL
SELECT 'trips' AS table_name, 20 AS expected, COUNT(*) AS actual, COUNT(*) = 20 AS ok FROM ev.trips
UNION ALL
SELECT 'trip_stops' AS table_name, 41 AS expected, COUNT(*) AS actual, COUNT(*) = 41 AS ok FROM ev.trip_stops;

-- charger overlaps (expected zero rows)
SELECT a.session_id, b.session_id FROM ev.charging_sessions a JOIN ev.charging_sessions b ON a.charger_id=b.charger_id AND a.session_id<b.session_id WHERE tstzrange(a.start_time,a.end_time,'[)') && tstzrange(b.start_time,b.end_time,'[)');

-- vehicle overlaps (expected zero rows)
SELECT a.session_id, b.session_id FROM ev.charging_sessions a JOIN ev.charging_sessions b ON a.vehicle_id=b.vehicle_id AND a.session_id<b.session_id WHERE tstzrange(a.start_time,a.end_time,'[)') && tstzrange(b.start_time,b.end_time,'[)');

-- reservation overlaps (expected zero rows)
SELECT a.reservation_id,b.reservation_id FROM ev.reservations a JOIN ev.reservations b ON a.charger_id=b.charger_id AND a.reservation_id<b.reservation_id WHERE a.status IN ('Confirmed','Completed') AND b.status IN ('Confirmed','Completed') AND tstzrange(a.start_time,a.end_time,'[)') && tstzrange(b.start_time,b.end_time,'[)');

-- connector mismatch (expected zero rows)
SELECT s.session_id FROM ev.charging_sessions s JOIN ev.vehicles v USING(vehicle_id) JOIN ev.chargers c USING(charger_id) WHERE v.connector_type<>c.connector_type;

-- session time (expected zero rows)
SELECT session_id FROM ev.charging_sessions WHERE end_time<=start_time OR (status IN ('Completed','Interrupted') AND end_time IS NULL);

-- reservation time (expected zero rows)
SELECT reservation_id FROM ev.reservations WHERE end_time<=start_time;

-- cost mismatch (expected zero rows)
SELECT session_id FROM ev.charging_sessions WHERE total_cost<>round(energy_kwh*price_per_kwh,2);

-- payment count (expected zero rows)
SELECT s.session_id FROM ev.charging_sessions s LEFT JOIN ev.payments p USING(session_id) GROUP BY s.session_id HAVING count(p.payment_id)<>1;

-- review duplicate (expected zero rows)
SELECT user_id,station_id FROM ev.station_reviews GROUP BY user_id,station_id HAVING count(*)>1;

-- rating range (expected zero rows)
SELECT review_id FROM ev.station_reviews WHERE rating NOT BETWEEN 1 AND 5;

-- email duplicate (expected zero rows)
SELECT email FROM ev.users GROUP BY email HAVING count(*)>1;

-- reservation details (expected zero rows)
SELECT s.session_id FROM ev.charging_sessions s JOIN ev.reservations r USING(reservation_id) WHERE (s.user_id,s.vehicle_id,s.charger_id) IS DISTINCT FROM (r.user_id,r.vehicle_id,r.charger_id);

-- reservation reuse (expected zero rows)
SELECT reservation_id FROM ev.charging_sessions WHERE reservation_id IS NOT NULL GROUP BY reservation_id HAVING count(*)>1;

-- stop order (expected zero rows)
SELECT trip_id FROM ev.trip_stops GROUP BY trip_id HAVING min(stop_number)<>1 OR max(stop_number)<>count(*);

-- snapshot price mismatch (initial load only) (expected zero rows)
SELECT s.session_id FROM ev.charging_sessions s JOIN ev.chargers c USING(charger_id) JOIN ev.stations st USING(station_id) WHERE s.price_per_kwh<>st.price_per_kwh;

-- paid amount mismatch (expected zero rows)
SELECT p.payment_id FROM ev.payments p JOIN ev.charging_sessions s USING(session_id) WHERE p.status='Paid' AND p.amount<>s.total_cost;

-- reservations ownership (expected zero rows)
SELECT x.* FROM ev.reservations x JOIN ev.vehicles v USING(vehicle_id) WHERE x.user_id<>v.user_id;

-- charging_sessions ownership (expected zero rows)
SELECT x.* FROM ev.charging_sessions x JOIN ev.vehicles v USING(vehicle_id) WHERE x.user_id<>v.user_id;

-- trips ownership (expected zero rows)
SELECT x.* FROM ev.trips x JOIN ev.vehicles v USING(vehicle_id) WHERE x.user_id<>v.user_id;

-- Control totals
SELECT COUNT(*) AS sessions, SUM(energy_kwh) AS energy_kwh, SUM(total_cost) AS total_cost, (SELECT SUM(amount) FROM ev.payments WHERE status='Paid') AS paid_amount FROM ev.charging_sessions;


```

![validate_business_rules](screenshots/validate_business_rules.png)


Reconcile control totals

```sql

SELECT
    COUNT(*) AS sessions,
    SUM(energy_kwh) AS energy_kwh,
    SUM(total_cost) AS total_cost,
    (
        SELECT SUM(amount)
        FROM ev.payments
        WHERE status = 'Paid'
    ) AS paid_amount
FROM ev.charging_sessions;

```

![reconcile_control_totals](screenshots/reconcile_control_totals.png)



# Dimensional Data Modeling (Data Warehouse)


One row in the charging session fact table represents one charging session of one vehicle at one charger, including its associated payment information.

Identify the fact and dimension tables

```table
Table	                    Category	Purpose
fact_charging_session	    Fact	Charging session measurements
dim_user	            Dimension	User information
dim_vehicle	            Dimension	Vehicle characteristics
dim_station	            Dimension	Station, network and historical prices
dim_charger	            Dimension	Connector type and charging power
dim_date	            Dimension	Calendar information
dim_time	            Dimension	Hour and minute information
dim_payment_method	    Dimension	Payment methods
dim_status	            Dimension	Session and payment statuses
```


Define the fact table measures

```table
Measure	           Data type	        Aggregation
energy_kwh	   NUMERIC(12,3)	SUM, AVG
price_per_kwh	   NUMERIC(10,3)	AVG, weighted AVG
total_cost	   NUMERIC(12,2)	SUM, AVG
duration_minutes   NUMERIC(12,3)	SUM, AVG
payment_amount	   NUMERIC(12,2)	SUM
revenue	           NUMERIC(12,2)	SUM

```

Define dimension history management

```table
Dimension	         History management
dim_user	         SCD Type 1
dim_vehicle	         SCD Type 1
dim_station	         SCD Type 2
dim_charger	         SCD Type 1
dim_date	         Static
dim_time	         Static
dim_payment_method	 Static lookup
dim_status	         Junk dimension

```

![star_schema_diagram](screenshots/star_schema_diagram.png)

Create the data warehouse schema

```sql
CREATE SCHEMA IF NOT EXISTS ev_dwh;
```
Verify the schema:

```sql
SELECT schema_name
FROM information_schema.schemata
WHERE schema_name IN ('ev', 'ev_dwh')
ORDER BY schema_name;
```

![verify_ev_dwh_schema](screenshots/verify_ev_dwh_schema.png)



Create the complete DWH physical model in drawDB

![dwh_physical_model_drawdb](screenshots/dwh_physical_model_drawdb.png)


Create the warehouse tables in PostgreSQL


create_dwh.sql

```sql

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


```


```bash

docker exec -i ev_postgresql psql \
  -U train \
  -d evdb \
  -v ON_ERROR_STOP=1 \
  < sql/create_dwh.sql

```

![create_dwh](screenshots/create_dwh.png)


Verify the warehouse tables

```sql
SELECT table_name
FROM information_schema.tables
WHERE table_schema = 'ev_dwh'
  AND table_type = 'BASE TABLE'
ORDER BY table_name;

```
![verify_dwh_tables](screenshots/verify_dwh_tables.png)


Verify table count

```sql
SELECT COUNT(*) AS total_tables
FROM information_schema.tables
WHERE table_schema = 'ev_dwh'
  AND table_type = 'BASE TABLE';

```


Verify warehouse constraints

```sql
SELECT
    table_name,
    constraint_type,
    constraint_name
FROM information_schema.table_constraints
WHERE table_schema = 'ev_dwh'
ORDER BY table_name, constraint_type;

```

Verify the empty warehouse

```sql

SELECT COUNT(*)
FROM ev_dwh.fact_charging_session;

```



ETL and SCD Type 2

We will transfer data from our operational database to our analytical data warehouse using SQL.

Execute the initial ETL script

```bash
docker exec -i ev_postgresql psql \
  -U train \
  -d evdb \
  -v ON_ERROR_STOP=1 \
  < sql/07_etl.sql

```

![etl_sql](screenshots/etl_sql.png)


Verify the loaded warehouse tables

![verify_loaded_dwh_tables](screenshots/verify_loaded_dwh_tables.png)


```sql
-- Source-to-target reconciliation, before and after the demonstration.
WITH src AS (
 SELECT count(*)::numeric AS sessions,sum(s.energy_kwh) AS energy,sum(s.total_cost) AS cost,
 sum(CASE WHEN p.status='Paid' THEN s.total_cost ELSE 0 END) AS revenue,
 sum(CASE WHEN p.status='Paid' THEN p.amount ELSE 0 END) AS paid_amount
 FROM ev.charging_sessions s JOIN ev.payments p USING(session_id)
), dst AS (
 SELECT count(*)::numeric AS sessions,sum(f.energy_kwh) AS energy,sum(f.total_cost) AS cost,sum(f.revenue) AS revenue,
 sum(CASE WHEN d.payment_status='Paid' THEN f.payment_amount ELSE 0 END) AS paid_amount
 FROM ev_dwh.fact_charging_session f JOIN ev_dwh.dim_status d USING(status_sk)
)
SELECT v.measure,v.source_value,v.dwh_value,v.source_value=v.dwh_value AS ok
FROM src CROSS JOIN dst CROSS JOIN LATERAL (VALUES
 ('Sessions',src.sessions,dst.sessions),('Energy (kWh)',src.energy,dst.energy),('Total cost (TRY)',src.cost,dst.cost),
 ('Revenue (TRY)',src.revenue,dst.revenue),('Paid amount (TRY)',src.paid_amount,dst.paid_amount)
) v(measure,source_value,dwh_value);

SELECT d.station_nk,d.station_name,d.station_sk,d.price_per_kwh,d.valid_from,d.valid_to,d.is_current,count(f.session_id) AS sessions
FROM ev_dwh.dim_station d LEFT JOIN ev_dwh.fact_charging_session f USING(station_sk)
WHERE d.station_nk=1 GROUP BY d.station_sk ORDER BY d.valid_from;

-- Historical station validity and billed price: expected zero rows.
SELECT f.session_id FROM ev_dwh.fact_charging_session f
JOIN ev.charging_sessions s USING(session_id) JOIN ev.chargers c ON c.charger_id=s.charger_id
JOIN ev_dwh.dim_station d USING(station_sk)
WHERE d.station_nk<>c.station_id OR s.start_time<d.valid_from OR s.start_time>=d.valid_to OR s.price_per_kwh<>d.price_per_kwh;


```

![initial_source_to_target_reconciliation](screenshots/initial_source_to_target_reconciliation.png)



Execute the demonstration script

```bash
docker exec -i ev_postgresql psql \
  -U train \
  -d evdb \
  -v ON_ERROR_STOP=1 \
  < sql/09_scd_type2_demo.sql

```

![09_scd_type2_demo](screenshots/09_scd_type2_demo.png)



# Analytical Queries


Sessions, energy and revenue per network and month

![network_and_month](screenshots/network_and_month.png)


Busiest hours of the day

![busiest_hours_of_the_day](screenshots/busiest_hours_of_the_day.png)


Average session duration and energy per connector type

![avg_session_duration_and_energy_per_connectory_type](screenshots/avg_session_duration_and_energy_per_connectory_type.png)

Best stations by revenue

![best_stations_by_revenue](screenshots/best_stations_by_revenue.png)

Weekend vs. weekday usage

![weekend_vs_weekday](screenshots/weekend_vs_weekday.png)


Payment failure rate per payment method

![payment_failure_rate_per_payment_method](screenshots/payment_failure_rate_per_payment_method.png)

Final warehouse verification

![final_warehouse_verification](screenshots/final_warehouse_verification.png)


## Creating zip for the homework

```bash

zip -r ev_charging_data_modeling_Murad_Farajov.zip ev_charging_data_modeling \
  -x "ev_charging_data_modeling/.venv/*"

```

![create_zip](screenshots/create_zip.png)
