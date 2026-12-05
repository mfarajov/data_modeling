
-- 1. Network and month
SELECT s.network_name, d.year, d.month_number,
       COUNT(*) AS sessions, SUM(f.energy_kwh) AS energy_kwh,
       SUM(f.revenue) AS revenue_try
FROM ev_dwh.fact_charging_session f
JOIN ev_dwh.dim_station s USING (station_sk)
JOIN ev_dwh.dim_date d USING (date_key)
GROUP BY s.network_name, d.year, d.month_number
ORDER BY d.year, d.month_number, revenue_try DESC, s.network_name;

-- 2. Busiest start hours
SELECT t.hour_of_day, COUNT(*) AS sessions
FROM ev_dwh.fact_charging_session f
JOIN ev_dwh.dim_time t USING (time_key)
GROUP BY t.hour_of_day
ORDER BY sessions DESC, t.hour_of_day;

-- 3. Average duration and energy by connector
SELECT c.connector_type, COUNT(*) AS sessions,
       ROUND(AVG(f.duration_minutes), 2) AS avg_duration_minutes,
       ROUND(AVG(f.energy_kwh), 3) AS avg_energy_kwh
FROM ev_dwh.fact_charging_session f
JOIN ev_dwh.dim_charger c USING (charger_sk)
GROUP BY c.connector_type
ORDER BY c.connector_type;

-- 4. Station revenue, combining historical versions by natural key.
SELECT s.station_nk, cur.station_name, COUNT(*) AS sessions,
       SUM(f.revenue) AS revenue_try
FROM ev_dwh.fact_charging_session f
JOIN ev_dwh.dim_station s USING (station_sk)
JOIN ev_dwh.dim_station cur ON cur.station_nk=s.station_nk AND cur.is_current
GROUP BY s.station_nk, cur.station_name
ORDER BY revenue_try DESC, s.station_nk;

-- 5. Weekend versus weekday totals
SELECT CASE WHEN d.is_weekend THEN 'Weekend' ELSE 'Weekday' END AS day_type,
       COUNT(*) AS sessions, SUM(f.energy_kwh) AS energy_kwh,
       SUM(f.revenue) AS revenue_try
FROM ev_dwh.fact_charging_session f
JOIN ev_dwh.dim_date d USING (date_key)
GROUP BY d.is_weekend
ORDER BY d.is_weekend;

-- 6. Failed payments as a percentage of all payments per method
SELECT p.payment_method, COUNT(*) AS total_payments,
       COUNT(*) FILTER (WHERE s.payment_status='Failed') AS failed_payments,
       ROUND(100.0 * COUNT(*) FILTER (WHERE s.payment_status='Failed') / NULLIF(COUNT(*),0),2) AS failure_rate_pct
FROM ev_dwh.fact_charging_session f
JOIN ev_dwh.dim_payment_method p USING (payment_method_sk)
JOIN ev_dwh.dim_status s USING (status_sk)
GROUP BY p.payment_method
ORDER BY failure_rate_pct DESC, p.payment_method;
