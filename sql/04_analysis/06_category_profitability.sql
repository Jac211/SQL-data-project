-- Which categories actually make money once returns are accounted for?
--
-- Revenue rank and contribution rank are reported side by side because they
-- disagree. Categories with high return rates give back a large slice of their
-- revenue, and the cost of processing those returns is not even in this
-- dataset - the gap shown here is the floor, not the ceiling.
--
-- Return rate is measured on units rather than orders, since a single order can
-- contain both kept and returned lines.

with lines as (
    select
        items.*,
        products.category,
        products.subcategory
    from marts.fct_order_items items
    join marts.dim_products products using (product_id)
    where not items.is_cancelled
),

by_category as (
    select
        category,
        count(distinct order_id)                            as orders,
        count(*)                                            as lines_sold,
        sum(quantity)                                       as units_sold,
        sum(net_revenue_usd)                                as gross_revenue_usd,
        sum(refund_usd)                                     as refunds_usd,
        sum(net_revenue_after_returns_usd)                  as net_revenue_usd,
        sum(cogs_usd)                                       as cogs_usd,
        sum(gross_profit_usd)                               as gross_profit_usd,
        count(*) filter (where is_returned)                 as lines_returned,
        sum(quantity) filter (where is_returned)            as units_returned
    from lines
    group by category
)

select
    category,
    orders,
    units_sold,
    round(gross_revenue_usd, 2)                             as revenue_before_returns_usd,
    round(refunds_usd, 2)                                   as refunds_usd,
    round(net_revenue_usd, 2)                               as revenue_after_returns_usd,
    round(gross_profit_usd, 2)                              as gross_profit_usd,
    round(100.0 * units_returned / units_sold, 1)           as return_rate_pct,
    round(100.0 * refunds_usd / gross_revenue_usd, 1)       as revenue_refunded_pct,
    round(100.0 * gross_profit_usd / net_revenue_usd, 1)    as contribution_margin_pct,
    round(100.0 * net_revenue_usd
          / sum(net_revenue_usd) over (), 1)                as pct_of_revenue,
    round(100.0 * gross_profit_usd
          / sum(gross_profit_usd) over (), 1)               as pct_of_profit,
    rank() over (order by net_revenue_usd desc)             as revenue_rank,
    rank() over (order by gross_profit_usd desc)            as profit_rank
from by_category
order by gross_profit_usd desc;
