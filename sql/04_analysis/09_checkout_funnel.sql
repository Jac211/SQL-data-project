-- Where do sessions drop out of the purchase funnel, and does that differ by
-- device?
--
-- Session tracking was rebuilt in October 2025, so this covers Q4 2025 only
-- and cannot be compared with earlier periods.
--
-- Two conversion rates are reported per step. step_conversion_pct is the share
-- of sessions that reached the previous step and went on to this one, which is
-- what points at a broken step. overall_conversion_pct is the share of all
-- sessions, which is what the weekly trading report uses.

with sessions as (
    select
        session_id,
        device,
        platform,
        purchased,
        started_checkout,
        added_to_cart,
        viewed_product
    from marts.fct_sessions
),

funnel as (
    select
        device,
        count(*)                                        as sessions,
        count(*) filter (where viewed_product)          as viewed_product,
        count(*) filter (where added_to_cart)           as added_to_cart,
        count(*) filter (where started_checkout)        as started_checkout,
        count(*) filter (where purchased)               as purchased
    from sessions
    group by device
),

unpivoted as (
    select device, 1 as step_number, 'session_start'   as step, sessions          as sessions_at_step,
           sessions as previous_step_sessions, sessions as total_sessions from funnel
    union all
    select device, 2, 'product_view',   viewed_product,    sessions,         sessions from funnel
    union all
    select device, 3, 'add_to_cart',    added_to_cart,     viewed_product,   sessions from funnel
    union all
    select device, 4, 'checkout_start', started_checkout,  added_to_cart,    sessions from funnel
    union all
    select device, 5, 'purchase',       purchased,         started_checkout, sessions from funnel
)

select
    device,
    step_number,
    step,
    sessions_at_step,
    round(100.0 * sessions_at_step
          / nullif(previous_step_sessions, 0), 1)       as step_conversion_pct,
    round(100.0 * sessions_at_step
          / nullif(total_sessions, 0), 2)               as overall_conversion_pct,
    previous_step_sessions - sessions_at_step           as sessions_lost_at_step
from unpivoted
order by device, step_number;
