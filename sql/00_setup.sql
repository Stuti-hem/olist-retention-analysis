
USE ROLE ACCOUNTADMIN;

-- AUTO_SUSPEND = 60 means it switches itself off after 60 seconds idle, so I don't burn credits.
CREATE WAREHOUSE IF NOT EXISTS ANALYST_WH
  WAREHOUSE_SIZE = 'XSMALL'
  AUTO_SUSPEND = 60
  AUTO_RESUME = TRUE
  INITIALLY_SUSPENDED = TRUE;

-- RESOURCE MONITOR = a safety net. It warns at 80% of 20 credits
-- and stops the warehouse at 100%, so I can't accidentally overspend.
CREATE OR REPLACE RESOURCE MONITOR OLIST_MONITOR
  WITH CREDIT_QUOTA = 20
  TRIGGERS ON 80 PERCENT DO NOTIFY
           ON 100 PERCENT DO SUSPEND;

ALTER WAREHOUSE ANALYST_WH SET RESOURCE_MONITOR = OLIST_MONITOR;

-- DATABASE = the top-level folder for this project
CREATE DATABASE IF NOT EXISTS OLIST_DB;

-- SCHEMAS = sub-folders inside the database, one per stage of my pipeline
CREATE SCHEMA IF NOT EXISTS OLIST_DB.RAW;      -- CSVs loaded exactly as they are
CREATE SCHEMA IF NOT EXISTS OLIST_DB.STAGING;  -- cleaned views
CREATE SCHEMA IF NOT EXISTS OLIST_DB.MARTS;    -- final tables for the dashboard


USE WAREHOUSE ANALYST_WH;
USE DATABASE OLIST_DB;
USE SCHEMA RAW;

-- Check: this should list RAW, STAGING and MARTS
SHOW SCHEMAS IN DATABASE OLIST_DB;
