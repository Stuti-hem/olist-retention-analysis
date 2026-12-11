/* =====================================================================
   05_staging_checks.sql  —  Phase 2.5: prove the cleaning worked
   Every query should return the "expected" result in its comment.
   If not, something in 04_staging_views.sql needs fixing.
   ===================================================================== */


USE WAREHOUSE ANALYST_WH;
USE SCHEMA OLIST_DB.STAGING;

-- 1. No rows lost: staging counts = distinct keys in RAW  (expected: diff = 0)
SELECT (SELECT COUNT(*) FROM STG_ORDERS)
     - (SELECT COUNT(DISTINCT order_id) FROM OLIST_DB.RAW.ORDERS) AS orders_diff;

-- 2. Keys unique in every view  (expected: 0 rows returned)
SELECT order_id   FROM STG_ORDERS        GROUP BY 1 HAVING COUNT(*) > 1;
SELECT order_id   FROM STG_ORDER_REVIEWS GROUP BY 1 HAVING COUNT(*) > 1;
SELECT product_id FROM STG_PRODUCTS      GROUP BY 1 HAVING COUNT(*) > 1;
SELECT zip_prefix_cleaned FROM STG_GEOLOCATION GROUP BY 1 HAVING COUNT(*) > 1;

-- 3. Type casts didn't silently fail  (expected: 0)
SELECT COUNT(*) AS unparsed_purchase_dates FROM STG_ORDERS WHERE purchased_at IS NULL;

-- 4. Accent fix worked  (expected: only 'sao paulo', no 'são paulo')
SELECT customer_city_cleaned, COUNT(*)
FROM STG_CUSTOMERS WHERE customer_city_cleaned LIKE 's%o paulo' GROUP BY 1;

-- 5. Every category now has a name  (expected: 0)
SELECT COUNT(*) FROM STG_PRODUCTS WHERE category_cleaned IS NULL;

-- 6. Revenue unchanged by cleaning  (expected: the two totals match)
SELECT (SELECT SUM(price) FROM OLIST_DB.RAW.ORDER_ITEMS) AS raw_revenue,
       (SELECT SUM(price) FROM STG_ORDER_ITEMS)         AS stg_revenue;

-- 7. Flag summary -> copy these numbers into issue_log.csv
SELECT
    COUNT(*)                                            AS total_orders,
    SUM(IFF(is_approved_before_purchase, 1, 0))         AS approved_before_purchase,
    SUM(IFF(is_carrier_before_purchase,  1, 0))         AS carrier_before_purchase,
    SUM(IFF(is_delivered_before_carrier, 1, 0))         AS delivered_before_carrier,
    SUM(IFF(is_delivered_missing_date,   1, 0))         AS delivered_missing_date,
    SUM(IFF(is_late, 1, 0))                             AS late_orders,
    ROUND(100 * AVG(IFF(is_late, 1, 0)), 1)             AS pct_late
FROM STG_ORDERS;

-- 8. First sneak peek at the big question (save for Phase 4!)
SELECT ROUND(100 * AVG(IFF(is_repeat_customer, 1, 0)), 2) AS pct_repeat_customers
FROM STG_CUSTOMER_PROFILE;