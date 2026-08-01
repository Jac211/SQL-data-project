-- Orders.
--
-- Three fixes:
--   1. Orders are re-pointed at the master customer account, then internal
--      test accounts are dropped.
--   2. The fulfilment feed occasionally returns shipped_at and delivered_at
--      the wrong way round. Rather than discard the row, put the two
--      timestamps back in order and flag it.
--   3. shipping_country is missing on roughly 1% of orders. Fall back to the
--      customer's country and flag the imputation, since it is used for
--      delivery SLA reporting.

create or replace view staging.stg_orders as
with source as (
    select
        o.order_id,
        accounts.customer_id,
        o.ordered_at,
        lower(trim(o.status))                            as status,
        lower(trim(o.order_channel))                     as order_channel,
        nullif(trim(o.promo_code), '')                   as promo_code,
        upper(trim(o.currency))                          as currency,
        nullif(trim(o.shipping_country), '')             as shipping_country_raw,
        customers.country                                as customer_country,
        o.shipping_cost,
        o.shipped_at,
        o.delivered_at
    from raw.orders o
    join staging.stg_customer_accounts accounts
        on o.customer_id = accounts.source_customer_id
    join staging.stg_customers customers
        on accounts.customer_id = customers.customer_id
),

repaired as (
    select
        *,
        shipped_at is not null
            and delivered_at is not null
            and delivered_at < shipped_at                 as has_timestamp_defect,
        case
            when shipped_at is not null and delivered_at is not null and delivered_at < shipped_at
                then delivered_at
            else shipped_at
        end                                              as shipped_at_fixed,
        case
            when shipped_at is not null and delivered_at is not null and delivered_at < shipped_at
                then shipped_at
            else delivered_at
        end                                              as delivered_at_fixed
    from source
)

select
    order_id,
    customer_id,
    ordered_at,
    cast(ordered_at as date)                             as order_date,
    date_trunc('month', cast(ordered_at as date))        as order_month,
    status,
    status = 'cancelled'                                 as is_cancelled,
    order_channel,
    promo_code,
    promo_code is not null                               as used_promo,
    currency,
    coalesce(shipping_country_raw, customer_country)     as shipping_country,
    shipping_country_raw is null                         as shipping_country_imputed,
    shipping_cost,
    shipped_at_fixed                                     as shipped_at,
    delivered_at_fixed                                   as delivered_at,
    has_timestamp_defect,
    case
        when delivered_at_fixed is null then null
        else date_diff('day', cast(ordered_at as date), cast(delivered_at_fixed as date))
    end                                                  as delivery_days
from repaired;
