/* =====================================================================
   09_exports.sql  —  Get the data out before the Snowflake trial ends
   ---------------------------------------------------------------------
   Run each query, then download the result as CSV: the download icon
   above the results grid -> "Download as .csv". The download contains
   ALL rows, even though the grid only previews some of them.
   Save each file to exports/ in your GitHub repo with the name shown.
   Tableau Public reads these CSVs (it can't connect to Snowflake).
   ===================================================================== */

USE WAREHOUSE ANALYST_WH;
USE DATABASE OLIST_DB;
USE SCHEMA MARTS;


-- E1. exports/monthly_kpis.csv  (~25 rows)
--     Dashboard: KPI callouts + monthly revenue/orders trend line.
SELECT *
FROM MART_MONTHLY_KPIS
ORDER BY order_month;


-- E2. exports/cohort_retention.csv  (a few hundred rows)
--     Dashboard: cohort retention heatmap.
SELECT *
FROM MART_COHORT_RETENTION
ORDER BY cohort_month, months_since_first;


-- E3. exports/customers.csv  (~95k rows)
--     Dashboard: repeat rate by first-order late/on time, review score, region.
--     Adds your multi-day repeat flag, so Tableau doesn't need to recalculate it.
SELECT
    d.*,
    (d.is_repeat AND DATEDIFF('day', d.first_order_at, d.last_order_at) > 0)
        AS is_multiday_repeat
FROM DIM_CUSTOMER d;


-- E4. exports/orders.csv  (~98k rows)
--     Dashboard: late % by region, late vs on-time review scores.
SELECT *
FROM FACT_ORDERS;


-- E5. exports/category_month_revenue.csv  (a few thousand rows)
--     Dashboard: revenue mix by category (area chart). Pre-aggregated,
--     so you don't need to export all 112k item rows.
SELECT
    order_month,
    is_partial_period,
    category,
    COUNT(*)                 AS items_sold,
    ROUND(SUM(price), 2)     AS revenue
FROM FACT_ORDER_ITEMS
GROUP BY 1, 2, 3
ORDER BY 1, 3;


/* ---------------------------------------------------------------------
   CHECK: row counts to compare with each downloaded CSV.
   Open each CSV and confirm its row count (minus the header) matches.
   --------------------------------------------------------------------- */
SELECT 'monthly_kpis' AS export_file, COUNT(*) AS expected_rows FROM MART_MONTHLY_KPIS
UNION ALL SELECT 'cohort_retention', COUNT(*) FROM MART_COHORT_RETENTION
UNION ALL SELECT 'customers',        COUNT(*) FROM DIM_CUSTOMER
UNION ALL SELECT 'orders',           COUNT(*) FROM FACT_ORDERS
UNION ALL SELECT 'category_month_revenue', COUNT(*) FROM (
    SELECT order_month, is_partial_period, category FROM FACT_ORDER_ITEMS GROUP BY 1, 2, 3);