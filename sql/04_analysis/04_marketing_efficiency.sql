-- Monthly acquisition efficiency for the paid channels.
--
-- Spend is attributed to the month it was incurred and customers to the month
-- they signed up, which keeps the two on the same clock. First-order revenue
-- follows the customer, so a customer who signs up in January and first orders
-- in February is credited to January - the month that paid for them.
--
-- Note the gap between signups and first-time buyers: paying for a signup that
-- never converts is a real cost, so cost_per_buyer is the more honest CAC and
-- is what the LTV comparison in query 03 should be read against.

with spend as (
    select
        channel,
        spend_month,
        sum(cost_usd)     as spend_usd,
        sum(impressions)  as impressions,
        sum(clicks)       as clicks
    from staging.stg_marketing_spend
    group by channel, spend_month
),

acquired as (
    select
        acquisition_channel                             as channel,
        date_trunc('month', signup_date)                as signup_month,
        count(*)                                        as signups,
        count(*) filter (where not never_purchased)     as first_time_buyers
    from marts.dim_customers
    group by 1, 2
),

first_order_value as (
    select
        customers.acquisition_channel                   as channel,
        date_trunc('month', customers.signup_date)      as signup_month,
        sum(orders.net_revenue_after_returns_usd)       as first_order_revenue_usd,
        sum(orders.gross_profit_usd)                    as first_order_profit_usd
    from marts.fct_orders orders
    join marts.dim_customers customers using (customer_id)
    where orders.is_first_order
      and not orders.is_cancelled
    group by 1, 2
)

select
    spend.channel,
    spend.spend_month                                   as month,
    round(spend.spend_usd, 2)                           as spend_usd,
    spend.impressions,
    spend.clicks,
    round(spend.spend_usd / nullif(spend.clicks, 0), 2) as cost_per_click,
    coalesce(acquired.signups, 0)                       as signups,
    coalesce(acquired.first_time_buyers, 0)             as first_time_buyers,
    round(100.0 * acquired.first_time_buyers
          / nullif(acquired.signups, 0), 1)             as signup_to_buyer_pct,
    round(spend.spend_usd
          / nullif(acquired.signups, 0), 2)             as cost_per_signup,
    round(spend.spend_usd
          / nullif(acquired.first_time_buyers, 0), 2)   as cost_per_buyer,
    round(first_order_value.first_order_revenue_usd, 2) as first_order_revenue_usd,
    round(first_order_value.first_order_revenue_usd
          / nullif(spend.spend_usd, 0), 2)              as first_order_roas,
    round(first_order_value.first_order_profit_usd
          / nullif(spend.spend_usd, 0), 2)              as first_order_return_on_spend
from spend
left join acquired
    on spend.channel = acquired.channel
   and spend.spend_month = acquired.signup_month
left join first_order_value
    on spend.channel = first_order_value.channel
   and spend.spend_month = first_order_value.signup_month
order by spend.channel, spend.spend_month;
