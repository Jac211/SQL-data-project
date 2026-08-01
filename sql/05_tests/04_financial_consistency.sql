-- Money has to add up. Amounts are converted and rounded per line, so the
-- order-level checks allow a two cent tolerance for accumulated rounding
-- rather than demanding exact equality.

select 'order total matches sum of lines' as check_name,
       cast(orders.order_id as varchar) as failing_key,
       'order ' || orders.net_revenue_usd || ' vs lines ' || lines.line_total as detail
from marts.fct_orders orders
join (
    select order_id, sum(net_revenue_usd) as line_total
    from marts.fct_order_items
    group by order_id
) lines using (order_id)
where abs(orders.net_revenue_usd - lines.line_total) > 0.02

union all
select 'net equals gross minus discount', cast(order_item_id as varchar),
       'gross ' || gross_revenue_usd || ' discount ' || discount_usd
        || ' net ' || net_revenue_usd
from marts.fct_order_items
where abs(gross_revenue_usd - discount_usd - net_revenue_usd) > 0.02

union all
select 'gross profit reconciles', cast(order_item_id as varchar),
       'profit ' || gross_profit_usd
from marts.fct_order_items
where abs(net_revenue_usd - refund_usd - cogs_usd - gross_profit_usd) > 0.02

union all
select 'no negative revenue', cast(order_item_id as varchar),
       'net ' || net_revenue_usd
from marts.fct_order_items
where net_revenue_usd < 0

union all
select 'refund does not exceed line value', cast(order_item_id as varchar),
       'refund ' || refund_usd || ' net ' || net_revenue_usd
from marts.fct_order_items
where refund_usd > net_revenue_usd + 0.02

union all
select 'fx rate applied to every order', cast(order_id as varchar),
       currency || ' on ' || order_date
from marts.fct_orders
where rate_to_usd is null

union all
-- USD orders must convert at exactly 1.0; anything else means the rate table
-- was joined on the wrong currency.
select 'usd orders convert at parity', cast(order_id as varchar),
       'rate ' || rate_to_usd
from marts.fct_orders
where currency = 'USD' and rate_to_usd <> 1.0;
