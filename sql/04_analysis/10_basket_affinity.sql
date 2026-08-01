-- Which product groups get bought together?
--
-- The analysis runs at subcategory rather than product level on purpose. With
-- 320 SKUs and roughly 12,000 multi-line orders, individual product pairs have
-- too little support for lift to mean anything - most pairs would appear a
-- handful of times and the top of the list would be noise. Subcategories are
-- also the level merchandising actually works at.
--
-- lift is the ratio of observed co-occurrence to what independence would
-- predict. Above 1 means the pair is bought together more often than chance;
-- the confidence columns say which direction the relationship runs, which
-- matters when deciding what to recommend on a product page.

with order_subcategories as (
    select distinct
        items.order_id,
        products.subcategory
    from marts.fct_order_items items
    join marts.dim_products products using (product_id)
    where not items.is_cancelled
),

basket_count as (
    select count(distinct order_id) as total_orders
    from order_subcategories
),

subcategory_support as (
    select
        subcategory,
        count(*) as orders_containing
    from order_subcategories
    group by subcategory
),

pairs as (
    select
        a.subcategory                       as subcategory_a,
        b.subcategory                       as subcategory_b,
        count(*)                            as orders_with_both
    from order_subcategories a
    join order_subcategories b
        on a.order_id = b.order_id
       and a.subcategory < b.subcategory
    group by 1, 2
)

select
    pairs.subcategory_a,
    pairs.subcategory_b,
    pairs.orders_with_both,
    support_a.orders_containing                                     as orders_with_a,
    support_b.orders_containing                                     as orders_with_b,
    round(100.0 * pairs.orders_with_both
          / basket_count.total_orders, 2)                           as support_pct,
    round(100.0 * pairs.orders_with_both
          / support_a.orders_containing, 1)                         as confidence_a_to_b_pct,
    round(100.0 * pairs.orders_with_both
          / support_b.orders_containing, 1)                         as confidence_b_to_a_pct,
    round((1.0 * pairs.orders_with_both / basket_count.total_orders)
          / ((1.0 * support_a.orders_containing / basket_count.total_orders)
             * (1.0 * support_b.orders_containing / basket_count.total_orders)), 2) as lift
from pairs
join subcategory_support support_a on pairs.subcategory_a = support_a.subcategory
join subcategory_support support_b on pairs.subcategory_b = support_b.subcategory
cross join basket_count
where pairs.orders_with_both >= 40
order by lift desc, pairs.orders_with_both desc;
