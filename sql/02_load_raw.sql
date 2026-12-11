-- Each COPY reads one CSV from the stage and fills one table.
-- $1, $2... = the 1st, 2nd... column of the CSV.
-- ON_ERROR = CONTINUE -> skip a bad row instead of stopping everything.

USE WAREHOUSE ANALYST_WH;
USE DATABASE OLIST_DB;
USE SCHEMA RAW;

COPY INTO customers FROM (
  SELECT $1,$2,$3,$4,$5, METADATA$FILENAME, CURRENT_TIMESTAMP()
  FROM @LANDING/olist_customers_dataset.csv)
  FILE_FORMAT = (FORMAT_NAME = CSV_FF) ON_ERROR = CONTINUE;

COPY INTO geolocation FROM (
  SELECT $1,$2,$3,$4,$5, METADATA$FILENAME, CURRENT_TIMESTAMP()
  FROM @LANDING/olist_geolocation_dataset.csv)
  FILE_FORMAT = (FORMAT_NAME = CSV_FF) ON_ERROR = CONTINUE;

COPY INTO order_items FROM (
  SELECT $1,$2,$3,$4,$5,$6,$7, METADATA$FILENAME, CURRENT_TIMESTAMP()
  FROM @LANDING/olist_order_items_dataset.csv)
  FILE_FORMAT = (FORMAT_NAME = CSV_FF) ON_ERROR = CONTINUE;

COPY INTO order_payments FROM (
  SELECT $1,$2,$3,$4,$5, METADATA$FILENAME, CURRENT_TIMESTAMP()
  FROM @LANDING/olist_order_payments_dataset.csv)
  FILE_FORMAT = (FORMAT_NAME = CSV_FF) ON_ERROR = CONTINUE;

COPY INTO order_reviews FROM (
  SELECT $1,$2,$3,$4,$5,$6,$7, METADATA$FILENAME, CURRENT_TIMESTAMP()
  FROM @LANDING/olist_order_reviews_dataset.csv)
  FILE_FORMAT = (FORMAT_NAME = CSV_FF) ON_ERROR = CONTINUE;

COPY INTO orders FROM (
  SELECT $1,$2,$3,$4,$5,$6,$7,$8, METADATA$FILENAME, CURRENT_TIMESTAMP()
  FROM @LANDING/olist_orders_dataset.csv)
  FILE_FORMAT = (FORMAT_NAME = CSV_FF) ON_ERROR = CONTINUE;

COPY INTO products FROM (
  SELECT $1,$2,$3,$4,$5,$6,$7,$8,$9, METADATA$FILENAME, CURRENT_TIMESTAMP()
  FROM @LANDING/olist_products_dataset.csv)
  FILE_FORMAT = (FORMAT_NAME = CSV_FF) ON_ERROR = CONTINUE;

COPY INTO sellers FROM (
  SELECT $1,$2,$3,$4, METADATA$FILENAME, CURRENT_TIMESTAMP()
  FROM @LANDING/olist_sellers_dataset.csv)
  FILE_FORMAT = (FORMAT_NAME = CSV_FF) ON_ERROR = CONTINUE;

COPY INTO category_translation FROM (
  SELECT $1,$2, METADATA$FILENAME, CURRENT_TIMESTAMP()
  FROM @LANDING/product_category_name_translation.csv)
  FILE_FORMAT = (FORMAT_NAME = CSV_FF) ON_ERROR = CONTINUE;

-- Row counts
SELECT 'customers' t, COUNT(*) n FROM customers UNION ALL
SELECT 'geolocation', COUNT(*) FROM geolocation UNION ALL
SELECT 'order_items', COUNT(*) FROM order_items UNION ALL
SELECT 'order_payments', COUNT(*) FROM order_payments UNION ALL
SELECT 'order_reviews', COUNT(*) FROM order_reviews UNION ALL
SELECT 'orders', COUNT(*) FROM orders UNION ALL
SELECT 'products', COUNT(*) FROM products UNION ALL
SELECT 'sellers', COUNT(*) FROM sellers UNION ALL
SELECT 'category_translation', COUNT(*) FROM category_translation;