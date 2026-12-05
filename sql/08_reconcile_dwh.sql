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
