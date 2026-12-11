/* =====================================================================
   08_analysis.sql  —  Phase 4: explore the data, answer the questions
   ---------------------------------------------------------------------
   Main question: why do most Olist customers never order again, and
   what should the business do about it?
   Each block = one question. Run it, read the result, write the finding
   in logs/insights_log.csv. "Export" = download results as CSV
   (the download icon above the results grid) for Excel / Tableau.
   Partial months are excluded from trends (is_partial_period).
   ===================================================================== */

USE WAREHOUSE ANALYST_WH;
USE DATABASE OLIST_DB;
USE SCHEMA MARTS;


/* =====================================================================
   PART A — OVERVIEW: what does the business look like over time?
   ===================================================================== */

-- A1. Monthly trend: orders, revenue, AOV, % late, reviews.
--     Look for: the biggest spike, any dip, the overall direction.
SELECT *
FROM MART_MONTHLY_KPIS
WHERE NOT is_partial_period
ORDER BY order_month;


-- A2. Heatmap data: revenue by month x top 10 categories.
--     Export -> Excel pivot (rows = month, columns = category)
--     -> conditional formatting colour scale.
WITH top_categories AS (
    SELECT category
    FROM FACT_ORDER_ITEMS
    GROUP BY category
    ORDER BY SUM(price) DESC
    LIMIT 10
)
SELECT
    i.order_month,
    i.category,
    ROUND(SUM(i.price), 0) AS revenue
FROM FACT_ORDER_ITEMS i
JOIN top_categories t ON i.category = t.category
WHERE NOT i.is_partial_period
GROUP BY 1, 2
ORDER BY 1, 2;


-- A3. Sparkline data: monthly revenue by region.
--     Export -> Excel pivot (rows = region, columns = month) -> Insert > Sparklines.
SELECT
    customer_region,
    order_month,
    ROUND(SUM(order_value), 0) AS revenue
FROM FACT_ORDERS
WHERE NOT is_partial_period
GROUP BY 1, 2
ORDER BY 1, 2;


/* =====================================================================
   PART B — DRILL DOWN: explain the biggest movement you found in A1.
   Revenue = orders x average order value (AOV). Find which one moved,
   then which category / region drove it.
   Set the two months below to the spike (or dip) and the month before.
   ===================================================================== */

SET month_now    = '2017-11-01';   -- the month that moved (Black Friday 2017)
SET month_before = '2017-10-01';   -- the month you compare against


-- B1. Did orders or AOV drive the change?
SELECT
    order_month,
    COUNT(*)                               AS orders,
    ROUND(SUM(order_value) / COUNT(*), 2)  AS aov,
    ROUND(SUM(order_value), 0)             AS revenue
FROM FACT_ORDERS
WHERE order_month IN ($month_now, $month_before)
GROUP BY 1
ORDER BY 1;


-- B2. Which categories explain the change? (back-of-envelope)
--     share_of_change = this category's change / total change.
WITH by_cat AS (
    SELECT
        category,
        SUM(IFF(order_month = $month_now,    price, 0)) AS rev_now,
        SUM(IFF(order_month = $month_before, price, 0)) AS rev_before
    FROM FACT_ORDER_ITEMS
    WHERE order_month IN ($month_now, $month_before)
    GROUP BY category
)
SELECT
    category,
    ROUND(rev_before, 0)                                   AS rev_before,
    ROUND(rev_now, 0)                                      AS rev_now,
    ROUND(rev_now - rev_before, 0)                         AS change,
    ROUND(100 * (rev_now - rev_before)
          / SUM(rev_now - rev_before) OVER (), 1)          AS pct_of_total_change
FROM by_cat
ORDER BY change DESC
LIMIT 10;


-- B3. Same split by region.
SELECT
    customer_region,
    ROUND(SUM(IFF(order_month = $month_before, order_value, 0)), 0) AS rev_before,
    ROUND(SUM(IFF(order_month = $month_now,    order_value, 0)), 0) AS rev_now,
    ROUND(SUM(IFF(order_month = $month_now, order_value, -order_value)), 0) AS change
FROM FACT_ORDERS
WHERE order_month IN ($month_now, $month_before)
GROUP BY 1
ORDER BY change DESC;


/* =====================================================================
   PART C — RETENTION: the main question.
   Always look at n_customers too: a % from a tiny group means little.
   ===================================================================== */

-- C1. The headline: how many customers ever come back?
SELECT
    COUNT(*)                                       AS customers,
    SUM(IFF(is_repeat, 1, 0))                      AS repeat_customers,
    ROUND(100 * AVG(IFF(is_repeat, 1, 0)), 2)      AS pct_repeat
FROM DIM_CUSTOMER;

DESCRIBE TABLE DIM_CUSTOMER;
SELECT
    COUNT_IF(DATEDIFF('day', first_order_at, last_order_at) = 0) AS same_day_only_repeats,
    COUNT_IF(DATEDIFF('day', first_order_at, last_order_at) > 0) AS multi_day_repeats
FROM DIM_CUSTOMER
WHERE is_repeat;




-- C2. Cohort retention: average % of a cohort that orders again
--     1, 2, 3 ... 6 months after their first order.
SELECT
    months_since_first,
    ROUND(AVG(retention_pct), 2) AS avg_retention_pct,
    COUNT(*)                     AS cohorts_averaged
FROM MART_COHORT_RETENTION
WHERE months_since_first BETWEEN 1 AND 6
GROUP BY 1
ORDER BY 1;

/* Some checks due to unexpected output for some parts of previous query */ 

SELECT MAX(order_month) AS latest_full_month
FROM FACT_ORDER_ITEMS
WHERE NOT is_partial_period;

WITH cohorts AS (
    SELECT cohort_month, COUNT(*) AS cohort_size
    FROM DIM_CUSTOMER
    WHERE cohort_month >= '2017-01-01'
    GROUP BY 1
),

mature AS (
    SELECT
        r.months_since_first,
        SUM(r.active_customers) AS retained_buyers
    FROM MART_COHORT_RETENTION r
    WHERE r.cohort_month >= '2017-01-01'
      AND r.months_since_first BETWEEN 1 AND 6
    GROUP BY 1
),
eligible AS (
    SELECT
        m.months_since_first,
        SUM(c.cohort_size) AS eligible_buyers
    FROM mature m
    JOIN cohorts c
      ON DATEDIFF('month', c.cohort_month, DATE '2018-08-01') >= m.months_since_first
    GROUP BY 1
)
SELECT
    m.months_since_first,
    m.retained_buyers,
    e.eligible_buyers,
    ROUND(100 * m.retained_buyers / e.eligible_buyers, 2) AS weighted_retention_pct
FROM mature m
JOIN eligible e USING (months_since_first)
ORDER BY 1;













-- C3. Link 1 of the chain: does a late delivery mean a worse review?
SELECT
    CASE WHEN is_late THEN 'late' ELSE 'on time' END AS delivery,
    COUNT(*)                                         AS orders,
    ROUND(AVG(review_score), 2)                      AS avg_review,
    ROUND(100 * AVG(IFF(is_low_review, 1, 0)), 1)    AS pct_low_review
FROM FACT_ORDERS
WHERE is_late IS NOT NULL          -- delivered orders only
GROUP BY 1;





-- C4. Link 2: does a late FIRST order mean the customer doesn't come back?
SELECT
    CASE WHEN first_order_is_late THEN 'late' ELSE 'on time' END AS first_order,
    COUNT(*)                                                     AS customers,
    ROUND(100 * AVG(IFF(is_repeat, 1, 0)), 2)                    AS pct_repeat
FROM DIM_CUSTOMER
WHERE first_order_is_late IS NOT NULL
GROUP BY 1;

SELECT
    CASE WHEN first_order_is_late THEN 'late' ELSE 'on time' END AS first_order,
    COUNT(*)                                                     AS customers,
    ROUND(100 * AVG(IFF(is_repeat, 1, 0)), 2)                    AS pct_repeat,
    ROUND(100 * AVG(IFF(
        is_repeat AND DATEDIFF('day', first_order_at, last_order_at) > 0,
        1, 0
    )), 2)                                                       AS pct_multiday_repeat
FROM DIM_CUSTOMER
WHERE first_order_is_late IS NOT NULL
GROUP BY 1;




-- C5. Link 3: does a bad first review mean the customer doesn't come back?
SELECT
    first_order_review_score,
    COUNT(*)                                       AS customers,
    ROUND(100 * AVG(IFF(is_repeat, 1, 0)), 2)      AS pct_repeat
FROM DIM_CUSTOMER
WHERE first_order_review_score IS NOT NULL
GROUP BY 1
ORDER BY 1;

/* Check whether day-0 noise is what kept 1★ propped up: */
SELECT
    first_order_review_score,
    COUNT(*)                                       AS customers,
    ROUND(100 * AVG(IFF(is_repeat, 1, 0)), 2)      AS pct_repeat,
    ROUND(100 * AVG(IFF(
        is_repeat AND DATEDIFF('day', first_order_at, last_order_at) > 0,
        1, 0
    )), 2)                                         AS pct_multiday_repeat
FROM DIM_CUSTOMER
WHERE first_order_review_score IS NOT NULL
GROUP BY 1
ORDER BY 1;




-- C6. Where is the problem concentrated? Late % and repeat % by region.
SELECT
    d.customer_region,
    COUNT(*)                                                       AS customers,
    ROUND(100 * AVG(IFF(d.is_repeat, 1, 0)), 2)                    AS pct_repeat,
    ROUND(100 * AVG(CASE WHEN d.first_order_is_late THEN 1
                         WHEN NOT d.first_order_is_late THEN 0 END), 1) AS pct_first_order_late
FROM DIM_CUSTOMER d
GROUP BY 1
ORDER BY pct_first_order_late DESC;