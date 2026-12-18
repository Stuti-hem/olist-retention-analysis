/* =====================================================================
   03_profiling.sql  —  Phase 2.1: quick profile of the RAW data
   Findings are logged into insights_log.xlsx and issues into issues_log.xlsx
   Note: every RAW column is STRING, so we treat '' the same as NULL
   and convert to timestamps with TRY_TO_TIMESTAMP (returns NULL
   instead of erroring if a value can't be converted).
   ===================================================================== */

USE WAREHOUSE ANALYST_WH;
USE DATABASE OLIST_DB;
USE SCHEMA RAW;


/* ---- BLOCK A. Row counts (should match what you already noted) ---- */
SELECT 'orders' AS tbl, COUNT(*) AS n FROM ORDERS
UNION ALL SELECT 'customers',      COUNT(*) FROM CUSTOMERS
UNION ALL SELECT 'order_items',    COUNT(*) FROM ORDER_ITEMS
UNION ALL SELECT 'order_payments', COUNT(*) FROM ORDER_PAYMENTS
UNION ALL SELECT 'order_reviews',  COUNT(*) FROM ORDER_REVIEWS
UNION ALL SELECT 'products',       COUNT(*) FROM PRODUCTS
UNION ALL SELECT 'sellers',        COUNT(*) FROM SELLERS
UNION ALL SELECT 'geolocation',    COUNT(*) FROM GEOLOCATION
UNION ALL SELECT 'translation',    COUNT(*) FROM CATEGORY_TRANSLATION;


/* ---- BLOCK B. Primary-key uniqueness ----
   If n_rows > n_distinct_keys, the key repeats in that table.     */
SELECT 'orders.order_id'          AS key_col, COUNT(*) AS n_rows, COUNT(DISTINCT order_id)    AS n_distinct_keys FROM ORDERS
UNION ALL SELECT 'customers.customer_id',     COUNT(*), COUNT(DISTINCT customer_id) FROM CUSTOMERS
UNION ALL SELECT 'products.product_id',       COUNT(*), COUNT(DISTINCT product_id)  FROM PRODUCTS
UNION ALL SELECT 'sellers.seller_id',         COUNT(*), COUNT(DISTINCT seller_id)   FROM SELLERS
UNION ALL SELECT 'reviews.order_id',          COUNT(*), COUNT(DISTINCT order_id)    FROM ORDER_REVIEWS
UNION ALL SELECT 'geolocation.zip_prefix',    COUNT(*), COUNT(DISTINCT geolocation_zip_code_prefix) FROM GEOLOCATION;
-- geolocation row -> numbers for ISS-06 (duplicate geolocation rows)


/* ---- BLOCK C. The customer_id trap (-> ISS-01) ----
   customer_id is new for every order; customer_unique_id is the person. */
SELECT COUNT(DISTINCT customer_id)        AS customer_ids,
       COUNT(DISTINCT customer_unique_id) AS real_customers
FROM CUSTOMERS;


/* ---- Determining the kinds of order_status in the data */

SELECT order_status, COUNT(*) FROM ORDERS GROUP BY 1 ORDER BY 2 DESC;


/* --- Join customers to orders on customer_id.
Group by customer_unique_id and count orders per person.
Count how many people have more than 1 order, and divide by the total number of people. */


WITH customer_orders AS (
    SELECT
        customers.customer_unique_id,
        COUNT(orders.order_id) AS order_count
    FROM customers
    JOIN orders
        ON customers.customer_id = orders.customer_id
    GROUP BY customers.customer_unique_id
)
SELECT
    COUNT_IF(order_count > 1) AS repeat_customers,
    COUNT(*) AS total_customers,
    ROUND(COUNT_IF(order_count > 1) / COUNT(*), 4) AS repeat_rate
FROM customer_orders;



/* ---- BLOCK D. NULLs in ORDERS, by status (-> ISS-02) ----
   Missing delivery dates are normal for undelivered orders.
   The problem is status = 'delivered' with no delivered date.     */
SELECT
    order_status, COUNT(*) AS orders,
    COUNT(*) - COUNT(NULLIF(TRIM(order_approved_at), '')) AS null_approved,
    COUNT(*) - COUNT(NULLIF(TRIM(order_delivered_carrier_date), '')) AS null_carrier,
    COUNT(*) - COUNT(NULLIF(TRIM(order_delivered_customer_date), '')) AS null_delivered
FROM ORDERS
GROUP BY 1
ORDER BY 2 DESC;

-- Timestamp order violations (-> ISS-03)
WITH t AS (
    SELECT TRY_TO_TIMESTAMP(order_purchase_timestamp) AS purchased_at,
           TRY_TO_TIMESTAMP(order_approved_at) AS approved_at,
           TRY_TO_TIMESTAMP(order_delivered_carrier_date) AS carrier_at,
           TRY_TO_TIMESTAMP(order_delivered_customer_date) AS delivered_at
    FROM ORDERS
)
SELECT COUNT(*) AS total_orders,
       SUM(IFF(approved_at  < purchased_at, 1, 0)) AS approved_before_purchase,
       SUM(IFF(carrier_at   < purchased_at, 1, 0)) AS carrier_before_purchase,
       SUM(IFF(delivered_at < carrier_at,   1, 0)) AS delivered_before_carrier
FROM t;

-- Orders per month: thin months at the start/end are partial (-> ISS-10)
SELECT DATE_TRUNC('month', TRY_TO_TIMESTAMP(order_purchase_timestamp)) AS month,
       COUNT(*) AS orders
FROM ORDERS
GROUP BY 1
ORDER BY 1;
