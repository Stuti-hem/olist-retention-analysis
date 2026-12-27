# Olist Customer Retention Analysis

**Why do 97% of Olist customers never order again, and what should the growth team do about it?**

An end-to-end analytics project on ~99k real orders from Olist, a Brazilian e-commerce marketplace (2016–2018): raw CSVs loaded into **Snowflake**, cleaned and modelled in **SQL**, analysed for retention, and presented in a **Tableau Public** dashboard.

🔗 **[View the interactive dashboard on Tableau Public](https://public.tableau.com/app/profile/stuti.hembrom/viz/OlistRetentionAnalysis_17983196387310/OlistRetentionDashboard)**


---

## TL;DR

- Olist grew **~9.4×** through 2017 (787 → 7,423 orders a month), but **95.5–98.4% of each month's orders came from first-time customers**. It grew by acquiring customers, not keeping them.
- Only **3.04%** of customers ever placed a second order. Excluding same-day split-cart orders, the genuine return rate is **2.17%**.
- **Late delivery hurts:** late orders average **2.27★ vs 4.29★** on time, and a late *first* order cuts genuine repeat purchases by **26.7%** (1.62% vs 2.21%).
- **But late delivery isn't the main cause:** eliminating every late first delivery would add only about **37** returning customers. Even among 5★ customers, **97.65%** never return on another day.
- **Recommendation:** treat delivery as a trust fix, starting in the Northeast, and build a separate second-purchase programme to tackle retention.

---

## Business problem

**Stakeholder:** Head of Growth
**Decision supported:** where to spend the next retention and logistics effort

Questions answered:
1. What are the monthly revenue and order trends, and what drove the biggest spike?
2. How many customers come back, and when?
3. Does late delivery lead to bad reviews, and do bad experiences stop customers returning?
4. Where (which regions) is the problem concentrated?

---

## Architecture

```
Olist CSVs ──► Snowflake RAW ──► STAGING ──────────► MARTS ─────────────► CSV exports ──► Tableau Public
 (9 files)     (all text,         (cleaned views,      (star schema +
               audit columns)      flags, new columns)  summary tables)
```

| Layer | What it holds | Why |
|---|---|---|
| **RAW** | 9 tables, every column `STRING`, plus `_file` and `_loaded_at` audit columns | Exact copy of the source: nothing can fail to load, and every row is traceable |
| **STAGING** | One cleaned view per table | Type conversion, text standardisation, deduplication, flags for problems that can't be fixed, new analysis columns |
| **MARTS** | `FACT_ORDERS`, `FACT_ORDER_ITEMS`, `DIM_CUSTOMER`, `MART_MONTHLY_KPIS`, `MART_COHORT_RETENTION` | Analysis-ready tables with a defined grain |

**Tools:** Snowflake (SQL, stages, `COPY INTO`, views, window functions), Tableau Public, Excel (pivot tables and sparklines during exploration), GitHub

![Snowflake database tree](images/01_database_tree.png)

---

## Data

[Olist Brazilian E-Commerce dataset](https://www.kaggle.com/datasets/olistbr/brazilian-ecommerce): 9 related tables (orders, customers, order items, payments, reviews, products, sellers, geolocation, category translation).

| | Count |
|---|---|
| Orders (raw) | 99,441 |
| Real customers (raw) | 96,096 |
| Valid orders (excluding canceled and unavailable) | 98,207 |
| Valid customers | 94,990 |
| Full months analysed | 20 (Jan 2017 – Aug 2018) |

All 9 tables loaded with **0 rejected rows**, and row counts reconciled with the source files.

---

## Key findings

### 1. Growth came from acquisition, not loyalty
- Orders rose from **787** (Jan 2017) to **7,423** at the Black Friday peak (Nov 2017, **R$1.17M**), then plateaued at ~6.1k–7.2k a month in 2018.
- **Average order value stayed flat** (R$146.67–174.01): growth came from *more orders*, not bigger baskets.
- **95.55–98.37%** of orders every month came from new customers.
- **Nov 2017 decomposition:** orders **+63.25%**, average order value **−6.11%**, revenue **+53.28%** (+R$407,436).
- Under the flat 2018 total, categories traded places: health & beauty (+34.3%) and housewares (+62.1%) grew, while computers & accessories (−53.7%) and sports & leisure (−39.6%) fell.

### 2. Almost nobody comes back
- **3.04%** repeat rate (2,888 of 94,990 customers).
- **28.5%** of those "repeat" customers only re-ordered on the same day (split carts), so the **genuine multi-day repeat rate is 2.17%**.
- Weighted cohort retention: **0.48%** in month 1, then **0.22–0.34%** in months 2–6. There's no gradual drop-off, just a floor near zero.

### 3. Late delivery damages reviews and, modestly, retention
| | Late | On time |
|---|---|---|
| Average review | **2.27★** | **4.29★** |
| Low reviews (1–2★) | **61.0%** | 9.2% |
| Multi-day repeat after the first order | **1.62%** | **2.21%** |

A **−26.7%** relative drop, but only **−0.59 percentage points**, or about **37 customers** if every late first delivery were fixed.

Among customers who reviewed their first order, the multi-day repeat rate rises from **1.77% (1★)** to **2.35% (5★)**. That's a real effect, but small in absolute terms.

### 4. Lateness is concentrated in the North and Northeast
- **Northeast:** **12.8%** of first orders late (2.43% repeat)
- **North:** **8.4%** (2.70%)
- **Southeast:** **6.1%** (3.15%), with 68.5% of all customers

---

## Recommendations

| Team | Recommendation | Why |
|---|---|---|
| **Logistics** | Reduce late deliveries in the Northeast and North first | Lateness there is about 2× the Southeast's, and late orders lose 2 stars on average |
| **Growth / CRM** | Build a second-purchase programme, e.g. a voucher shortly after the first delivery | Even satisfied 5★ customers don't return, so delivery fixes alone can't solve retention |
| **Category** | Test repeat campaigns in replenishable categories such as health & beauty | It's the largest category and the most natural fit for repeat buying *(hypothesis, not yet tested)* |

---

## Data quality

Every issue found was measured and logged in **[logs/issue_log.csv](logs/issues_log_olist.csv)**, with rows affected, % of total, the resolution and an owner team. Issues with a clear source of truth were **fixed**. Issues that would have required guessing were **kept and flagged**, not deleted.

| Issue | Size | Handling |
|---|---|---|
| `customer_id` changes with every order; `customer_unique_id` is the real person | 3,345 extra orders | All customer metrics use `customer_unique_id` |
| Duplicate reviews per order | 551 (0.56%) | Kept the latest review per order |
| Timestamps out of sequence (e.g. handed to the carrier before purchase) | 189 (0.19%) | Kept and flagged |
| Missing product category | 610 products (1.85%) | Labelled `unknown`, flagged, not guessed |
| Duplicate geolocation rows | 981,148 (98.1%) | Collapsed to one row per zip using the median lat/lng |
| Partial months at the edges of the data | 349 orders (0.35%) | Flagged; excluded from trends |
| Canceled and unavailable orders | 1,234 (1.24%) | Excluded from MARTS |

**Validation:** separate check scripts (`05`, `07`) test for:
- no lost rows
- unique, non-NULL keys
- no silent type-conversion failures
- revenue reconciling between tables
- 100% retention in month 0 of every cohort

**One check caught a bug in itself:** the first late-delivery query counted undelivered orders as on time and showed **6.6%**. Using delivered orders as the denominator gave the correct **6.8%**.

![STG_ORDERS view](images/02a_staging_view_sql.png)
![STG_ORDERS view](images/02b_staging_view_results.png)

---

## Definitions

| Metric | Definition |
|---|---|
| **Revenue** | Product price + freight (≈ **R$15.68M** over the 20 full months; ~ R$15.74M including the thin edge months). Product-price-only figures are lower |
| **Repeat rate** | Customers with 2+ valid orders ÷ all customers (3.04%) |
| **Multi-day repeat** | Repeat customers whose last order came on a later day than their first (2.17%) |
| **Late** | Delivered after the estimated date shown to the customer; denominator = delivered orders only |
| **Cohort** | Customers grouped by the month of their first order |
| **Retention (month N)** | Weighted share of a cohort that ordered again N months later |

Why some numbers differ:
- **3.12% vs 3.04%:** the raw repeat rate vs the rate after excluding canceled orders.
- **R$8.39M vs R$15.74M:** top-10 categories' product price vs total revenue (price + freight).

---

## Repository structure

```
├── sql/
│   ├── 00_setup.sql             # warehouse, resource monitor, database, schemas
│   ├── 01_raw_create.sql        # file format, stage, 9 all-text RAW tables
│   ├── 02_load_raw.sql          # COPY INTO + row-count reconciliation
│   ├── 03_profiling.sql         # keys, NULLs, customer_id trap, timestamp checks
│   ├── 04_staging_views.sql     # cleaning views, flags, new columns
│   ├── 05_staging_checks.sql    # validation of the staging layer
│   ├── 06_marts.sql             # star schema + monthly KPIs + cohort retention
│   ├── 07_mart_checks.sql       # validation of the marts
│   ├── 08_analysis.sql          # trends, drill-down, retention analysis
│   ├── 09_exports.sql           # Tableau-ready exports
│   └── 10_issue_log_fill.sql    # measures the remaining data issues
├── logs/
│   ├── issue_log.csv            # every data issue, its size and resolution
│   └── insights_log.csv         # every finding, with its numbers and type
├── exports/                     # CSVs used by the Tableau dashboard
└── images/                      # dashboard and Snowflake screenshots
```

---

## How to reproduce

1. Download the dataset from [Kaggle](https://www.kaggle.com/datasets/olistbr/brazilian-ecommerce).
2. In a Snowflake account (the free trial works), run `sql/00_setup.sql` and `01_raw_create.sql`.
3. Upload the 9 CSVs to the `LANDING` stage, then run `02_load_raw.sql`.
4. Run files `03` to `08` in order. Files `05` and `07` should return the expected results noted in their comments.
5. Run `09_exports.sql`, download the results as CSVs, and connect them in Tableau.

---

## Limitations and future work

- **Correlation, not causation:** Northeast orders are both later *and* pay more freight relative to price, so the two effects can't be separated. An A/B test (e.g. faster delivery or a voucher for a random group of customers) would be needed to prove cause.
- **Small groups:** some slices (e.g. 2★ customers, about 50 returning) are too small for precise comparisons.
- **Future work:**
  - repeat rate by first-order category
  - seller-level lateness
  - time to second order
  - automated refresh of the marts with Snowflake Tasks or dbt

![Query profile](images/03_query_profile.png)
