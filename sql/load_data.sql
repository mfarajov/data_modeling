-- Task 4: run once on empty tables, as a complete script.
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
