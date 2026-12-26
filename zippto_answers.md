# Zippto Night Owl: answers

Cleaned data = delivered, non-test, de-duplicated orders, IST timestamps, 4 city names. “Since launch” = from 28 Sep 2026 00:00 IST. Night = 00:00 to 04:00 IST.

| # | Question | Answer | Query |
|---|---|---|---|
| 1 | Delivered orders after cleaning | **316,981** | Q1 |
| 2 | Net GMV by city since launch | **1. Bengaluru ₹32,123,771.74 · 2. Mumbai ₹29,164,027.49 · 3. Gurugram ₹17,017,372.66 · 4. Hyderabad ₹16,815,852.52** | Q2 |
| 3 | Night share of orders | **16.89%** (29,343 of 173,726) | Q3 |
| 4 | Average order value | **Night ₹475.08 · Day ₹575.30** | Q4 |
| 5 | On-time % | **Night 80.31% · Day 66.58%** | Q5 |
| 6 | Contribution margin per order | **Night −₹21.52 · Day ₹97.17** | Q6 |
| 7 | Most negative night margin per order | **Hyderabad, −₹52.14** (Gurugram is close at −₹50.65) | Q7 |
| 8 | Night repeat rate | **85.72%** (7,687 of 8,968) | Q8 |
| 9 | Refund rate | **Night 2.72% · Day 1.81%** | Q9 |
| 10 | Duplicate rows removed | **3,461** | Q10 |
| 11 | Raw rows stamped in UTC | **102,224** | Q11 |
| 12 | Night orders per assigned user | **Free delivery 0.7467 · Control 0.6501 · Lift +14.85%** | Q12 |

## Assumptions to state

- **Refunds and margin (Q6, Q7):** the cost sheet's net revenue formula leaves refunds out, so the answers above do too. Deducting them gives night −₹34.44 and day ₹86.76, with Hyderabad at −₹63.64.
- **Refund timing:** each refund is counted with its original order's date and time, not the refund row's.
- **Night store cost:** ₹2,300 × 16 night-enabled stores × 56 nights (28 Sep to 22 Nov).
- **Duplicates (Q10):** 3,461 counts extra copies of delivered, non-test orders only. Across all statuses, including test rows, it would be 3,702.

## Queries

```sql
-- 0. Cleaning (run this first). Engine: DuckDB, run from the folder with the data files.
CREATE OR REPLACE TABLE raw AS
SELECT *, regexp_replace(order_id,'-R$','') AS oid,
  CASE WHEN ends_with(created_at,'Z')
       THEN strptime(created_at,'%Y-%m-%dT%H:%M:%SZ') + INTERVAL '330 minutes'  -- UTC to IST
       ELSE strptime(created_at,'%Y-%m-%d %H:%M:%S') END AS ts,
  CASE lower(trim(city))
       WHEN 'bangalore' THEN 'Bengaluru' WHEN 'blr' THEN 'Bengaluru' WHEN 'bengaluru' THEN 'Bengaluru'
       WHEN 'bombay' THEN 'Mumbai' WHEN 'mumbai' THEN 'Mumbai'
       WHEN 'gurgaon' THEN 'Gurugram' WHEN 'gurugram' THEN 'Gurugram'
       WHEN 'hyd' THEN 'Hyderabad' WHEN 'hyderabad' THEN 'Hyderabad' END AS city_clean
FROM read_csv_auto('orders.csv', types={'created_at':'VARCHAR'});

-- one row per order and status
CREATE OR REPLACE TABLE dedup AS
SELECT * FROM raw QUALIFY row_number() OVER (PARTITION BY oid, status ORDER BY source_system) = 1;

CREATE OR REPLACE TABLE refunds AS
SELECT oid, -SUM(gmv) AS refunded FROM dedup WHERE status='REFUNDED' AND NOT is_test GROUP BY oid;

-- delivered, non-test orders; a refund takes the date and time of its parent order
CREATE OR REPLACE TABLE orders_clean AS
SELECT d.*, COALESCE(r.refunded,0) AS refunded,
  CASE WHEN hour(d.ts) < 4 THEN 'night' ELSE 'day' END AS period,
  d.ts >= TIMESTAMP '2026-09-28 00:00:00' AS since_launch
FROM dedup d LEFT JOIN refunds r USING (oid)
WHERE d.status='DELIVERED' AND NOT d.is_test;

-- Q1. Delivered orders after cleaning
SELECT COUNT(*) AS delivered_orders FROM orders_clean;

-- Q2. Net GMV by city since launch
SELECT rank() OVER (ORDER BY SUM(gmv-refunded) DESC) AS rnk, city_clean AS city,
  ROUND(SUM(gmv),2) AS gmv, ROUND(SUM(refunded),2) AS refunds, ROUND(SUM(gmv-refunded),2) AS net_gmv
FROM orders_clean WHERE since_launch GROUP BY city_clean ORDER BY rnk;

-- Q3. Night share of orders since launch
SELECT COUNT(*) FILTER (WHERE period='night') AS night_orders, COUNT(*) AS all_orders,
  ROUND(100.0*COUNT(*) FILTER (WHERE period='night')/COUNT(*),2) AS night_pct
FROM orders_clean WHERE since_launch;

-- Q4. Average order value since launch
SELECT period, ROUND(AVG(gmv),2) AS aov FROM orders_clean WHERE since_launch GROUP BY period ORDER BY period DESC;

-- Q5. On-time % since launch
SELECT period, ROUND(100.0*AVG((delivered_minutes<=promised_minutes)::INT),2) AS on_time_pct
FROM orders_clean WHERE since_launch GROUP BY period ORDER BY period DESC;

-- Q6. Contribution margin per order since launch
WITH nights AS (SELECT date_diff('day', DATE '2026-09-28', MAX(CAST(ts AS DATE)))+1 AS n
                FROM orders_clean WHERE period='night' AND since_launch),
store_cost AS (SELECT s.city, COUNT(*)*ANY_VALUE(n.n)*2300.0 AS cost
               FROM 'stores.csv' s CROSS JOIN nights n WHERE s.night_enabled GROUP BY s.city),
o AS (SELECT o.city_clean AS city, o.period,
        0.22*(o.gmv-o.discount) + o.delivery_fee - h.rider_cost_per_order - 7.0 AS cm, o.refunded
      FROM orders_clean o JOIN 'cost_rider_by_hour.csv' h ON h.hour = hour(o.ts)
      WHERE o.since_launch)
SELECT period, COUNT(*) AS orders,
  ROUND((SUM(cm) - CASE WHEN period='night' THEN (SELECT SUM(cost) FROM store_cost) ELSE 0 END)/COUNT(*),2) AS cm_per_order,
  ROUND((SUM(cm-refunded) - CASE WHEN period='night' THEN (SELECT SUM(cost) FROM store_cost) ELSE 0 END)/COUNT(*),2) AS cm_if_refunds_deducted
FROM o GROUP BY period ORDER BY period DESC;

-- Q7. City with the most negative night margin per order
WITH nights AS (SELECT date_diff('day', DATE '2026-09-28', MAX(CAST(ts AS DATE)))+1 AS n
                FROM orders_clean WHERE period='night' AND since_launch),
store_cost AS (SELECT s.city, COUNT(*)*ANY_VALUE(n.n)*2300.0 AS cost
               FROM 'stores.csv' s CROSS JOIN nights n WHERE s.night_enabled GROUP BY s.city),
o AS (SELECT o.city_clean AS city, o.period,
        0.22*(o.gmv-o.discount) + o.delivery_fee - h.rider_cost_per_order - 7.0 AS cm, o.refunded
      FROM orders_clean o JOIN 'cost_rider_by_hour.csv' h ON h.hour = hour(o.ts)
      WHERE o.since_launch)
SELECT o.city, COUNT(*) AS night_orders,
  ROUND((SUM(cm)-ANY_VALUE(s.cost))/COUNT(*),2) AS cm_per_order,
  ROUND((SUM(cm-refunded)-ANY_VALUE(s.cost))/COUNT(*),2) AS cm_if_refunds_deducted
FROM o JOIN store_cost s USING (city) WHERE period='night' GROUP BY o.city ORDER BY cm_per_order;

-- Q8. Night repeat rate
WITH c AS (SELECT customer_id, COUNT(*) AS n FROM orders_clean
           WHERE since_launch AND period='night' GROUP BY customer_id)
SELECT COUNT(*) AS night_customers, COUNT(*) FILTER (WHERE n>=2) AS repeaters,
  ROUND(100.0*COUNT(*) FILTER (WHERE n>=2)/COUNT(*),2) AS repeat_pct FROM c;

-- Q9. Refund rate since launch
SELECT period, ROUND(100.0*SUM(refunded)/SUM(gmv),2) AS refund_pct
FROM orders_clean WHERE since_launch GROUP BY period ORDER BY period DESC;

-- Q10. Duplicate order rows removed
SELECT (SELECT COUNT(*) FROM raw WHERE status='DELIVERED' AND NOT is_test)
     - (SELECT COUNT(*) FROM orders_clean) AS duplicates_removed;

-- Q11. Raw rows stamped in UTC
SELECT COUNT(*) AS utc_rows FROM raw WHERE ends_with(created_at,'Z');

-- Q12. Experiment: night orders per assigned user
WITH g AS (SELECT e.experiment_group, COUNT(DISTINCT e.customer_id) AS users, COUNT(o.oid) AS night_orders
  FROM 'experiment_assignment.csv' e
  LEFT JOIN orders_clean o ON o.customer_id=e.customer_id AND o.since_launch AND o.period='night'
  GROUP BY e.experiment_group)
SELECT *, ROUND(1.0*night_orders/users,4) AS per_user,
  ROUND(100*((1.0*night_orders/users) / MAX(CASE WHEN experiment_group='control' THEN 1.0*night_orders/users END) OVER () - 1),2) AS lift_pct
FROM g ORDER BY experiment_group;
```
