create or replace table marts.dim_products as
select
    product_id,
    sku,
    product_name,
    category,
    subcategory,
    unit_cost,
    list_price,
    unit_gross_profit,
    unit_margin_pct,
    launched_on,
    discontinued_on,
    is_discontinued
from staging.stg_products;
