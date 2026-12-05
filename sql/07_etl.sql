-- Task 6: repeatable SQL ETL. Run entire script in one connection.
BEGIN;
SET LOCAL TIME ZONE 'Europe/Istanbul';
-- Change this effective timestamp only when applying a new source snapshot.
CREATE TEMP TABLE etl_clock ON COMMIT DROP AS
SELECT TIMESTAMPTZ '2026-11-01 09:00:00+03' AS effective_at;

INSERT INTO ev_dwh.dim_date
(date_key, full_date, day_of_week, day_name, day_of_month, month_number, month_name, quarter, year, is_weekend)
SELECT to_char(d,'YYYYMMDD')::int, d::date, extract(isodow from d)::int,
       to_char(d,'FMDay'), extract(day from d)::int, extract(month from d)::int,
       to_char(d,'FMMonth'), extract(quarter from d)::int, extract(year from d)::int,
       extract(isodow from d) IN (6,7)
FROM generate_series(timestamp '2020-01-01', timestamp '2030-12-31', interval '1 day') AS g(d)
ON CONFLICT (date_key) DO NOTHING;

INSERT INTO ev_dwh.dim_time (time_key,hour_of_day,minute_of_hour)
SELECT (m/60)*100+m%60,m/60,m%60 FROM generate_series(0,1439) AS g(m)
ON CONFLICT (time_key) DO NOTHING;

INSERT INTO ev_dwh.dim_user (user_nk,full_name,created_at)
SELECT user_id,full_name,created_at FROM ev.users
ON CONFLICT (user_nk) DO UPDATE SET full_name=EXCLUDED.full_name,created_at=EXCLUDED.created_at;

INSERT INTO ev_dwh.dim_vehicle (vehicle_nk,make,model,model_year,connector_type,battery_kwh)
SELECT vehicle_id,make,model,model_year,connector_type,battery_kwh FROM ev.vehicles
ON CONFLICT (vehicle_nk) DO UPDATE SET make=EXCLUDED.make,model=EXCLUDED.model,
 model_year=EXCLUDED.model_year,connector_type=EXCLUDED.connector_type,battery_kwh=EXCLUDED.battery_kwh;

INSERT INTO ev_dwh.dim_charger (charger_nk,connector_type,max_power_kw)
SELECT charger_id,connector_type,max_power_kw FROM ev.chargers
ON CONFLICT (charger_nk) DO UPDATE SET connector_type=EXCLUDED.connector_type,max_power_kw=EXCLUDED.max_power_kw;

INSERT INTO ev_dwh.dim_payment_method (payment_method)
SELECT DISTINCT method FROM ev.payments ON CONFLICT (payment_method) DO NOTHING;

INSERT INTO ev_dwh.dim_status (session_status,payment_status)
SELECT DISTINCT s.status,p.status FROM ev.charging_sessions s JOIN ev.payments p USING(session_id)
ON CONFLICT (session_status,payment_status) DO NOTHING;

-- Take a snapshot of all tracked station attributes.
CREATE TEMP TABLE station_source ON COMMIT DROP AS
SELECT s.station_id AS station_nk,s.name AS station_name,s.network_id,n.name AS network_name,
 s.address_line,s.city,s.country,s.latitude,s.longitude,s.opening_hours,s.price_per_kwh
FROM ev.stations s JOIN ev.networks n USING(network_id);

-- First snapshot: assume original attributes apply from the start of the dataset.
-- Subsequent changes: close existing version only when a tracked attribute differs.
UPDATE ev_dwh.dim_station d SET valid_to=t.effective_at,is_current=false
FROM station_source s CROSS JOIN etl_clock t
WHERE d.station_nk=s.station_nk AND d.is_current
AND ROW(d.station_name,d.network_id,d.network_name,d.address_line,d.city,d.country,d.latitude,d.longitude,d.opening_hours,d.price_per_kwh)
 IS DISTINCT FROM ROW(s.station_name,s.network_id,s.network_name,s.address_line,s.city,s.country,s.latitude,s.longitude,s.opening_hours,s.price_per_kwh);

INSERT INTO ev_dwh.dim_station
(station_nk,station_name,network_id,network_name,address_line,city,country,latitude,longitude,opening_hours,price_per_kwh,valid_from,valid_to,is_current)
SELECT s.station_nk,s.station_name,s.network_id,s.network_name,s.address_line,s.city,s.country,s.latitude,s.longitude,s.opening_hours,s.price_per_kwh,
 CASE WHEN EXISTS (SELECT 1 FROM ev_dwh.dim_station d WHERE d.station_nk=s.station_nk)
 THEN t.effective_at WHEN NOT EXISTS (SELECT 1 FROM ev_dwh.dim_station) THEN TIMESTAMPTZ '2026-08-01 00:00:00+03'
 ELSE t.effective_at END,NULL,true
FROM station_source s CROSS JOIN etl_clock t
WHERE NOT EXISTS (SELECT 1 FROM ev_dwh.dim_station d WHERE d.station_nk=s.station_nk AND d.is_current);

-- Fact staging: resolve historical station version at session start, never current-only.
CREATE TEMP TABLE fact_source ON COMMIT DROP AS
SELECT s.session_id,u.user_sk,v.vehicle_sk,st.station_sk,c.charger_sk,
 to_char(s.start_time,'YYYYMMDD')::int AS date_key,
 to_char(s.end_time,'YYYYMMDD')::int AS end_date_key,
 to_char(s.start_time,'HH24MI')::int AS time_key,
 ds.status_sk,pm.payment_method_sk,s.energy_kwh,s.price_per_kwh,s.total_cost,
 round(extract(epoch from (s.end_time-s.start_time))/60,3) AS duration_minutes,
 p.amount AS payment_amount,CASE WHEN p.status='Paid' THEN s.total_cost ELSE 0 END AS revenue
FROM ev.charging_sessions s JOIN ev.payments p USING(session_id)
JOIN ev.chargers oc USING(charger_id)
JOIN ev_dwh.dim_user u ON u.user_nk=s.user_id
JOIN ev_dwh.dim_vehicle v ON v.vehicle_nk=s.vehicle_id
JOIN ev_dwh.dim_charger c ON c.charger_nk=s.charger_id
JOIN ev_dwh.dim_station st ON st.station_nk=oc.station_id AND s.start_time>=st.valid_from
 AND (st.valid_to IS NULL OR s.start_time<st.valid_to)
JOIN ev_dwh.dim_status ds ON ds.session_status=s.status AND ds.payment_status=p.status
JOIN ev_dwh.dim_payment_method pm ON pm.payment_method=p.method;

-- Reject silent loss of sessions or incorrect historical price mapping.
DO $$ BEGIN
 IF (SELECT count(*) FROM fact_source) <> (SELECT count(*) FROM ev.charging_sessions) THEN
 RAISE EXCEPTION 'Fact lookup count mismatch'; END IF;
 IF EXISTS (SELECT 1 FROM fact_source f JOIN ev_dwh.dim_station d USING(station_sk) WHERE f.price_per_kwh<>d.price_per_kwh) THEN
 RAISE EXCEPTION 'Historical station price mismatch'; END IF;
END $$;

INSERT INTO ev_dwh.fact_charging_session
(session_id,user_sk,vehicle_sk,station_sk,charger_sk,date_key,end_date_key,time_key,status_sk,payment_method_sk,energy_kwh,price_per_kwh,total_cost,duration_minutes,payment_amount,revenue)
SELECT session_id,user_sk,vehicle_sk,station_sk,charger_sk,date_key,end_date_key,time_key,status_sk,payment_method_sk,energy_kwh,price_per_kwh,total_cost,duration_minutes,payment_amount,revenue FROM fact_source
ON CONFLICT (session_id) DO UPDATE SET
 user_sk=EXCLUDED.user_sk,vehicle_sk=EXCLUDED.vehicle_sk,station_sk=EXCLUDED.station_sk,charger_sk=EXCLUDED.charger_sk,
 date_key=EXCLUDED.date_key,end_date_key=EXCLUDED.end_date_key,time_key=EXCLUDED.time_key,status_sk=EXCLUDED.status_sk,
 payment_method_sk=EXCLUDED.payment_method_sk,energy_kwh=EXCLUDED.energy_kwh,price_per_kwh=EXCLUDED.price_per_kwh,
 total_cost=EXCLUDED.total_cost,duration_minutes=EXCLUDED.duration_minutes,payment_amount=EXCLUDED.payment_amount,revenue=EXCLUDED.revenue;

-- This exercise assumes source sessions are retained, not deleted.
DO $$ BEGIN
 IF EXISTS (SELECT 1 FROM ev_dwh.fact_charging_session f WHERE NOT EXISTS (SELECT 1 FROM ev.charging_sessions s WHERE s.session_id=f.session_id)) THEN
 RAISE EXCEPTION 'Unexpected warehouse-only sessions'; END IF;
END $$;
COMMIT;
