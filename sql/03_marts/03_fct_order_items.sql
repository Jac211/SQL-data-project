-- Line-item fact table, one row per sold unit group.
--
-- Currency: orders are booked in the customer's local currency and converted
-- to USD at the closing rate for the order date. Refunds are converted at the
-- order-date rate too, not the rate on the day the refund was issued. A refund
-- reverses a sale, so holding both sides at the same rate means a full refund
-- nets to zero instead of leaving an FX residue that would otherwise show up
-- as revenue on a product nobody kept.
--
-- Returns: a full refund reverses both the revenue and the cost of goods, on
-- the assumption that the unit is restocked and resold. A partial refund
-- (roughly 12% of returns, typically a goodwill adjustment) reduces revenue
-- only. See docs/data_model.md for the reasoning behind that convention.

create or replace table marts.fct_order_items as
with item_returns as (
    select
        returns.order_item_id,
        sum(returns.refund_amount * fx.rate_to_usd)          as refund_usd,
        bool_or(returns.is_full_refund)                      as is_full_refund,
        min(returns.return_date)                             as return_date,
        arg_min(returns.reason, returns.returned_at)         as return_reason
    from staging.stg_returns returns
    join staging.stg_orders orders
        on returns.order_id = orders.order_id
    join staging.stg_fx_rates fx
        on fx.rate_date = orders.order_date
       and fx.currency = orders.currency
    group by returns.order_item_id
)

select
    items.order_item_id,
    items.order_id,
    orders.customer_id,
    items.product_id,
    orders.order_date,
    orders.order_month,
    orders.is_cancelled,
    orders.currency,
    fx.rate_to_usd,

    items.quantity,
    items.unit_price                                          as unit_price_local,
    items.gross_amount                                        as gross_amount_local,
    items.discount_amount                                     as discount_local,
    items.net_amount                                          as net_amount_local,

    round(items.gross_amount * fx.rate_to_usd, 2)             as gross_revenue_usd,
    round(items.discount_amount * fx.rate_to_usd, 2)          as discount_usd,
    round(items.net_amount * fx.rate_to_usd, 2)               as net_revenue_usd,
    round(coalesce(item_returns.refund_usd, 0), 2)            as refund_usd,
    round(items.net_amount * fx.rate_to_usd
          - coalesce(item_returns.refund_usd, 0), 2)          as net_revenue_after_returns_usd,

    -- Product costs are held centrally in USD, so no conversion is needed.
    round(case
        when coalesce(item_returns.is_full_refund, false) then 0
        else items.quantity * products.unit_cost
    end, 2)                                                   as cogs_usd,
    round(items.net_amount * fx.rate_to_usd
          - coalesce(item_returns.refund_usd, 0)
          - case
                when coalesce(item_returns.is_full_refund, false) then 0
                else items.quantity * products.unit_cost
            end, 2)                                           as gross_profit_usd,

    item_returns.order_item_id is not null                    as is_returned,
    coalesce(item_returns.is_full_refund, false)              as is_full_refund,
    item_returns.return_date,
    item_returns.return_reason
from staging.stg_order_items items
join staging.stg_orders orders
    on items.order_id = orders.order_id
join staging.stg_products products
    on items.product_id = products.product_id
join staging.stg_fx_rates fx
    on fx.rate_date = orders.order_date
   and fx.currency = orders.currency
left join item_returns
    on items.order_item_id = item_returns.order_item_id;
