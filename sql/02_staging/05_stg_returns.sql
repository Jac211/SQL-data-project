-- Returns, one row per returned line item. Refunds are in the order's local
-- currency. Returns attached to line items that did not survive staging (for
-- example lines belonging to internal test orders) are dropped with them.

create or replace view staging.stg_returns as
select
    returns.return_id,
    returns.order_item_id,
    items.order_id,
    items.product_id,
    returns.returned_at,
    cast(returns.returned_at as date)                as return_date,
    lower(trim(returns.reason))                      as reason,
    returns.refund_amount,
    returns.refund_amount >= items.net_amount - 0.01 as is_full_refund
from raw.returns returns
join staging.stg_order_items items
    on returns.order_item_id = items.order_item_id;
