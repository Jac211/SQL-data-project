-- Foreign keys are not enforced by the warehouse, so they are asserted here.
-- The raw layer genuinely contains orphaned line items; the point of this test
-- is that none of them survive into the marts.

select 'fct_order_items -> fct_orders' as check_name,
       cast(items.order_item_id as varchar) as failing_key,
       'order_id ' || items.order_id as detail
from marts.fct_order_items items
left join marts.fct_orders orders using (order_id)
where orders.order_id is null

union all
select 'fct_order_items -> dim_products',
       cast(items.order_item_id as varchar),
       'product_id ' || items.product_id
from marts.fct_order_items items
left join marts.dim_products products using (product_id)
where products.product_id is null

union all
select 'fct_orders -> dim_customers',
       cast(orders.order_id as varchar),
       'customer_id ' || orders.customer_id
from marts.fct_orders orders
left join marts.dim_customers customers using (customer_id)
where customers.customer_id is null

union all
select 'fct_orders -> dim_date',
       cast(orders.order_id as varchar),
       'order_date ' || orders.order_date
from marts.fct_orders orders
left join marts.dim_date dates on orders.order_date = dates.date_day
where dates.date_day is null

union all
select 'fct_sessions -> dim_customers',
       cast(sessions.session_id as varchar),
       'customer_id ' || sessions.customer_id
from marts.fct_sessions sessions
left join marts.dim_customers customers using (customer_id)
where sessions.customer_id is not null
  and customers.customer_id is null;
