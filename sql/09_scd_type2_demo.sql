-- Run ONCE after successful initial ETL and reconciliation.
BEGIN;
SET LOCAL TIME ZONE 'Europe/Istanbul';
DO $$ BEGIN
 IF NOT EXISTS (SELECT 1 FROM ev_dwh.dim_station WHERE station_nk=1 AND is_current AND price_per_kwh=9.900)
 OR (SELECT count(*) FROM ev_dwh.fact_charging_session)<>2234 THEN
 RAISE EXCEPTION 'Initial ETL must be completed before demonstration'; END IF;
 IF (SELECT count(*) FROM ev.charging_sessions)<>2234 OR NOT EXISTS (SELECT 1 FROM ev.stations WHERE station_id=1 AND price_per_kwh=9.900) THEN
 RAISE EXCEPTION 'Source is not at original baseline; do not repeat demo'; END IF;
END $$;
UPDATE ev.stations SET price_per_kwh=11.400 WHERE station_id=1;
-- Session and payment in same transaction to satisfy deferred constraint.
WITH new_session AS (
 INSERT INTO ev.charging_sessions (user_id,vehicle_id,charger_id,reservation_id,start_time,end_time,energy_kwh,price_per_kwh,total_cost,status)
 VALUES (1,1,2,NULL,TIMESTAMPTZ '2026-11-01 10:00:00+03',TIMESTAMPTZ '2026-11-01 10:30:00+03',20.000,11.400,228.00,'Completed')
 RETURNING session_id,total_cost
)
INSERT INTO ev.payments (session_id,method,amount,status,transaction_reference,paid_at)
SELECT session_id,'Credit Card',total_cost,'Paid','SCD2-DEMO-20261101',TIMESTAMPTZ '2026-11-01 10:30:00+03' FROM new_session;
COMMIT;
-- Now rerun 07_etl.sql, then 08_reconcile_dwh.sql.
