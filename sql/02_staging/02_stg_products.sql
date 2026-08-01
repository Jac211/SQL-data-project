-- Product catalogue. Clean apart from whitespace, so this layer is mostly
-- about deriving the fields the marts need: unit margin and lifecycle state.

create or replace view staging.stg_products as
select
    product_id,
    trim(sku)                                    as sku,
    trim(product_name)                           as product_name,
    trim(category)                               as category,
    trim(subcategory)                            as subcategory,
    unit_cost,
    list_price,
    list_price - unit_cost                       as unit_gross_profit,
    round((list_price - unit_cost) / nullif(list_price, 0), 4) as unit_margin_pct,
    launched_on,
    discontinued_on,
    discontinued_on is not null                  as is_discontinued
from raw.products;
