-- severity: warn
--
-- These do not mean the build is broken, but they are worth seeing on every
-- run. Orders whose every line was rejected in staging are the main one: they
-- are dropped from the marts entirely, so if that count starts climbing it
-- means the source extract is degrading.

select 'orders lost between staging and marts' as check_name,
       cast(orders.order_id as varchar) as failing_key,
       'no surviving line items' as detail
from staging.stg_orders orders
left join marts.fct_orders facts using (order_id)
where facts.order_id is null

union all
select 'months with no orders', cast(month_start as varchar), 'gap in the date spine'
from (select distinct month_start from marts.dim_date) months
left join (
    select distinct order_month from marts.fct_orders where not is_cancelled
) orders on months.month_start = orders.order_month
where orders.order_month is null

union all
select 'customers with orders but no revenue', cast(customer_id as varchar),
       orders_count || ' orders, zero revenue'
from marts.dim_customers
where orders_count > 0
  and lifetime_net_revenue_usd = 0

union all
select 'imputed shipping country rate above 2%', 'fct_orders',
       round(100.0 * count(*) filter (where shipping_country_imputed) / count(*), 2) || '%'
from marts.fct_orders
having 100.0 * count(*) filter (where shipping_country_imputed) / count(*) > 2.0

union all
select 'repaired delivery timestamps above 1%', 'fct_orders',
       round(100.0 * count(*) filter (where has_timestamp_defect) / count(*), 2) || '%'
from marts.fct_orders
having 100.0 * count(*) filter (where has_timestamp_defect) / count(*) > 1.0;
