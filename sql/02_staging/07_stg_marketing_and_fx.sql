-- Marketing spend is already billed in USD, so it only needs tidying.

create or replace view staging.stg_marketing_spend as
select
    spend_date,
    date_trunc('month', spend_date)              as spend_month,
    lower(trim(channel))                         as channel,
    lower(trim(campaign))                        as campaign,
    cost                                         as cost_usd,
    impressions,
    clicks,
    round(cost / nullif(clicks, 0), 4)           as cost_per_click,
    round(clicks / nullif(impressions, 0.0), 6)  as click_through_rate
from raw.marketing_spend;

-- Daily closing rates. Orders are booked in the customer's local currency, so
-- every revenue figure in the marts is converted using the rate on the order
-- date rather than a single period-end rate.
create or replace view staging.stg_fx_rates as
select
    rate_date,
    upper(trim(currency)) as currency,
    rate_to_usd
from raw.fx_rates;
