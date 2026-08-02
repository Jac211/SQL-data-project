-- What is a customer from each acquisition channel actually worth, and does
-- the channel pay back its acquisition cost?
--
-- Only customers whose first order is at least twelve months old are included,
-- so every channel is measured over the same twelve-month window and recent
-- cohorts cannot flatter a channel by being young. Value is cumulative per
-- acquired customer, on both revenue and gross profit, because a channel that
-- buys discount-driven orders looks better on revenue than it deserves.
--
-- CAC is total spend on the channel divided by customers acquired over the
-- same window. Channels with no direct media cost (organic, direct, referral)
-- show a CAC of zero; that is a floor, not the truth, since it excludes the
-- content and referral-incentive costs that sit outside this dataset.

with cutoff as (
    select as_of_date - interval 12 month as max_first_order_date
    from marts.warehouse_meta
),

eligible as (
    select
        customers.customer_id,
        customers.acquisition_channel,
        date_trunc('month', customers.first_order_date) as cohort_month
    from marts.dim_customers customers
    cross join cutoff
    where customers.first_order_date is not null
      and customers.first_order_date <= cutoff.max_first_order_date
),

channel_size as (
    select acquisition_channel, count(*) as customers_acquired
    from eligible
    group by acquisition_channel
),

channel_cac as (
    select
        spend.channel                                as acquisition_channel,
        sum(spend.cost_usd)                          as spend_usd
    from staging.stg_marketing_spend spend
    cross join cutoff
    where spend.spend_date <= cutoff.max_first_order_date
    group by spend.channel
),

monthly_value as (
    select
        eligible.acquisition_channel,
        date_diff('month', eligible.cohort_month, orders.order_month) as month_index,
        sum(orders.net_revenue_after_returns_usd)    as revenue_usd,
        sum(orders.gross_profit_usd)                 as gross_profit_usd
    from marts.fct_orders orders
    join eligible using (customer_id)
    where not orders.is_cancelled
      and date_diff('month', eligible.cohort_month, orders.order_month) between 0 and 12
    group by 1, 2
),

grid as (
    select channel_size.acquisition_channel, offsets.month_index
    from channel_size
    cross join (select unnest(range(0, 13)) as month_index) offsets
),

cumulative as (
    select
        grid.acquisition_channel,
        grid.month_index,
        sum(coalesce(monthly_value.revenue_usd, 0)) over (
            partition by grid.acquisition_channel
            order by grid.month_index
            rows between unbounded preceding and current row
        ) as cumulative_revenue_usd,
        sum(coalesce(monthly_value.gross_profit_usd, 0)) over (
            partition by grid.acquisition_channel
            order by grid.month_index
            rows between unbounded preceding and current row
        ) as cumulative_gross_profit_usd
    from grid
    left join monthly_value
        on grid.acquisition_channel = monthly_value.acquisition_channel
       and grid.month_index = monthly_value.month_index
)

select
    cumulative.acquisition_channel,
    channel_size.customers_acquired,
    cumulative.month_index                                            as months_since_first_order,
    round(coalesce(channel_cac.spend_usd, 0)
          / channel_size.customers_acquired, 2)                       as cac_usd,
    round(cumulative.cumulative_revenue_usd
          / channel_size.customers_acquired, 2)                       as cumulative_revenue_per_customer,
    round(cumulative.cumulative_gross_profit_usd
          / channel_size.customers_acquired, 2)                       as cumulative_profit_per_customer,
    round((cumulative.cumulative_gross_profit_usd
           - coalesce(channel_cac.spend_usd, 0))
          / channel_size.customers_acquired, 2)                       as contribution_after_cac,
    cumulative.cumulative_gross_profit_usd >= coalesce(channel_cac.spend_usd, 0)
                                                                      as has_paid_back
from cumulative
join channel_size using (acquisition_channel)
left join channel_cac using (acquisition_channel)
order by cumulative.acquisition_channel, cumulative.month_index;
