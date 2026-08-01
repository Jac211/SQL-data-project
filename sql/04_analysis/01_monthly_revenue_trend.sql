-- How is revenue trending, and how much of the movement is seasonal?
--
-- Reports net revenue after returns alongside a three-month moving average to
-- smooth the Black Friday spike, plus month-on-month and year-on-year growth.
-- Refunds are attributed to the month of the original order rather than the
-- month the refund was issued, so a month's margin reflects what it actually
-- sold. The trade-off is that the most recent month is understated on refunds:
-- its return window has not closed yet, so treat December 2025 margin as
-- provisional.

with monthly as (
    select
        order_month,
        count(*)                                        as orders,
        count(distinct customer_id)                     as active_customers,
        sum(net_revenue_usd)                            as net_revenue_usd,
        sum(refund_usd)                                 as refunds_usd,
        sum(net_revenue_after_returns_usd)              as revenue_after_returns_usd,
        sum(gross_profit_usd)                           as gross_profit_usd,
        sum(unit_count)                                 as units
    from marts.fct_orders
    where not is_cancelled
    group by order_month
),

with_comparisons as (
    select
        *,
        round(revenue_after_returns_usd / orders, 2)     as avg_order_value_usd,
        lag(revenue_after_returns_usd) over (order by order_month)     as prev_month_revenue,
        lag(revenue_after_returns_usd, 12) over (order by order_month) as prev_year_revenue,
        avg(revenue_after_returns_usd) over (
            order by order_month
            rows between 2 preceding and current row
        )                                               as moving_avg_3m
    from monthly
)

select
    order_month,
    orders,
    active_customers,
    round(net_revenue_usd, 2)                           as net_revenue_usd,
    round(refunds_usd, 2)                               as refunds_usd,
    round(revenue_after_returns_usd, 2)                 as revenue_after_returns_usd,
    avg_order_value_usd,
    round(100.0 * gross_profit_usd / nullif(revenue_after_returns_usd, 0), 1) as gross_margin_pct,
    round(moving_avg_3m, 2)                             as revenue_3m_moving_avg,
    round(100.0 * (revenue_after_returns_usd - prev_month_revenue)
          / nullif(prev_month_revenue, 0), 1)           as mom_growth_pct,
    round(100.0 * (revenue_after_returns_usd - prev_year_revenue)
          / nullif(prev_year_revenue, 0), 1)            as yoy_growth_pct
from with_comparisons
order by order_month;
