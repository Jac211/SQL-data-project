-- How concentrated is revenue across the catalogue?
--
-- Products are ranked by contribution to profit, with a running share so the
-- long tail is visible. The decile column makes it easy to answer the two
-- questions merchandising usually asks: how few SKUs carry most of the
-- business, and how much of the catalogue earns almost nothing.
--
-- Discontinued products are kept in the ranking. Removing them would flatter
-- the tail, and several of them were still selling for part of the period.

with product_performance as (
    select
        products.product_id,
        products.sku,
        products.product_name,
        products.category,
        products.is_discontinued,
        count(distinct items.order_id)                      as orders,
        sum(items.quantity)                                 as units_sold,
        sum(items.net_revenue_after_returns_usd)            as revenue_usd,
        sum(items.gross_profit_usd)                         as gross_profit_usd,
        round(100.0 * sum(items.quantity) filter (where items.is_returned)
              / nullif(sum(items.quantity), 0), 1)          as return_rate_pct
    from marts.fct_order_items items
    join marts.dim_products products using (product_id)
    where not items.is_cancelled
    group by 1, 2, 3, 4, 5
),

ranked as (
    select
        *,
        row_number() over (order by gross_profit_usd desc)  as profit_rank,
        sum(gross_profit_usd) over ()                       as total_profit,
        sum(gross_profit_usd) over (
            order by gross_profit_usd desc
            rows between unbounded preceding and current row
        )                                                   as running_profit,
        ntile(10) over (order by gross_profit_usd desc)      as profit_decile,
        count(*) over ()                                    as catalogue_size
    from product_performance
)

select
    profit_rank,
    sku,
    product_name,
    category,
    is_discontinued,
    orders,
    units_sold,
    round(revenue_usd, 2)                                   as revenue_usd,
    round(gross_profit_usd, 2)                              as gross_profit_usd,
    return_rate_pct,
    round(100.0 * gross_profit_usd / total_profit, 3)       as pct_of_profit,
    round(100.0 * running_profit / total_profit, 1)         as cumulative_pct_of_profit,
    round(100.0 * profit_rank / catalogue_size, 1)          as cumulative_pct_of_catalogue,
    profit_decile
from ranked
order by profit_rank;
