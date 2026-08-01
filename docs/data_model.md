# Data model

Three layers, each with a different job.

| Layer | Materialisation | Purpose |
| --- | --- | --- |
| `raw` | Tables loaded from CSV | Source extracts, landed exactly as received |
| `staging` | Views | Cleaning, deduplication, type and vocabulary normalisation |
| `marts` | Tables | Star schema the analysis queries read from |

Staging is views because it is cheap to recompute and should never drift from
raw. Marts are tables because the analysis queries hit them repeatedly and
several involve window functions over the full order history.

## Star schema

```mermaid
erDiagram
    dim_customers ||--o{ fct_orders : places
    dim_customers ||--o{ fct_sessions : browses
    fct_orders    ||--|{ fct_order_items : contains
    dim_products  ||--o{ fct_order_items : "sold as"
    dim_date      ||--o{ fct_orders : "ordered on"

    dim_customers {
        bigint  customer_id PK
        varchar country
        varchar acquisition_channel
        date    signup_date
        date    cohort_month
        date    first_order_date
        date    latest_order_date
        integer orders_count
        decimal lifetime_net_revenue_usd
        decimal lifetime_gross_profit_usd
        boolean is_repeat_customer
        integer days_since_last_order
    }
    dim_products {
        bigint  product_id PK
        varchar sku
        varchar category
        varchar subcategory
        decimal unit_cost
        decimal list_price
        boolean is_discontinued
    }
    fct_orders {
        bigint  order_id PK
        bigint  customer_id FK
        date    order_date
        varchar status
        varchar order_channel
        varchar currency
        decimal net_revenue_usd
        decimal refund_usd
        decimal gross_profit_usd
        integer customer_order_seq
        integer delivery_days
        boolean is_late_delivery
    }
    fct_order_items {
        bigint  order_item_id PK
        bigint  order_id FK
        bigint  product_id FK
        integer quantity
        decimal net_revenue_usd
        decimal cogs_usd
        decimal gross_profit_usd
        boolean is_returned
    }
    fct_sessions {
        bigint  session_id PK
        bigint  customer_id FK
        date    session_date
        varchar device
        varchar channel
        boolean added_to_cart
        boolean started_checkout
        boolean purchased
    }
```

`marts.dim_date` is a date spine covering the order history.
`marts.warehouse_meta` holds a single row with `as_of_date`, the latest order
date in the warehouse. Every recency and eligibility calculation reads from it
instead of `current_date`, so results do not change depending on when the
project is run.

## Grain

| Table | One row per |
| --- | --- |
| `dim_customers` | customer, after duplicate accounts are merged |
| `dim_products` | product |
| `dim_date` | calendar day |
| `fct_orders` | order, including cancelled ones |
| `fct_order_items` | order line |
| `fct_sessions` | browsing session |

## Conventions

These are the decisions that would otherwise be invisible in the numbers.

**Currency.** Orders are placed in the customer's local currency (USD, GBP,
EUR, CAD, AUD). Every amount in the marts is converted to USD at the closing
rate for the order date, joined from `staging.stg_fx_rates`. Refunds are
converted at the order date rate as well, not the rate on the day the refund
was issued: a refund reverses a sale, and holding both at the same rate means a
full refund nets to exactly zero rather than leaving an FX residue behind.
Product costs are held centrally in USD and are not converted.

**Cancelled orders.** Kept in `fct_orders` with `is_cancelled = true` so
cancellation rates can be measured, and excluded from every revenue query with
`where not is_cancelled`. They are not counted in `customer_order_seq`, so a
cancelled order does not make somebody look like a repeat buyer.

**Returns.** A full refund reverses both revenue and cost of goods, on the
assumption the unit is restocked and resold. A partial refund, which is around
12% of returns and usually a goodwill adjustment, reduces revenue but leaves
cost in place. The cost of processing a return is not in this dataset, so
return-adjusted margin is a ceiling.

**Revenue definitions.**

| Column | Meaning |
| --- | --- |
| `gross_revenue_usd` | Quantity times unit price, before discount |
| `discount_usd` | Promotional discount applied to the line |
| `net_revenue_usd` | Gross less discount. This is "revenue" unless stated otherwise |
| `refund_usd` | Refunds issued against the line |
| `net_revenue_after_returns_usd` | Net revenue less refunds |
| `cogs_usd` | Cost of goods, zero for fully refunded lines |
| `gross_profit_usd` | Net revenue after returns, less cost of goods |

Customer-paid shipping sits in `shipping_charged_usd` and is deliberately not
part of revenue, since it is close to a pass-through to the carrier.

**Delivery SLA.** The promised delivery window per destination is held as a
literal in `sql/03_marts/04_fct_orders.sql` (5 days for the US and UK, 6 for
Germany and France, 7 for Canada, 9 for Australia). In a production warehouse
this belongs in a seed table maintained by the operations team.

## Source data and its defects

The extracts in `data/raw` are generated by `scripts/generate_data.py` from a
fixed seed. They deliberately contain the kinds of problems that arrive with
real source data, and the staging layer exists to deal with them.

| Defect | Volume in raw | Handling |
| --- | --- | --- |
| Internal QA accounts on `@solstice-internal.test` | 38 customers, 60 orders | Excluded in `stg_customers` |
| Same person registered twice, email differing by case | 66 duplicate accounts | Merged to the earliest account in `stg_customer_accounts`; orders re-pointed at the surviving id |
| Country entered 16 different ways (`US`, `USA`, `  United States`, `' FRANCE '`) | all rows exposed | Mapped to a canonical list; an unmapped value becomes `Unknown` and fails a test |
| `shipping_country` missing | 215 orders | Falls back to the customer's country, flagged by `shipping_country_imputed` |
| `delivered_at` earlier than `shipped_at` | 63 orders | Timestamps reordered, flagged by `has_timestamp_defect` |
| Line items duplicated by a re-run of the extract job | 30 rows | Deduplicated on `order_item_id` |
| Line items whose parent order is missing | 25 rows | Dropped; a test asserts none reach the marts |
| Quantity zero or negative | 81 rows | Dropped |

Cleaning removes 104 of 12,104 customer rows and 195 of 39,846 line items. A
side effect worth knowing about: 15 orders lose every one of their lines and
therefore disappear from `fct_orders` entirely. That is reported by the
warn-level check in `sql/05_tests/06_completeness.sql` rather than hidden,
because a rising count there would mean the source extract is degrading.

## Clickstream coverage

Session tracking was rebuilt on 1 October 2025 and earlier events were not
backfilled, so `fct_sessions` covers Q4 2025 only (125,310 sessions from
267,005 events). Anything derived from sessions is quarter-scoped and cannot be
compared with the two-year order history. This is the most common reason a
funnel number and an order number refuse to reconcile, so it is worth stating
plainly rather than discovering later.
