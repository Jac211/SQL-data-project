-- RFM segmentation of every customer who has bought at least once.
--
-- Recency and monetary value are close to continuous, so quintiles from NTILE
-- work well. Frequency is not: around two thirds of customers have bought
-- exactly once, and NTILE would scatter that tied block across quintiles
-- arbitrarily, making the score depend on row order rather than behaviour.
-- Frequency is therefore banded explicitly on order count.
--
-- Recency is measured against the latest order in the warehouse, not today's
-- date, so the segmentation is stable between runs.

with base as (
    select
        customer_id,
        acquisition_channel,
        country,
        days_since_last_order                       as recency_days,
        orders_count                                as frequency,
        lifetime_revenue_after_returns_usd          as monetary_usd
    from marts.dim_customers
    where not never_purchased
),

scored as (
    select
        *,
        -- Highest score = most recent, so invert the ordering.
        ntile(5) over (order by recency_days desc)  as r_score,
        case
            when frequency >= 6 then 5
            when frequency in (4, 5) then 4
            when frequency = 3 then 3
            when frequency = 2 then 2
            else 1
        end                                         as f_score,
        ntile(5) over (order by monetary_usd)       as m_score
    from base
),

segmented as (
    select
        *,
        case
            when r_score >= 4 and f_score >= 4 then 'Champions'
            when r_score >= 3 and f_score >= 3 then 'Loyal'
            when r_score >= 4 and f_score <= 2 then 'New and promising'
            when r_score = 3 and f_score <= 2 then 'Needs attention'
            when r_score <= 2 and f_score >= 3 then 'At risk'
            when r_score <= 2 and m_score >= 4 then 'Cannot lose'
            when r_score = 1 then 'Lapsed'
            else 'Hibernating'
        end                                         as segment
    from scored
)

select
    segment,
    count(*)                                                    as customers,
    round(100.0 * count(*) / sum(count(*)) over (), 1)          as pct_of_customers,
    round(avg(recency_days))                                    as avg_recency_days,
    round(avg(frequency), 2)                                    as avg_orders,
    round(avg(monetary_usd), 2)                                 as avg_lifetime_revenue_usd,
    round(sum(monetary_usd), 2)                                 as total_revenue_usd,
    round(100.0 * sum(monetary_usd) / sum(sum(monetary_usd)) over (), 1) as pct_of_revenue,
    mode(acquisition_channel)                                   as most_common_channel
from segmented
group by segment
order by total_revenue_usd desc;
