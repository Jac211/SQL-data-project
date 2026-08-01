-- Delivery performance against the published SLA, by destination and month.
--
-- p90 is reported alongside the mean because the mean hides tail behaviour,
-- and it is the tail that generates complaints and refunds. Orders that have
-- shipped but not yet been delivered are excluded, so the most recent month is
-- based on a smaller and slightly optimistic sample.

select
    shipping_country,
    order_month,
    count(*)                                                as delivered_orders,
    max(promised_days)                                      as sla_days,
    round(avg(delivery_days), 2)                            as avg_delivery_days,
    median(delivery_days)                                   as median_delivery_days,
    round(quantile_cont(delivery_days, 0.90), 1)            as p90_delivery_days,
    count(*) filter (where is_late_delivery)                as late_orders,
    round(100.0 * count(*) filter (where is_late_delivery)
          / count(*), 1)                                    as late_pct,
    round(100.0 * count(*) filter (where has_return)
          / count(*), 1)                                    as order_return_rate_pct,
    -- Gap against the country's own typical month, so a structurally slower
    -- destination like Australia is not flagged as a problem.
    round(avg(delivery_days) - avg(avg(delivery_days)) over (
        partition by shipping_country
    ), 2)                                                   as days_vs_country_typical_month
from marts.fct_orders
where not is_cancelled
  and delivered_at is not null
group by shipping_country, order_month
order by shipping_country, order_month;
