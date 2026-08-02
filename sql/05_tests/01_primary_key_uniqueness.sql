-- Every mart table should have exactly one row per key.
-- Each test query returns the rows that break the rule; no rows means it passed.

select 'dim_customers.customer_id' as check_name, cast(customer_id as varchar) as failing_key,
       count(*) || ' rows' as detail
from marts.dim_customers group by customer_id having count(*) > 1

union all
select 'dim_products.product_id', cast(product_id as varchar), count(*) || ' rows'
from marts.dim_products group by product_id having count(*) > 1

union all
select 'fct_orders.order_id', cast(order_id as varchar), count(*) || ' rows'
from marts.fct_orders group by order_id having count(*) > 1

union all
select 'fct_order_items.order_item_id', cast(order_item_id as varchar), count(*) || ' rows'
from marts.fct_order_items group by order_item_id having count(*) > 1

union all
select 'fct_sessions.session_id', cast(session_id as varchar), count(*) || ' rows'
from marts.fct_sessions group by session_id having count(*) > 1

union all
select 'dim_date.date_day', cast(date_day as varchar), count(*) || ' rows'
from marts.dim_date group by date_day having count(*) > 1;
