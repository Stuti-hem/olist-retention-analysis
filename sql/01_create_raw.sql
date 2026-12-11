USE DATABASE OLIST_DB;
USE SCHEMA RAW;

-- FILE FORMAT = instructions for how to read a CSV.
-- SKIP_HEADER = 1 -> ignore the first row (column names)
-- FIELD_OPTIONALLY_ENCLOSED_BY -> text inside "quotes" counts as one value.
--   Olist review comments contain commas and line breaks, so this matters.
-- NULL_IF -> treat empty text as a proper NULL
CREATE OR REPLACE FILE FORMAT CSV_FF
  TYPE = 'CSV'
  SKIP_HEADER = 1
  FIELD_OPTIONALLY_ENCLOSED_BY = '"'
  NULL_IF = ('', 'NULL')
  EMPTY_FIELD_AS_NULL = TRUE;

-- STAGE = the waiting room where your CSV files will sit before loading
CREATE OR REPLACE STAGE LANDING
  FILE_FORMAT = CSV_FF;

-- Check: should run without error and show the stage (currently empty)
SHOW STAGES;

LIST @LANDING;

-- Creating tables. One decision to simplify things: in the RAW tables, every column is plain text (STRING). 
-- RAW means “exactly as it came in”, so nothing can fail to load because of a date or number format. 
-- You convert types later in the STAGING step.

USE DATABASE OLIST_DB;
USE SCHEMA RAW;

-- _file and _loaded_at record where each row came from and when it was loaded

CREATE OR REPLACE TABLE customers (
  customer_id STRING, customer_unique_id STRING, customer_zip_code_prefix STRING,
  customer_city STRING, customer_state STRING,
  _file STRING, _loaded_at TIMESTAMP);

CREATE OR REPLACE TABLE geolocation (
  geolocation_zip_code_prefix STRING, geolocation_lat STRING, geolocation_lng STRING,
  geolocation_city STRING, geolocation_state STRING,
  _file STRING, _loaded_at TIMESTAMP);

CREATE OR REPLACE TABLE order_items (
  order_id STRING, order_item_id STRING, product_id STRING, seller_id STRING,
  shipping_limit_date STRING, price STRING, freight_value STRING,
  _file STRING, _loaded_at TIMESTAMP);

CREATE OR REPLACE TABLE order_payments (
  order_id STRING, payment_sequential STRING, payment_type STRING,
  payment_installments STRING, payment_value STRING,
  _file STRING, _loaded_at TIMESTAMP);

CREATE OR REPLACE TABLE order_reviews (
  review_id STRING, order_id STRING, review_score STRING, review_comment_title STRING,
  review_comment_message STRING, review_creation_date STRING, review_answer_timestamp STRING,
  _file STRING, _loaded_at TIMESTAMP);

CREATE OR REPLACE TABLE orders (
  order_id STRING, customer_id STRING, order_status STRING, order_purchase_timestamp STRING,
  order_approved_at STRING, order_delivered_carrier_date STRING,
  order_delivered_customer_date STRING, order_estimated_delivery_date STRING,
  _file STRING, _loaded_at TIMESTAMP);

-- lenght is misspelled on purpose because that is how it occurs in the original file.

CREATE OR REPLACE TABLE products (
  product_id STRING, product_category_name STRING, product_name_lenght STRING,
  product_description_lenght STRING, product_photos_qty STRING, product_weight_g STRING,
  product_length_cm STRING, product_height_cm STRING, product_width_cm STRING,
  _file STRING, _loaded_at TIMESTAMP);

CREATE OR REPLACE TABLE sellers (
  seller_id STRING, seller_zip_code_prefix STRING, seller_city STRING, seller_state STRING,
  _file STRING, _loaded_at TIMESTAMP);

CREATE OR REPLACE TABLE category_translation (
  product_category_name STRING, product_category_name_english STRING,
  _file STRING, _loaded_at TIMESTAMP);

  SHOW TABLES LIKE 'CATEGORY_TRANSLATION' IN ACCOUNT;

  SHOW TABLES IN SCHEMA OLIST_DB.RAW;