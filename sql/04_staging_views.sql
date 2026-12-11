/* =====================================================================
   04_staging_views.sql  —  Phase 2.2–2.4: clean, flag, augment
   ---------------------------------------------------------------------
   Rules followed (from the DA playbook):
     * RAW is never edited. Cleaning lives in STAGING views.
     * Solvable issues  -> fixed, new column named <col>_cleaned.
     * Unsolvable issues -> rows KEPT, flagged with is_<problem> columns.
     * No imputation unless there is a source of truth.
   Each view header lists the issue_log IDs it resolves.
   ===================================================================== */


USE WAREHOUSE ANALYST_WH;
USE DATABASE OLIST_DB;
USE SCHEMA OLIST_DB.STAGING;


/* ---------------------------------------------------------------------
   Helper: strip Portuguese accents so 'são paulo' = 'sao paulo'.
   Snowflake has no UNACCENT(), so we map characters with TRANSLATE.
   --------------------------------------------------------------------- */
CREATE OR REPLACE FUNCTION CLEAN_TEXT(s STRING)
RETURNS STRING
AS
$$
    TRIM(LOWER(TRANSLATE(s,
        'áàâãäéèêëíìîïóòôõöúùûüçÁÀÂÃÄÉÈÊËÍÌÎÏÓÒÔÕÖÚÙÛÜÇ',
        'aaaaaeeeeiiiiooooouuuucaaaaaeeeeiiiiooooouuuuc')))
$$;


/* ---------------------------------------------------------------------
   STG_ORDERS   (resolves: ISS-03, ISS-04, ISS-10, ISS-11)
   Grain: one row per order.
   --------------------------------------------------------------------- */
CREATE OR REPLACE VIEW STG_ORDERS AS
WITH typed AS (
    SELECT
        order_id, customer_id,
        LOWER(TRIM(order_status)) AS order_status,
        TRY_TO_TIMESTAMP(order_purchase_timestamp::STRING) AS purchased_at,
        TRY_TO_TIMESTAMP(order_approved_at::STRING) AS approved_at,
        TRY_TO_TIMESTAMP(order_delivered_carrier_date::STRING) AS carrier_at,
        TRY_TO_TIMESTAMP(order_delivered_customer_date::STRING) AS delivered_at,
        TRY_TO_TIMESTAMP(order_estimated_delivery_date::STRING) AS estimated_at
    FROM OLIST_DB.RAW.ORDERS
    -- if RAW was loaded twice, keep the latest copy of each order
    QUALIFY ROW_NUMBER() OVER (PARTITION BY order_id ORDER BY _loaded_at DESC) = 1
)
SELECT
    t.*,

    -- ---- augmentation: time grains ----
    DATE_TRUNC('month', purchased_at)::DATE  AS order_month,
    DATE_TRUNC('week',  purchased_at)::DATE  AS order_week,
    DAYNAME(purchased_at) AS order_dow,

    -- ---- augmentation: delivery metrics (NULL if not delivered) ----
    DATEDIFF('day', purchased_at, delivered_at) AS delivery_days,
    DATEDIFF('day', estimated_at, delivered_at) AS delay_days,   -- >0 = late
    IFF(delivered_at IS NULL, NULL, delivered_at::DATE > estimated_at::DATE) AS is_late,

    -- ---- flags: unsolvable issues, kept but marked ----
    (approved_at  < purchased_at) AS is_approved_before_purchase,
    (carrier_at   < purchased_at) AS is_carrier_before_purchase,
    (delivered_at < carrier_at) AS is_delivered_before_carrier,
    (order_status = 'delivered' AND delivered_at IS NULL) AS is_delivered_missing_date,

    -- partial months at the edges of the dataset: exclude from trend charts
    (purchased_at < '2017-01-01' OR purchased_at >= '2018-09-01') AS is_partial_period
FROM typed t;


SELECT * FROM STAGING.STG_ORDERS LIMIT 100;


SHOW TABLES LIKE 'STG_ORDERS'; ---- checking if the above query made a table, which it didn't
SHOW VIEWS LIKE 'STG_ORDERS';  ---- checking the view created in the above CTE.  


/* ---- Running few logic checks */ 

-- Verify STG_ORDERS preserves all 99,441 unique orders from RAW with no row loss or duplication
SELECT COUNT(*) AS row_count
FROM STG_ORDERS;

-- Check if any non-empty raw timestamp strings failed TRY_TO_TIMESTAMP() and turned into NULL
SELECT
    COUNT_IF(NULLIF(TRIM(r.order_purchase_timestamp::STRING), '') IS NOT NULL AND s.purchased_at IS NULL) AS fail_purchased_at,
    COUNT_IF(NULLIF(TRIM(r.order_approved_at::STRING), '') IS NOT NULL AND s.approved_at IS NULL) AS fail_approved_at,
    COUNT_IF(NULLIF(TRIM(r.order_delivered_carrier_date::STRING), '') IS NOT NULL AND s.carrier_at IS NULL) AS fail_carrier_at,
    COUNT_IF(NULLIF(TRIM(r.order_delivered_customer_date::STRING), '') IS NOT NULL AND s.delivered_at IS NULL) AS fail_delivered_at,
    COUNT_IF(NULLIF(TRIM(r.order_estimated_delivery_date::STRING), '') IS NOT NULL AND s.estimated_at IS NULL) AS fail_estimated_at
FROM OLIST_DB.RAW.ORDERS r
JOIN STG_ORDERS s
    ON r.order_id = s.order_id;


-- Confirm NULL delivered_at matches NULL is_late (and aligns with profiling), and verify is_late matches delay_days > 0
SELECT
    COUNT_IF(delivered_at IS NULL) AS null_delivered_at,
    COUNT_IF(is_late IS NULL) AS null_is_late,
    COUNT_IF((delivered_at IS NULL) != (is_late IS NULL)) AS null_mismatch_rows,
    COUNT_IF(
        delivered_at IS NOT NULL
        AND COALESCE(is_late, FALSE) != COALESCE(delay_days > 0, FALSE)
    ) AS late_logic_mismatches
FROM STG_ORDERS;

-- Count how many rows trigger each data-quality/period flag in STG_ORDERS
SELECT
    COUNT_IF(is_approved_before_purchase) AS approved_before_purchase_cnt,
    COUNT_IF(is_carrier_before_purchase) AS carrier_before_purchase_cnt,
    COUNT_IF(is_delivered_before_carrier) AS delivered_before_carrier_cnt,
    COUNT_IF(is_delivered_missing_date) AS delivered_missing_date_cnt,
    COUNT_IF(is_partial_period) AS partial_period_cnt
FROM STG_ORDERS;

-- Inspect min and max delivery/delay durations to catch extreme outliers or negative values
SELECT
    MIN(delivery_days) AS min_delivery_days,
    MAX(delivery_days) AS max_delivery_days,
    MIN(delay_days) AS min_delay_days,
    MAX(delay_days) AS max_delay_days
FROM STG_ORDERS;






/* ---------------------------------------------------------------------
   STG_CUSTOMERS   (resolves: ISS-01, ISS-06)
   Grain: one row per customer_id (= per order!).
   customer_unique_id is the real person — use it for retention.
   --------------------------------------------------------------------- */
CREATE OR REPLACE VIEW STG_CUSTOMERS AS
SELECT
    c.customer_id, c.customer_unique_id,
    LPAD(c.customer_zip_code_prefix::STRING, 5, '0')  AS zip_prefix_cleaned,  -- leading zeros lost in CSV
    CLEAN_TEXT(c.customer_city) AS customer_city_cleaned,
    UPPER(TRIM(c.customer_state)) AS customer_state,

    -- augmentation: Brazilian macro-region from state
    CASE UPPER(TRIM(c.customer_state))
        WHEN 'SP' THEN 'Southeast' WHEN 'RJ' THEN 'Southeast' WHEN 'MG' THEN 'Southeast' WHEN 'ES' THEN 'Southeast'
        WHEN 'PR' THEN 'South'     WHEN 'SC' THEN 'South'     WHEN 'RS' THEN 'South'
        WHEN 'DF' THEN 'Center-West' WHEN 'GO' THEN 'Center-West' WHEN 'MT' THEN 'Center-West' WHEN 'MS' THEN 'Center-West'
        WHEN 'BA' THEN 'Northeast' WHEN 'PE' THEN 'Northeast' WHEN 'CE' THEN 'Northeast' WHEN 'MA' THEN 'Northeast'
        WHEN 'PB' THEN 'Northeast' WHEN 'RN' THEN 'Northeast' WHEN 'AL' THEN 'Northeast' WHEN 'SE' THEN 'Northeast'
        WHEN 'PI' THEN 'Northeast'
        WHEN 'AM' THEN 'North' WHEN 'PA' THEN 'North' WHEN 'RO' THEN 'North' WHEN 'AC' THEN 'North'
        WHEN 'AP' THEN 'North' WHEN 'RR' THEN 'North' WHEN 'TO' THEN 'North'
        ELSE 'Unknown'
    END AS customer_region
FROM OLIST_DB.RAW.CUSTOMERS c
QUALIFY ROW_NUMBER() OVER (PARTITION BY c.customer_id ORDER BY c._loaded_at DESC) = 1;


/* quick row and uniqueness check:*/ 
 SELECT
    COUNT(*) AS total_rows,
    COUNT(DISTINCT customer_id) AS distinct_customer_ids,
    COUNT(DISTINCT customer_unique_id) AS distinct_unique_customers
FROM STG_CUSTOMERS;


/* Quick check for region counts & 'Unknown' states */
SELECT
    customer_region,
    customer_state,
    COUNT(*) AS rows_count
FROM STG_CUSTOMERS
GROUP BY 1, 2
ORDER BY 1, 3 DESC;





/* ---------------------------------------------------------------------
   STG_ORDER_ITEMS   (resolves: ISS-12)
   Grain: one row per item line in an order.
   --------------------------------------------------------------------- */
CREATE OR REPLACE VIEW STG_ORDER_ITEMS AS
SELECT
    order_id, order_item_id::INT AS order_item_id, product_id, seller_id,
    TRY_TO_TIMESTAMP(shipping_limit_date::STRING) AS shipping_limit_at,
    price::NUMBER(10,2) AS price,
    freight_value::NUMBER(10,2) AS freight_value,
    (price + freight_value)::NUMBER(10,2) AS item_total,
    -- flag: freight costs more than the product (real, but worth noting)
    (freight_value > price) AS is_freight_over_price
FROM OLIST_DB.RAW.ORDER_ITEMS
QUALIFY ROW_NUMBER() OVER (PARTITION BY order_id, order_item_id ORDER BY _loaded_at DESC) = 1;




/* ---------------------------------------------------------------------
   STG_ORDER_PAYMENTS   (resolves: ISS-07, ISS-08)
   Grain: one row per payment (an order can have several).
   --------------------------------------------------------------------- */
CREATE OR REPLACE VIEW STG_ORDER_PAYMENTS AS
SELECT
    order_id, payment_sequential::INT AS payment_sequential,
    -- 'not_defined' is not a real method -> NULL (documented, not imputed)
    NULLIF(LOWER(TRIM(payment_type)), 'not_defined') AS payment_type_cleaned,
    payment_installments::INT AS payment_installments,
    payment_value::NUMBER(10,2) AS payment_value,
    (payment_value = 0) AS is_zero_payment,      -- often vouchers
    (payment_installments = 0) AS is_zero_installments
FROM OLIST_DB.RAW.ORDER_PAYMENTS
QUALIFY ROW_NUMBER() OVER (PARTITION BY order_id, payment_sequential ORDER BY _loaded_at DESC) = 1;


/* ---------------------------------------------------------------------
   STG_ORDER_REVIEWS   (resolves: ISS-02)
   Grain: ONE row per order — some orders have several reviews;
   we keep the most recent answer, the customer's final opinion.
   --------------------------------------------------------------------- */
CREATE OR REPLACE VIEW STG_ORDER_REVIEWS AS
SELECT
    order_id, review_id, review_score::INT AS review_score,
    review_score::INT <= 2                             AS is_negative_review,
    NULLIF(TRIM(review_comment_title), '')             AS review_title,
    NULLIF(TRIM(review_comment_message), '')           AS review_message,
    TRY_TO_TIMESTAMP(review_creation_date::STRING)     AS review_created_at,
    TRY_TO_TIMESTAMP(review_answer_timestamp::STRING)  AS review_answered_at
FROM OLIST_DB.RAW.ORDER_REVIEWS
QUALIFY ROW_NUMBER() OVER (
    PARTITION BY order_id
    ORDER BY TRY_TO_TIMESTAMP(review_answer_timestamp::STRING) DESC) = 1;


/* ---------------------------------------------------------------------
   STG_PRODUCTS   (resolves: ISS-05, ISS-09)
   Grain: one row per product.
   Also fixes Olist's misspelled column names (…_lenght -> …_length).
   --------------------------------------------------------------------- */
CREATE OR REPLACE VIEW STG_PRODUCTS AS
SELECT
    p.product_id,
    p.product_category_name                            AS category_pt,
    -- English name; untranslated -> keep Portuguese; missing -> 'unknown'
    COALESCE(t.product_category_name_english,
             p.product_category_name,
             'unknown')                                AS category_cleaned,
    (p.product_category_name IS NULL)                  AS is_missing_category,
    p.product_name_lenght::INT                         AS name_length,
    p.product_description_lenght::INT                  AS description_length,
    p.product_photos_qty::INT                          AS photos_qty,
    p.product_weight_g::NUMBER                         AS weight_g,
    p.product_length_cm::NUMBER                        AS length_cm,
    p.product_height_cm::NUMBER                        AS height_cm,
    p.product_width_cm::NUMBER                         AS width_cm
FROM OLIST_DB.RAW.PRODUCTS p
LEFT JOIN OLIST_DB.RAW.CATEGORY_TRANSLATION t
       ON p.product_category_name = t.product_category_name
QUALIFY ROW_NUMBER() OVER (PARTITION BY p.product_id ORDER BY p._loaded_at DESC) = 1;


/* ---------------------------------------------------------------------
   STG_SELLERS   (resolves: ISS-06)
   --------------------------------------------------------------------- */
CREATE OR REPLACE VIEW STG_SELLERS AS
SELECT
    seller_id,
    LPAD(seller_zip_code_prefix::STRING, 5, '0')       AS zip_prefix_cleaned,
    CLEAN_TEXT(seller_city)                            AS seller_city_cleaned,
    UPPER(TRIM(seller_state))                          AS seller_state
FROM OLIST_DB.RAW.SELLERS
QUALIFY ROW_NUMBER() OVER (PARTITION BY seller_id ORDER BY _loaded_at DESC) = 1;


/* ---------------------------------------------------------------------
   STG_GEOLOCATION   (resolves: ISS-13, ISS-14)
   RAW has ~1M rows with many per zip prefix. We collapse to ONE row
   per zip (median lat/lng, robust to stray points) and drop points
   outside Brazil before averaging.
   --------------------------------------------------------------------- */
CREATE OR REPLACE VIEW STG_GEOLOCATION AS
SELECT
    LPAD(geolocation_zip_code_prefix::STRING, 5, '0')  AS zip_prefix_cleaned,
    MEDIAN(geolocation_lat)                            AS lat,
    MEDIAN(geolocation_lng)                            AS lng,
    MODE(CLEAN_TEXT(geolocation_city))                 AS city_cleaned,
    MODE(UPPER(geolocation_state))                     AS state
FROM OLIST_DB.RAW.GEOLOCATION
WHERE geolocation_lat BETWEEN -34 AND 6
  AND geolocation_lng BETWEEN -74 AND -34
GROUP BY 1;


/* ---------------------------------------------------------------------
   STG_CUSTOMER_PROFILE   (augmentation for retention analysis)
   Grain: one row per REAL customer (customer_unique_id).
   This is the table that answers "who came back?".
   --------------------------------------------------------------------- */
CREATE OR REPLACE VIEW STG_CUSTOMER_PROFILE AS
SELECT
    c.customer_unique_id,
    MIN(o.purchased_at)                                AS first_order_at,
    DATE_TRUNC('month', MIN(o.purchased_at))::DATE     AS cohort_month,
    MAX(o.purchased_at)                                AS last_order_at,
    COUNT(DISTINCT o.order_id)                         AS order_count,
    COUNT(DISTINCT o.order_id) > 1                     AS is_repeat_customer
FROM STG_ORDERS o
JOIN STG_CUSTOMERS c USING (customer_id)
WHERE o.order_status NOT IN ('canceled', 'unavailable')
GROUP BY 1;


/* Quick check to see total real customers, how many are repeat buyers, and whether the repeat rate matches your earlier 3.12% finding (with canceled/unavailable orders excluded) */
SELECT
    COUNT(*) AS total_unique_customers,
    COUNT_IF(is_repeat_customer) AS repeat_customers,
    ROUND(COUNT_IF(is_repeat_customer) / COUNT(*), 4) AS repeat_rate
FROM STG_CUSTOMER_PROFILE;