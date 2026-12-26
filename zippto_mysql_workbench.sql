-- Zippto Night Owl for MySQL Workbench (MySQL 8.0+)
-- 1. Put the 6 CSV files in C:/zippto/ (or find-and-replace that path, using forward slashes).
-- 2. Workbench: edit connection > Advanced > Others, add  OPT_LOCAL_INFILE=1 , then reconnect.
-- 3. Run the whole script (lightning icon).
SET GLOBAL local_infile = 1;
CREATE DATABASE IF NOT EXISTS zippto;
USE zippto;
DROP TABLE IF EXISTS orders, customers, stores, riders, cost_rider_by_hour, experiment_assignment, raw, dedup, refunds, orders_clean;

CREATE TABLE orders (order_id VARCHAR(20), customer_id VARCHAR(20), store_id VARCHAR(20), rider_id VARCHAR(20), city VARCHAR(30),
  created_at VARCHAR(25), source_system VARCHAR(20), status VARCHAR(20), gmv DECIMAL(10,2), discount DECIMAL(10,2),
  delivery_fee DECIMAL(10,2), promo_code VARCHAR(20), promised_minutes INT, delivered_minutes DECIMAL(8,2), is_test TINYINT);
CREATE TABLE customers (customer_id VARCHAR(20), city VARCHAR(30), signup_date DATE);
CREATE TABLE stores (store_id VARCHAR(20), city VARCHAR(30), night_enabled TINYINT);
CREATE TABLE riders (rider_id VARCHAR(20), city VARCHAR(30));
CREATE TABLE cost_rider_by_hour (hour INT, rider_cost_per_order DECIMAL(8,2));
CREATE TABLE experiment_assignment (customer_id VARCHAR(20), experiment_group VARCHAR(20), assigned_at DATE);

LOAD DATA LOCAL INFILE 'C:/zippto/orders.csv' INTO TABLE orders
FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"' LINES TERMINATED BY '\n' IGNORE 1 LINES
(order_id,customer_id,store_id,rider_id,city,created_at,source_system,status,gmv,discount,delivery_fee,@promo,promised_minutes,@mins,@test)
SET promo_code = NULLIF(@promo,''), delivered_minutes = NULLIF(@mins,''), is_test = (TRIM(@test)='True');

LOAD DATA LOCAL INFILE 'C:/zippto/customers.csv' INTO TABLE customers
FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"' LINES TERMINATED BY '\n' IGNORE 1 LINES
(customer_id,city,signup_date);

LOAD DATA LOCAL INFILE 'C:/zippto/stores.csv' INTO TABLE stores
FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"' LINES TERMINATED BY '\n' IGNORE 1 LINES
(store_id,city,@n)
SET night_enabled = (TRIM(@n)='True');

LOAD DATA LOCAL INFILE 'C:/zippto/riders.csv' INTO TABLE riders
FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"' LINES TERMINATED BY '\n' IGNORE 1 LINES
(rider_id,city);

LOAD DATA LOCAL INFILE 'C:/zippto/cost_rider_by_hour.csv' INTO TABLE cost_rider_by_hour
FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"' LINES TERMINATED BY '\n' IGNORE 1 LINES
(hour,rider_cost_per_order);

LOAD DATA LOCAL INFILE 'C:/zippto/experiment_assignment.csv' INTO TABLE experiment_assignment
FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"' LINES TERMINATED BY '\n' IGNORE 1 LINES
(customer_id,experiment_group,assigned_at);

-- Cleaning
CREATE TABLE raw AS
SELECT o.*, CAST(REGEXP_REPLACE(order_id,'-R$','') AS CHAR(20)) AS oid,
  CASE WHEN created_at LIKE '%Z' THEN STR_TO_DATE(created_at,'%Y-%m-%dT%H:%i:%sZ') + INTERVAL 330 MINUTE
       ELSE STR_TO_DATE(created_at,'%Y-%m-%d %H:%i:%s') END AS ts,
  CASE WHEN LOWER(TRIM(city)) IN ('bangalore','blr','bengaluru') THEN 'Bengaluru'
       WHEN LOWER(TRIM(city)) IN ('bombay','mumbai') THEN 'Mumbai'
       WHEN LOWER(TRIM(city)) IN ('gurgaon','gurugram') THEN 'Gurugram'
       WHEN LOWER(TRIM(city)) IN ('hyd','hyderabad') THEN 'Hyderabad' END AS city_clean
FROM orders o;

CREATE TABLE dedup AS
SELECT * FROM (SELECT raw.*, ROW_NUMBER() OVER (PARTITION BY oid, status ORDER BY source_system) AS rn FROM raw) x WHERE rn=1;

CREATE TABLE refunds AS
SELECT oid, -SUM(gmv) AS refunded FROM dedup WHERE status='REFUNDED' AND is_test=0 GROUP BY oid;
CREATE INDEX i1 ON refunds (oid);

CREATE TABLE orders_clean AS
SELECT d.*, COALESCE(r.refunded,0) AS refunded,
  CASE WHEN HOUR(d.ts) < 4 THEN 'night' ELSE 'day' END AS period,
  d.ts >= '2026-09-28 00:00:00' AS since_launch
FROM dedup d LEFT JOIN refunds r ON r.oid=d.oid
WHERE d.status='DELIVERED' AND d.is_test=0;
CREATE INDEX i2 ON orders_clean (customer_id);

-- Q1. Delivered orders after cleaning
SELECT COUNT(*) AS delivered_orders FROM orders_clean;

-- Q2. Net GMV by city since launch
SELECT rank() OVER (ORDER BY SUM(gmv-refunded) DESC) AS rnk, city_clean AS city,
  ROUND(SUM(gmv),2) AS gmv, ROUND(SUM(refunded),2) AS refunds, ROUND(SUM(gmv-refunded),2) AS net_gmv
FROM orders_clean WHERE since_launch GROUP BY city_clean ORDER BY rnk;

-- Q3. Night share of orders since launch
SELECT SUM(period='night') AS night_orders, COUNT(*) AS all_orders,
  ROUND(100.0*SUM(period='night')/COUNT(*),2) AS night_pct
FROM orders_clean WHERE since_launch;

-- Q4. Average order value since launch
SELECT period, ROUND(AVG(gmv),2) AS aov FROM orders_clean WHERE since_launch GROUP BY period ORDER BY period DESC;

-- Q5. On-time % since launch
SELECT period, ROUND(100.0*AVG(delivered_minutes<=promised_minutes),2) AS on_time_pct
FROM orders_clean WHERE since_launch GROUP BY period ORDER BY period DESC;

-- Q6. Contribution margin per order since launch
WITH nights AS (SELECT DATEDIFF(MAX(ts), '2026-09-28')+1 AS n
                FROM orders_clean WHERE period='night' AND since_launch),
store_cost AS (SELECT s.city, COUNT(*)*MAX(n.n)*2300.0 AS cost
               FROM stores s CROSS JOIN nights n WHERE s.night_enabled GROUP BY s.city),
o AS (SELECT o.city_clean AS city, o.period,
        0.22*(o.gmv-o.discount) + o.delivery_fee - h.rider_cost_per_order - 7.0 AS cm, o.refunded
      FROM orders_clean o JOIN cost_rider_by_hour h ON h.hour = hour(o.ts)
      WHERE o.since_launch)
SELECT period, COUNT(*) AS orders,
  ROUND((SUM(cm) - CASE WHEN period='night' THEN (SELECT SUM(cost) FROM store_cost) ELSE 0 END)/COUNT(*),2) AS cm_per_order,
  ROUND((SUM(cm-refunded) - CASE WHEN period='night' THEN (SELECT SUM(cost) FROM store_cost) ELSE 0 END)/COUNT(*),2) AS cm_if_refunds_deducted
FROM o GROUP BY period ORDER BY period DESC;

-- Q7. City with the most negative night margin per order
WITH nights AS (SELECT DATEDIFF(MAX(ts), '2026-09-28')+1 AS n
                FROM orders_clean WHERE period='night' AND since_launch),
store_cost AS (SELECT s.city, COUNT(*)*MAX(n.n)*2300.0 AS cost
               FROM stores s CROSS JOIN nights n WHERE s.night_enabled GROUP BY s.city),
o AS (SELECT o.city_clean AS city, o.period,
        0.22*(o.gmv-o.discount) + o.delivery_fee - h.rider_cost_per_order - 7.0 AS cm, o.refunded
      FROM orders_clean o JOIN cost_rider_by_hour h ON h.hour = hour(o.ts)
      WHERE o.since_launch)
SELECT o.city, COUNT(*) AS night_orders,
  ROUND((SUM(cm)-ANY_VALUE(s.cost))/COUNT(*),2) AS cm_per_order,
  ROUND((SUM(cm-refunded)-ANY_VALUE(s.cost))/COUNT(*),2) AS cm_if_refunds_deducted
FROM o JOIN store_cost s USING (city) WHERE period='night' GROUP BY o.city ORDER BY cm_per_order;

-- Q8. Night repeat rate
WITH c AS (SELECT customer_id, COUNT(*) AS n FROM orders_clean
           WHERE since_launch AND period='night' GROUP BY customer_id)
SELECT COUNT(*) AS night_customers, SUM(n>=2) AS repeaters,
  ROUND(100.0*SUM(n>=2)/COUNT(*),2) AS repeat_pct FROM c;

-- Q9. Refund rate since launch
SELECT period, ROUND(100.0*SUM(refunded)/SUM(gmv),2) AS refund_pct
FROM orders_clean WHERE since_launch GROUP BY period ORDER BY period DESC;

-- Q10. Duplicate order rows removed
SELECT (SELECT COUNT(*) FROM raw WHERE status='DELIVERED' AND NOT is_test)
     - (SELECT COUNT(*) FROM orders_clean) AS duplicates_removed;

-- Q11. Raw rows stamped in UTC
SELECT COUNT(*) AS utc_rows FROM raw WHERE created_at LIKE '%Z';

-- Q12. Experiment: night orders per assigned user
WITH g AS (SELECT e.experiment_group, COUNT(DISTINCT e.customer_id) AS users, COUNT(o.oid) AS night_orders
  FROM experiment_assignment e
  LEFT JOIN orders_clean o ON o.customer_id=e.customer_id AND o.since_launch AND o.period='night'
  GROUP BY e.experiment_group)
SELECT *, ROUND(1.0*night_orders/users,4) AS per_user,
  ROUND(100*((1.0*night_orders/users) / MAX(CASE WHEN experiment_group='control' THEN 1.0*night_orders/users END) OVER () - 1),2) AS lift_pct
FROM g ORDER BY experiment_group;
