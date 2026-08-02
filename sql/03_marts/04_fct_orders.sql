-- Order-level fact table.
--
-- Revenue columns are rolled up from marts.fct_order_items and exclude
-- customer-paid shipping, which is reported separately as shipping_charged_usd.
--
-- customer_order_seq counts only orders that were not cancelled, so a
-- cancelled order does not make a customer look like a repeat buyer. Cancelled
-- orders are kept in the table (they matter for cancellation-rate reporting)
-- and carry a null sequence number.

create or replace table marts.fct_orders as
with item_rollup as (
    select
        order_id,
        count(*)                                as line_count,
        sum(quantity)                           as unit_count,
        count(distinct product_id)              as distinct_product_count,
        sum(gross_revenue_usd)                  as gross_revenue_usd,
        sum(discount_usd)                       as discount_usd,
        sum(net_revenue_usd)                    as net_revenue_usd,
        sum(refund_usd)                         as refund_usd,
        sum(net_revenue_after_returns_usd)      as net_revenue_after_returns_usd,
        sum(cogs_usd)                           as cogs_usd,
        sum(gross_profit_usd)                   as gross_profit_usd,
        bool_or(is_returned)                    as has_return
    from marts.fct_order_items
    group by order_id
),

-- Delivery commitments published on the shipping policy page.
delivery_sla (sla_country, promised_days) as (
    values ('United States', 5),
           ('United Kingdom', 5),
           ('Canada', 7),
           ('Germany', 6),
           ('France', 6),
           ('Australia', 9)
),

-- Sequence numbers are calculated over the orders that survive into this table,
-- not over staging. A handful of orders lose every line item during cleaning,
-- and numbering before that join would leave gaps that make a customer's
-- second order look like their third.
orders_in_scope as (
    select orders.*
    from staging.stg_orders orders
    join item_rollup using (order_id)
),

sequenced as (
    select
        order_id,
        row_number() over (
            partition by customer_id
            order by ordered_at, order_id
        )                                       as customer_order_seq,
        lag(order_date) over (
            partition by customer_id
            order by ordered_at, order_id
        )                                       as previous_order_date
    from orders_in_scope
    where not is_cancelled
)

select
    orders.order_id,
    orders.customer_id,
    orders.ordered_at,
    orders.order_date,
    orders.order_month,
    orders.status,
    orders.is_cancelled,
    orders.order_channel,
    orders.promo_code,
    orders.used_promo,
    orders.currency,
    fx.rate_to_usd,
    orders.shipping_country,
    orders.shipping_country_imputed,

    customers.country                                    as customer_country,
    customers.acquisition_channel,
    customers.is_paid_acquisition,
    customers.cohort_month,

    sequenced.customer_order_seq,
    sequenced.customer_order_seq = 1                     as is_first_order,
    date_diff('day', sequenced.previous_order_date, orders.order_date) as days_since_previous_order,

    item_rollup.line_count,
    item_rollup.unit_count,
    item_rollup.distinct_product_count,
    item_rollup.gross_revenue_usd,
    item_rollup.discount_usd,
    item_rollup.net_revenue_usd,
    item_rollup.refund_usd,
    item_rollup.net_revenue_after_returns_usd,
    item_rollup.cogs_usd,
    item_rollup.gross_profit_usd,
    item_rollup.has_return,
    round(orders.shipping_cost * fx.rate_to_usd, 2)      as shipping_charged_usd,
    round(item_rollup.discount_usd / nullif(item_rollup.gross_revenue_usd, 0), 4) as discount_rate,

    orders.shipped_at,
    orders.delivered_at,
    orders.delivery_days,
    delivery_sla.promised_days,
    case
        when orders.delivery_days is null then null
        else orders.delivery_days > delivery_sla.promised_days
    end                                                  as is_late_delivery,
    orders.has_timestamp_defect
from orders_in_scope orders
join staging.stg_customers customers
    on orders.customer_id = customers.customer_id
join item_rollup
    on orders.order_id = item_rollup.order_id
join staging.stg_fx_rates fx
    on fx.rate_date = orders.order_date
   and fx.currency = orders.currency
left join sequenced
    on orders.order_id = sequenced.order_id
left join delivery_sla
    on orders.shipping_country = delivery_sla.sla_country;
