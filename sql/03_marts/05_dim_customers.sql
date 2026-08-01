-- Customer dimension with lifetime aggregates pre-computed.
--
-- Email addresses are deliberately not carried into the marts layer; the
-- customer_id is enough for every analysis in this project.
--
-- Recency is measured against marts.warehouse_meta.as_of_date (the most recent
-- order in the warehouse) rather than the current date.

create or replace table marts.dim_customers as
with order_history as (
    select
        customer_id,
        count(*)                                          as orders_count,
        sum(unit_count)                                   as units_purchased,
        min(order_date)                                   as first_order_date,
        max(order_date)                                   as latest_order_date,
        sum(net_revenue_usd)                              as lifetime_net_revenue_usd,
        sum(net_revenue_after_returns_usd)                as lifetime_revenue_after_returns_usd,
        sum(gross_profit_usd)                             as lifetime_gross_profit_usd,
        sum(refund_usd)                                   as lifetime_refund_usd,
        count(*) filter (where has_return)                as orders_with_return,
        count(*) filter (where is_late_delivery)          as late_deliveries
    from marts.fct_orders
    where not is_cancelled
    group by customer_id
),

second_order as (
    select
        customer_id,
        min(days_since_previous_order) filter (where customer_order_seq = 2) as days_to_second_order
    from marts.fct_orders
    where not is_cancelled
    group by customer_id
),

cancellations as (
    select customer_id, count(*) as cancelled_orders
    from marts.fct_orders
    where is_cancelled
    group by customer_id
)

select
    customers.customer_id,
    customers.country,
    customers.acquisition_channel,
    customers.is_paid_acquisition,
    customers.signup_date,
    customers.cohort_month,
    customers.marketing_opt_in,

    coalesce(order_history.orders_count, 0)               as orders_count,
    coalesce(order_history.units_purchased, 0)            as units_purchased,
    coalesce(cancellations.cancelled_orders, 0)           as cancelled_orders,
    order_history.first_order_date,
    order_history.latest_order_date,

    coalesce(order_history.lifetime_net_revenue_usd, 0)   as lifetime_net_revenue_usd,
    coalesce(order_history.lifetime_revenue_after_returns_usd, 0)
                                                          as lifetime_revenue_after_returns_usd,
    coalesce(order_history.lifetime_gross_profit_usd, 0)  as lifetime_gross_profit_usd,
    coalesce(order_history.lifetime_refund_usd, 0)        as lifetime_refund_usd,
    round(order_history.lifetime_net_revenue_usd / nullif(order_history.orders_count, 0), 2)
                                                          as avg_order_value_usd,

    coalesce(order_history.orders_count, 0) = 0           as never_purchased,
    coalesce(order_history.orders_count, 0) > 1           as is_repeat_customer,
    second_order.days_to_second_order,
    coalesce(order_history.late_deliveries, 0) > 0        as had_late_delivery,
    coalesce(order_history.orders_with_return, 0) > 0     as has_returned_an_order,

    date_diff('day', order_history.latest_order_date, meta.as_of_date) as days_since_last_order,
    date_diff('day', order_history.first_order_date, order_history.latest_order_date)
                                                          as customer_tenure_days
from staging.stg_customers customers
left join order_history using (customer_id)
left join second_order using (customer_id)
left join cancellations using (customer_id)
cross join marts.warehouse_meta meta;
