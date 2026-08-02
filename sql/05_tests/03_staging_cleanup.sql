-- Asserts that each defect deliberately present in the raw layer was actually
-- removed. If the staging logic is changed and one of these starts failing,
-- the metrics downstream are wrong even though every query still runs.

select 'internal test accounts removed' as check_name,
       cast(accounts.customer_id as varchar) as failing_key,
       accounts.email as detail
from staging.stg_customer_accounts accounts
join marts.dim_customers customers using (customer_id)
where accounts.is_internal_account

union all
select 'duplicate email accounts merged', email, count(*) || ' customer rows'
from staging.stg_customers
group by email having count(*) > 1

union all
select 'country values normalised', country, count(*) || ' customers'
from marts.dim_customers
where country not in ('United States', 'United Kingdom', 'Canada',
                      'Germany', 'France', 'Australia')
group by country

union all
select 'non-positive quantities removed', cast(order_item_id as varchar),
       'quantity ' || quantity
from marts.fct_order_items
where quantity <= 0

union all
select 'shipping country populated', cast(order_id as varchar), 'null shipping_country'
from marts.fct_orders
where shipping_country is null

union all
select 'delivery timestamps ordered', cast(order_id as varchar),
       'shipped ' || shipped_at || ' delivered ' || delivered_at
from marts.fct_orders
where delivered_at is not null
  and shipped_at is not null
  and delivered_at < shipped_at

union all
select 'order statuses within vocabulary', status, count(*) || ' orders'
from marts.fct_orders
where status not in ('placed', 'shipped', 'delivered', 'cancelled')
group by status;
