-- Rules that come from how the business works rather than from the schema.

select 'shipped on or after order date' as check_name,
       cast(order_id as varchar) as failing_key,
       'ordered ' || ordered_at || ' shipped ' || shipped_at as detail
from marts.fct_orders
where shipped_at is not null
  and cast(shipped_at as date) < order_date

union all
select 'delivery days not negative', cast(order_id as varchar),
       'delivery_days ' || delivery_days
from marts.fct_orders
where delivery_days < 0

union all
select 'cancelled orders have no sequence number', cast(order_id as varchar),
       'seq ' || customer_order_seq
from marts.fct_orders
where is_cancelled and customer_order_seq is not null

union all
-- Sequence numbers must run 1..n with no gaps for every purchasing customer.
select 'order sequence is contiguous', cast(customer_id as varchar),
       'max seq ' || max_seq || ' but ' || order_count || ' orders'
from (
    select customer_id,
           max(customer_order_seq) as max_seq,
           count(*) as order_count
    from marts.fct_orders
    where not is_cancelled
    group by customer_id
)
where max_seq <> order_count

union all
select 'first order flag matches sequence', cast(order_id as varchar),
       'seq ' || customer_order_seq || ' flag ' || is_first_order
from marts.fct_orders
where not is_cancelled
  and is_first_order <> (customer_order_seq = 1)

union all
select 'lifetime revenue matches order history', cast(customers.customer_id as varchar),
       'dim ' || customers.lifetime_net_revenue_usd || ' vs facts ' || facts.total
from marts.dim_customers customers
join (
    select customer_id, sum(net_revenue_usd) as total
    from marts.fct_orders
    where not is_cancelled
    group by customer_id
) facts using (customer_id)
where abs(customers.lifetime_net_revenue_usd - facts.total) > 0.02

union all
select 'first order is not before signup', cast(customer_id as varchar),
       'signup ' || signup_date || ' first order ' || first_order_date
from marts.dim_customers
where first_order_date is not null
  and first_order_date < signup_date

union all
select 'sessions do not predate tracking rebuild', cast(session_id as varchar),
       'session ' || session_date
from marts.fct_sessions
cross join marts.warehouse_meta meta
where session_date < meta.clickstream_start_date;
