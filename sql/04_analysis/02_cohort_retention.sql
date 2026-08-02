-- How many customers come back, and in which month after their first purchase?
--
-- Cohorts are defined by first purchase month, not signup month, so a customer
-- who signed up in March and first ordered in May belongs to the May cohort.
--
-- A cohort can only be observed for as many months as have elapsed since it
-- started. The grid is therefore built from cohorts crossed with the month
-- offsets that are actually observable: a zero means "was not active", while a
-- missing row means "not yet knowable". Mixing the two is the usual way a
-- retention chart ends up looking like a cliff.

with first_orders as (
    select
        customer_id,
        date_trunc('month', min(order_date)) as cohort_month
    from marts.fct_orders
    where not is_cancelled
    group by customer_id
),

cohort_size as (
    select cohort_month, count(*) as cohort_customers
    from first_orders
    group by cohort_month
),

activity as (
    select distinct
        first_orders.cohort_month,
        orders.customer_id,
        date_diff('month', first_orders.cohort_month, orders.order_month) as months_since_first
    from marts.fct_orders orders
    join first_orders using (customer_id)
    where not orders.is_cancelled
),

observable as (
    select
        cohort_size.cohort_month,
        cohort_size.cohort_customers,
        offsets.months_since_first
    from cohort_size
    cross join marts.warehouse_meta meta
    cross join lateral (
        select unnest(range(0,
            date_diff('month', cohort_size.cohort_month, meta.as_of_date) + 1
        )) as months_since_first
    ) offsets
),

retained as (
    select cohort_month, months_since_first, count(*) as active_customers
    from activity
    group by cohort_month, months_since_first
)

select
    observable.cohort_month,
    observable.cohort_customers,
    observable.months_since_first,
    coalesce(retained.active_customers, 0) as active_customers,
    round(100.0 * coalesce(retained.active_customers, 0)
          / observable.cohort_customers, 1) as retention_pct
from observable
left join retained
    on observable.cohort_month = retained.cohort_month
   and observable.months_since_first = retained.months_since_first
order by observable.cohort_month, observable.months_since_first;
