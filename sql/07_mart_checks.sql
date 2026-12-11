/* =====================================================================
   07_mart_checks.sql  —  Phase 3: prove the MARTS tables are right
   Each query has its expected result in the comment.
   ===================================================================== */

USE WAREHOUSE ANALYST_WH;
USE DATABASE OLIST_DB;
USE SCHEMA MARTS;

-- 1. Row counts look sensible
--    expected: fact_orders ~98.2k | dim_customer ~95k | items ~112k
SELECT 'fact_orders' AS tbl, COUNT(*) AS n FROM FACT_ORDERS
UNION ALL SELECT 'fact_order_items',      COUNT(*) FROM FACT_ORDER_ITEMS
UNION ALL SELECT 'dim_customer',          COUNT(*) FROM DIM_CUSTOMER
UNION ALL SELECT 'mart_monthly_kpis',     COUNT(*) FROM MART_MONTHLY_KPIS
UNION ALL SELECT 'mart_cohort_retention', COUNT(*) FROM MART_COHORT_RETENTION;

-- 2. Keys are unique and not null  (expected: 0 rows returned each)
SELECT order_id FROM FACT_ORDERS GROUP BY 1 HAVING COUNT(*) > 1;
SELECT customer_unique_id FROM DIM_CUSTOMER GROUP BY 1 HAVING COUNT(*) > 1;
SELECT COUNT(*) AS null_keys FROM FACT_ORDERS WHERE order_id IS NULL OR customer_unique_id IS NULL;  -- expected 0

-- 3. Revenue agrees between the two fact tables  (expected: same number)
SELECT (SELECT SUM(product_revenue) FROM FACT_ORDERS) AS from_orders,
       (SELECT SUM(price)           FROM FACT_ORDER_ITEMS) AS from_items;

-- 4. Every customer's order_count matches their orders  (expected: equal)
SELECT (SELECT SUM(order_count) FROM DIM_CUSTOMER) AS sum_order_count,
       (SELECT COUNT(*)         FROM FACT_ORDERS)  AS total_orders;

-- 5. Month 0 of every cohort is 100%  (expected: 0 rows returned)
SELECT * FROM MART_COHORT_RETENTION
WHERE months_since_first = 0 AND retention_pct <> 100;

-- 6. Headline numbers for your README / insights log
SELECT
    COUNT(*)                                        AS customers,
    ROUND(100 * AVG(IFF(is_repeat, 1, 0)), 2)       AS pct_repeat_customers,   -- expect ~3%
    ROUND(AVG(lifetime_value), 2)                   AS avg_lifetime_value
FROM DIM_CUSTOMER;