-- When do customers come back, and how does that differ by channel?
--
-- Every customer is only counted once their observation window has closed. A
-- customer who first ordered three weeks before the end of the data has not
-- had the chance to reorder within 90 days, and including them would drag the
-- rate down for reasons that have nothing to do with the channel. Each
-- horizon therefore uses its own eligible population, which is why the
-- customer counts differ across columns.

with first_orders as (
    select
        customer_id,
        min(order_date) as first_order_date
    from marts.fct_orders
    where not is_cancelled
    group by customer_id
),

with_second as (
    select
        first_orders.customer_id,
        first_orders.first_order_date,
        customers.acquisition_channel,
        min(orders.order_date) as second_order_date
    from first_orders
    join marts.dim_customers customers using (customer_id)
    left join marts.fct_orders orders
        on orders.customer_id = first_orders.customer_id
       and not orders.is_cancelled
       and orders.order_date > first_orders.first_order_date
    group by 1, 2, 3
),

gaps as (
    select
        with_second.*,
        date_diff('day', first_order_date, second_order_date) as days_to_second_order,
        date_diff('day', first_order_date, meta.as_of_date)   as days_observed
    from with_second
    cross join marts.warehouse_meta meta
)

select
    acquisition_channel,
    count(*)                                                          as customers,
    count(*) filter (where days_observed >= 30)                       as eligible_30d,
    round(100.0 * count(*) filter (where days_observed >= 30 and days_to_second_order <= 30)
          / nullif(count(*) filter (where days_observed >= 30), 0), 1) as reordered_within_30d_pct,
    count(*) filter (where days_observed >= 90)                       as eligible_90d,
    round(100.0 * count(*) filter (where days_observed >= 90 and days_to_second_order <= 90)
          / nullif(count(*) filter (where days_observed >= 90), 0), 1) as reordered_within_90d_pct,
    count(*) filter (where days_observed >= 180)                      as eligible_180d,
    round(100.0 * count(*) filter (where days_observed >= 180 and days_to_second_order <= 180)
          / nullif(count(*) filter (where days_observed >= 180), 0), 1) as reordered_within_180d_pct,
    count(*) filter (where days_observed >= 365)                      as eligible_365d,
    round(100.0 * count(*) filter (where days_observed >= 365 and days_to_second_order <= 365)
          / nullif(count(*) filter (where days_observed >= 365), 0), 1) as reordered_within_365d_pct,
    median(days_to_second_order) filter (where days_to_second_order is not null)
                                                                      as median_days_to_second_order,
    quantile_cont(days_to_second_order, 0.25) filter (where days_to_second_order is not null)
                                                                      as p25_days_to_second_order,
    quantile_cont(days_to_second_order, 0.75) filter (where days_to_second_order is not null)
                                                                      as p75_days_to_second_order
from gaps
group by acquisition_channel
order by reordered_within_365d_pct desc;
