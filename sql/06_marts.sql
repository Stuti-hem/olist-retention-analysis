/* =====================================================================
   06_marts.sql  —  Phase 3: build the analysis tables in MARTS
   ---------------------------------------------------------------------
   Built from the STAGING views. These are TABLES (CREATE TABLE ... AS
   SELECT), not views: the result is saved, so Tableau exports are fast
   and every query sees the same numbers.

   Model (a small star schema):
     FACT_ORDERS        one row per order        (main table)
     FACT_ORDER_ITEMS   one row per item line    (for category analysis)
     DIM_CUSTOMER       one row per real customer (customer_unique_id)
     MART_MONTHLY_KPIS  one row per month        (dashboard trends)
     MART_COHORT_RETENTION  one row per cohort x months-since-first-order

   ASSUMED STAGING COLUMN NAMES (rename here if yours differ):
     STG_ORDERS: order_id, customer_id, order_status, purchased_at,
                 order_month, delivery_days, delay_days, is_late,
                 is_partial_period
     STG_CUSTOMERS: customer_id, customer_unique_id, customer_state,
                    customer_region
     STG_ORDER_ITEMS: order_id, order_item_id, product_id, price,
                      freight_value
     STG_ORDER_REVIEWS: order_id, review_score, is_low_review, has_comment
     STG_PRODUCTS: product_id, category_cleaned

   Decision (add to issue log as a note): canceled and unavailable
   orders (~1%) are excluded from the marts, because they never became
   a real purchase and would inflate order and repeat counts.
   ===================================================================== */

USE WAREHOUSE ANALYST_WH;
USE DATABASE OLIST_DB;
USE SCHEMA MARTS;

DESCRIBE VIEW OLIST_DB.STAGING.STG_ORDER_REVIEWS;
/* ---------------------------------------------------------------------
   1. FACT_ORDERS — one row per order
   --------------------------------------------------------------------- */
CREATE OR REPLACE TABLE FACT_ORDERS AS
WITH items AS (
    -- roll item lines up to one row per order
    SELECT
        order_id,
        COUNT(*)            AS n_items,
        SUM(price)          AS product_revenue,
        SUM(freight_value)  AS freight
    FROM OLIST_DB.STAGING.STG_ORDER_ITEMS
    GROUP BY order_id
)
SELECT
    o.order_id,
    c.customer_unique_id,                       -- the real person (ISS-01)
    c.customer_state,
    c.customer_region,
    o.order_status,
    o.purchased_at,
    o.order_month,
    o.is_partial_period,
    o.delivery_days,
    o.delay_days,
    o.is_late,
    i.n_items,
    i.product_revenue,
    i.freight,
    i.product_revenue + i.freight               AS order_value,
    r.review_score,
    r.is_negative_review                        AS is_low_review,
    (r.review_message IS NOT NULL
        OR r.review_title IS NOT NULL)          AS has_comment,
    -- 1 = this customer's first order, 2 = second, ...
    ROW_NUMBER() OVER (
        PARTITION BY c.customer_unique_id
        ORDER BY o.purchased_at, o.order_id
    )                                           AS customer_order_number
FROM OLIST_DB.STAGING.STG_ORDERS            o
JOIN OLIST_DB.STAGING.STG_CUSTOMERS         c ON o.customer_id = c.customer_id
LEFT JOIN items                             i ON o.order_id    = i.order_id
LEFT JOIN OLIST_DB.STAGING.STG_ORDER_REVIEWS r ON o.order_id   = r.order_id
WHERE o.order_status NOT IN ('canceled', 'unavailable');


/* ---------------------------------------------------------------------
   2. FACT_ORDER_ITEMS — one row per item line, with its category.
   The category is copied in here so Tableau needs no extra join.
   --------------------------------------------------------------------- */
CREATE OR REPLACE TABLE FACT_ORDER_ITEMS AS
SELECT
    it.order_id,
    it.order_item_id,
    it.product_id,
    p.category_cleaned                          AS category,
    f.customer_unique_id,
    f.customer_region,
    f.order_month,
    f.is_partial_period,
    it.price,
    it.freight_value
FROM OLIST_DB.STAGING.STG_ORDER_ITEMS  it
JOIN FACT_ORDERS                       f ON it.order_id  = f.order_id   -- drops canceled orders too
LEFT JOIN OLIST_DB.STAGING.STG_PRODUCTS p ON it.product_id = p.product_id;


/* ---------------------------------------------------------------------
   3. DIM_CUSTOMER — one row per real customer.
   Includes what happened on their FIRST order, which is what Phase 4
   compares: did a late or badly-reviewed first order stop them coming back?
   --------------------------------------------------------------------- */
CREATE OR REPLACE TABLE DIM_CUSTOMER AS
SELECT
    customer_unique_id,
    MIN(purchased_at)                                        AS first_order_at,
    DATE_TRUNC('month', MIN(purchased_at))::DATE             AS cohort_month,
    MAX(purchased_at)                                        AS last_order_at,
    COUNT(*)                                                 AS order_count,
    COUNT(*) > 1                                             AS is_repeat,
    SUM(order_value)                                         AS lifetime_value,
    -- first-order details (customer_order_number = 1)
    MAX(IFF(customer_order_number = 1, customer_state,  NULL)) AS customer_state,
    MAX(IFF(customer_order_number = 1, customer_region, NULL)) AS customer_region,
    MAX(IFF(customer_order_number = 1, order_value,     NULL)) AS first_order_value,
    MAX(IFF(customer_order_number = 1, review_score,    NULL)) AS first_order_review_score,
    BOOLOR_AGG(IFF(customer_order_number = 1, is_late,  NULL)) AS first_order_is_late
FROM FACT_ORDERS
GROUP BY customer_unique_id;


/* ---------------------------------------------------------------------
   4. MART_MONTHLY_KPIS — one row per month, ready for trend charts.
   CASE WHEN is_late THEN 1 WHEN NOT is_late THEN 0 END keeps NULL
   (undelivered) out of the average instead of counting it as on time.
   --------------------------------------------------------------------- */
CREATE OR REPLACE TABLE MART_MONTHLY_KPIS AS
SELECT
    order_month,
    BOOLOR_AGG(is_partial_period)                            AS is_partial_period,
    COUNT(*)                                                 AS orders,
    COUNT(DISTINCT customer_unique_id)                       AS customers,
    ROUND(SUM(order_value), 2)                               AS revenue,
    ROUND(SUM(order_value) / COUNT(*), 2)                    AS avg_order_value,
    ROUND(100 * AVG(CASE WHEN is_late THEN 1 WHEN NOT is_late THEN 0 END), 2) AS pct_late,
    ROUND(AVG(review_score), 2)                              AS avg_review_score,
    ROUND(100 * AVG(IFF(customer_order_number = 1, 1, 0)), 2) AS pct_orders_from_new_customers
FROM FACT_ORDERS
GROUP BY order_month
ORDER BY order_month;


/* ---------------------------------------------------------------------
   5. MART_COHORT_RETENTION — for the cohort heatmap.
   A cohort = all customers whose first order was in the same month.
   retention_pct = % of the cohort who ordered again N months later.
   --------------------------------------------------------------------- */
CREATE OR REPLACE TABLE MART_COHORT_RETENTION AS
WITH activity AS (
    SELECT
        d.cohort_month,
        f.customer_unique_id,
        DATEDIFF('month', d.cohort_month, f.order_month)     AS months_since_first
    FROM FACT_ORDERS  f
    JOIN DIM_CUSTOMER d ON f.customer_unique_id = d.customer_unique_id
),
cohort_sizes AS (
    SELECT cohort_month, COUNT(*) AS cohort_size
    FROM DIM_CUSTOMER
    GROUP BY cohort_month
)
SELECT
    a.cohort_month,
    a.months_since_first,
    s.cohort_size,
    COUNT(DISTINCT a.customer_unique_id)                     AS active_customers,
    ROUND(100 * COUNT(DISTINCT a.customer_unique_id) / s.cohort_size, 2) AS retention_pct
FROM activity a
JOIN cohort_sizes s ON a.cohort_month = s.cohort_month
GROUP BY a.cohort_month, a.months_since_first, s.cohort_size
ORDER BY a.cohort_month, a.months_since_first;