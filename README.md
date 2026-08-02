# Solstice Outdoors analytics warehouse

[![build](https://github.com/Jac211/SQL-data-project/actions/workflows/ci.yml/badge.svg)](https://github.com/Jac211/SQL-data-project/actions/workflows/ci.yml)

An end-to-end SQL analytics project for a fictional online outdoor gear
retailer: raw extracts land in a warehouse, get cleaned into a star schema,
get tested, and get analysed. Two years of orders, 12,000 customers, a quarter
of clickstream, marketing spend and multi-currency revenue.

The analysis is in `sql/04_analysis` and the write-up is in
[`docs/findings.md`](docs/findings.md). The four things it found:

- Revenue grew 88% year on year, but 67% of customers have only ever ordered
  once — growth is being bought, not retained.
- Of four paid channels, only paid search returns clearly more than it costs.
  Display returns $0.86 of gross profit per dollar and has absorbed $159,778.
- Android checkout completes at 48% against 74% on iOS, with no difference at
  any earlier funnel step. Worth about $108,000 in Q4 2025.
- A carrier change broke delivery in Germany and France for ten weeks. Late
  deliveries are followed by an 11 point drop in the 90-day reorder rate.

## Running it

Needs Python 3.9+ and one dependency, DuckDB. The source CSVs are committed, so
there is nothing to download.

```bash
make setup     # pip install duckdb
make all       # build the warehouse, run the tests, run the analysis
```

`make all` takes a few seconds and produces `warehouse.duckdb` plus a CSV
per analysis query in `analysis/output`. Other targets:

```bash
make data      # regenerate the source CSVs from the seed
make build     # rebuild the warehouse only
make test      # run the data quality assertions
make analysis  # rerun the analysis queries
make clean     # remove the warehouse and generated results
```

To poke at the warehouse directly:

```python
import duckdb
con = duckdb.connect("warehouse.duckdb", read_only=True)
con.sql("select * from marts.fct_orders limit 5").show()
```

## Layout

```
data/raw/            gzipped source extracts, as they would arrive from source systems
sql/00_schema/       raw landing tables
sql/01_load/         CSV load
sql/02_staging/      cleaning and normalisation (views)
sql/03_marts/        star schema (tables)
sql/04_analysis/     12 analysis queries, one business question each
sql/05_tests/        data quality assertions
scripts/             data generator and the runners for build, test and analysis
analysis/output/     query results as CSV, refreshed by make analysis
docs/                data model and findings
```

## The warehouse

Three layers, described in full in [`docs/data_model.md`](docs/data_model.md).

`raw` holds the source extracts exactly as received, including their defects.
`staging` is a set of views that clean them: merging duplicate accounts,
normalising 16 different spellings of country, repairing delivery timestamps
that arrived out of order, dropping internal test orders and orphaned line
items. `marts` is the star schema the analysis reads — `fct_orders`,
`fct_order_items`, `fct_sessions` and their dimensions, with revenue converted
from five currencies to USD at the rate for each order date.

The defects in the raw layer are deliberate and documented. They are there
because cleaning them is most of the work in a real analytics job, and because
it gives the tests something to defend.

## Analysis queries

| Query | Question |
| --- | --- |
| `01_monthly_revenue_trend` | How is revenue trending once seasonality is smoothed? |
| `02_cohort_retention` | How many customers come back, and in which month? |
| `03_ltv_by_acquisition_channel` | What is a customer worth by channel, and does the channel pay back? |
| `04_marketing_efficiency` | What does each paid channel cost per customer acquired? |
| `05_rfm_segmentation` | Who are the customers worth keeping? |
| `06_category_profitability` | Which categories make money after returns? |
| `07_product_revenue_concentration` | How concentrated is profit across the catalogue? |
| `08_repeat_purchase_timing` | When do customers come back, and how does that vary by channel? |
| `09_checkout_funnel` | Where do sessions drop out, and does it differ by device? |
| `10_basket_affinity` | Which product groups get bought together? |
| `11_delivery_performance` | Are we hitting the delivery promise, by destination and month? |
| `12_late_delivery_impact` | Does a late delivery cost future orders? |

Between them they cover CTEs, window functions, `filter` aggregates, self-joins,
lateral joins, `ntile`, percentiles, cohort grids and running totals. Each file
opens with the business question it answers and the caveats that come with the
answer — right-censored return windows, cohorts too young to compare, funnel
data that only covers one quarter.

## Data quality

`make test` runs the assertions in `sql/05_tests`. Each is a query that returns
the rows that break a rule, so an empty result is a pass, and files marked
`-- severity: warn` report without failing the build.

```
pass   01_primary_key_uniqueness
pass   02_referential_integrity
pass   03_staging_cleanup
pass   04_financial_consistency
pass   05_business_rules
WARN   06_completeness  (15 violating rows)
         orders lost between staging and marts: 15
```

They cover primary keys, referential integrity, whether each defect in the raw
layer was actually removed, whether the money reconciles between line items and
orders, and business rules like order sequences being contiguous per customer.
Two of them caught real bugs while this was being built: full refunds were
exceeding line revenue because refunds and revenue were being converted at
different exchange rates, and order sequence numbers had gaps because they were
calculated before the join that drops orders with no valid lines.

The warning is expected. 15 orders lose every line item during cleaning and
therefore never reach the marts. It is reported rather than hidden, because a
rising count there would mean the source extract is degrading.

The CI workflow runs the whole thing on every push, and also regenerates the
source CSVs from the seed to confirm they still match what is committed.

## About the data

The dataset is synthetic, generated by `scripts/generate_data.py` from a fixed
seed using only the standard library. Names and emails are fabricated and use
reserved example domains.

It is synthetic because a public dataset clean enough to be useful is usually
too clean to be interesting, and the interesting part of this work is the
modelling and the cleaning. The generator builds in the structure the analysis
then has to find: channels with different retention curves, a carrier incident,
a checkout problem on one platform, categories with different return rates.
Every number in the findings is a genuine query result, but the relationships
behind them were designed rather than discovered, which is why the findings
document says so at the top.
