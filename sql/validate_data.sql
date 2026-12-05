-- Task 4: run after successful import.
SET TIME ZONE 'Europe/Istanbul';
-- Row counts: expected vs actual.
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
