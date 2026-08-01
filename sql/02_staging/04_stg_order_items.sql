-- Order lines.
--
-- The nightly extract has been re-run at least once, so a small number of rows
-- appear twice with identical keys. There are also lines pointing at orders
-- that never landed, and a handful of zero or negative quantities left behind
-- by manual corrections in the admin tool. All three are removed here and
-- counted in sql/05_tests/02_row_level_defects.sql.
--
-- Amounts are still in the order's local currency at this point; conversion to
-- USD happens in marts.fct_order_items.

create or replace view staging.stg_order_items as
with deduplicated as (
    select *
    from (
        select
            *,
            row_number() over (partition by order_item_id order by order_id) as row_seq
        from raw.order_items
    )
    where row_seq = 1
)

select
    items.order_item_id,
    items.order_id,
    items.product_id,
    items.quantity,
    items.unit_price,
    items.discount_amount,
    items.quantity * items.unit_price                       as gross_amount,
    items.quantity * items.unit_price - items.discount_amount as net_amount
from deduplicated items
join staging.stg_orders orders
    on items.order_id = orders.order_id
join staging.stg_products products
    on items.product_id = products.product_id
where items.quantity > 0;
