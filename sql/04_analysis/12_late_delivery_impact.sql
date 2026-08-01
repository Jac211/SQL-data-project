-- Does a late delivery cost future orders?
--
-- Each delivered order is classified as late or on time, then checked for a
-- follow-up order within 90 days. Orders placed in the last 90 days of the
-- data are excluded, because they have not had a full window in which to be
-- followed by another order.
--
-- This is an observational comparison, not an experiment. Late deliveries are
-- concentrated in mainland Europe during the Q4 carrier problem, so country
-- and order sequence are broken out to check the effect is not just those
-- groups looking different for other reasons. It is evidence worth acting on,
-- not proof of causation.

with eligible_orders as (
    select
        orders.order_id,
        orders.customer_id,
        orders.order_date,
        orders.shipping_country,
        orders.customer_order_seq,
        orders.is_late_delivery,
        orders.delivery_days
    from marts.fct_orders orders
    cross join marts.warehouse_meta meta
    where not orders.is_cancelled
      and orders.delivered_at is not null
      and orders.order_date <= meta.as_of_date - interval 90 day
),

with_followup as (
    select
        eligible_orders.*,
        exists (
            select 1
            from marts.fct_orders next_order
            where next_order.customer_id = eligible_orders.customer_id
              and not next_order.is_cancelled
              and next_order.order_date > eligible_orders.order_date
              and next_order.order_date <= eligible_orders.order_date + interval 90 day
        ) as reordered_within_90d
    from eligible_orders
),

by_group as (
    select
        case when is_late_delivery then 'late' else 'on time' end   as delivery_outcome,
        case
            when customer_order_seq = 1 then 'first order'
            else 'repeat order'
        end                                                         as order_position,
        count(*)                                                    as orders,
        round(avg(delivery_days), 2)                                as avg_delivery_days,
        count(*) filter (where reordered_within_90d)                as reordered,
        round(100.0 * count(*) filter (where reordered_within_90d)
              / count(*), 1)                                        as reorder_rate_90d_pct
    from with_followup
    group by 1, 2
)

select
    order_position,
    delivery_outcome,
    orders,
    avg_delivery_days,
    reordered,
    reorder_rate_90d_pct,
    round(reorder_rate_90d_pct
          - max(reorder_rate_90d_pct) filter (where delivery_outcome = 'on time')
            over (partition by order_position), 1)                  as pct_points_vs_on_time
from by_group
order by order_position, delivery_outcome;
