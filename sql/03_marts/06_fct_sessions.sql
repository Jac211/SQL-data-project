-- One row per browsing session, with the funnel stages a visitor reached.
--
-- Sessions are already delimited upstream by the analytics tag, so this is a
-- rollup rather than a sessionisation step. Channel, device and campaign are
-- taken from the first event in the session, which is the convention used by
-- the marketing team's reporting.

create or replace table marts.fct_sessions as
with ordered_events as (
    select
        *,
        row_number() over (partition by session_id order by event_ts, event_id) as event_seq
    from staging.stg_web_events
)

select
    session_id,
    min(event_ts)                                                as session_start,
    max(event_ts)                                                as session_end,
    min(event_date)                                              as session_date,
    date_trunc('month', min(event_date))                         as session_month,
    max(customer_id)                                             as customer_id,
    bool_or(is_identified)                                       as is_identified,
    arg_min(device, event_seq)                                   as device,
    arg_min(platform, event_seq)                                 as platform,
    arg_min(channel, event_seq)                                  as channel,
    arg_min(utm_campaign, event_seq)                             as campaign,
    count(*)                                                     as event_count,
    date_diff('second', min(event_ts), max(event_ts))            as session_duration_seconds,
    max(funnel_step)                                             as deepest_funnel_step,
    bool_or(event_type = 'product_view')                         as viewed_product,
    bool_or(event_type = 'add_to_cart')                          as added_to_cart,
    bool_or(event_type = 'checkout_start')                       as started_checkout,
    bool_or(event_type = 'purchase')                             as purchased
from ordered_events
group by session_id;
