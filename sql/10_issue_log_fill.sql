/* =====================================================================
   10_issue_log_fill.sql  —  fill the empty rows of issue_log
   One block per issue. Each reads RAW (all STRING), so it works
   regardless of how your staging views were finally written.
   Copy rows_affected and pct_of_total into the issue log.
   ===================================================================== */

USE WAREHOUSE ANALYST_WH;
USE DATABASE OLIST_DB;
USE SCHEMA RAW;


-- ISS-05: products with no category  (pct of 32,951 products)
SELECT
    COUNT_IF(NULLIF(TRIM(product_category_name), '') IS NULL)             AS rows_affected,
    ROUND(100 * rows_affected / COUNT(*), 2)                              AS pct_of_total
FROM PRODUCTS;


-- ISS-06: customer rows whose city text changes after cleaning
--         (accents / case / spaces)  (pct of 99,441 customers)
SELECT
    COUNT_IF(customer_city <> OLIST_DB.STAGING.CLEAN_TEXT(customer_city)) AS rows_affected,
    ROUND(100 * rows_affected / COUNT(*), 2)                              AS pct_of_total
FROM CUSTOMERS;


-- ISS-07: payments with type 'not_defined'  (pct of 103,886 payments)
SELECT
    COUNT_IF(LOWER(TRIM(payment_type)) = 'not_defined')                   AS rows_affected,
    ROUND(100 * rows_affected / COUNT(*), 3)                              AS pct_of_total
FROM ORDER_PAYMENTS;


-- ISS-08: zero-value payments and zero installments  (pct of 103,886)
SELECT
    COUNT_IF(TRY_TO_DECIMAL(payment_value, 10, 2) = 0)                    AS zero_value_payments,
    COUNT_IF(TRY_TO_NUMBER(payment_installments) = 0)                     AS zero_installments,
    ROUND(100 * (zero_value_payments + zero_installments) / COUNT(*), 3)  AS pct_of_total
FROM ORDER_PAYMENTS;


-- ISS-09: categories with no English translation, and products affected
SELECT
    COUNT(DISTINCT p.product_category_name)                               AS untranslated_categories,
    COUNT(*)                                                              AS rows_affected,
    ROUND(100 * COUNT(*) / (SELECT COUNT(*) FROM PRODUCTS), 2)            AS pct_of_total
FROM PRODUCTS p
LEFT JOIN CATEGORY_TRANSLATION t
       ON p.product_category_name = t.product_category_name
WHERE NULLIF(TRIM(p.product_category_name), '') IS NOT NULL
  AND t.product_category_name IS NULL;


-- ISS-12: item lines where freight costs more than the product  (pct of 112,650)
SELECT
    COUNT_IF(TRY_TO_DECIMAL(freight_value, 10, 2) > TRY_TO_DECIMAL(price, 10, 2)) AS rows_affected,
    ROUND(100 * rows_affected / COUNT(*), 2)                              AS pct_of_total
FROM ORDER_ITEMS;


-- ISS-14: geolocation points outside Brazil  (pct of 1,000,163)
SELECT
    COUNT_IF(TRY_TO_DOUBLE(geolocation_lat) NOT BETWEEN -34 AND 6
          OR TRY_TO_DOUBLE(geolocation_lng) NOT BETWEEN -74 AND -34)      AS rows_affected,
    ROUND(100 * rows_affected / COUNT(*), 3)                              AS pct_of_total
FROM GEOLOCATION;


-- ISS-15: orders where payments differ from price + freight by > R$1
WITH items AS (
    SELECT order_id,
           SUM(TRY_TO_DECIMAL(price, 10, 2) + TRY_TO_DECIMAL(freight_value, 10, 2)) AS item_total
    FROM ORDER_ITEMS GROUP BY 1
), pays AS (
    SELECT order_id, SUM(TRY_TO_DECIMAL(payment_value, 10, 2)) AS paid_total
    FROM ORDER_PAYMENTS GROUP BY 1
)
SELECT
    COUNT(*)                                                              AS orders_compared,
    COUNT_IF(ABS(i.item_total - p.paid_total) > 1)                        AS rows_affected,
    ROUND(100 * rows_affected / orders_compared, 2)                       AS pct_of_total
FROM items i
JOIN pays p ON i.order_id = p.order_id;



-- ISS-07: payment_type = 'not_defined' (pct of 103,886 payment rows)
SELECT
    COUNT_IF(LOWER(TRIM(payment_type)) = 'not_defined') AS rows_affected,
    ROUND(100 * rows_affected / COUNT(*), 3)            AS pct_of_total
FROM OLIST_DB.RAW.ORDER_PAYMENTS;

-- ISS-16: orders where at least one timestamp boolean flag is NULL (pct of 99,441)
SELECT
    COUNT_IF(
        is_approved_before_purchase IS NULL
        OR is_carrier_before_purchase IS NULL
        OR is_delivered_before_carrier IS NULL
        OR is_late IS NULL
    )                                        AS rows_affected,
    ROUND(100 * rows_affected / COUNT(*), 2) AS pct_of_total
FROM OLIST_DB.STAGING.STG_ORDERS;

-- ISS-17: canceled and unavailable orders excluded from marts (pct of 99,441)
SELECT
    COUNT_IF(LOWER(TRIM(order_status)) IN ('canceled', 'unavailable')) AS rows_affected,
    ROUND(100 * rows_affected / COUNT(*), 2)                           AS pct_of_total
FROM OLIST_DB.RAW.ORDERS;