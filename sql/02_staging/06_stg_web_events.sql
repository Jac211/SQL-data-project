-- Clickstream.
--
-- Only the trailing twelve months are retained by the analytics tag, so
-- anything built on this table is scoped to 2025 and cannot be compared with
-- the 2024 order history.
--
-- utm_source and utm_medium are collapsed into the same channel vocabulary
-- used by raw.customers.acquisition_channel so that sessions, orders and
-- marketing spend can be reported side by side.

create or replace view staging.stg_web_events as
select
    events.event_id,
    events.session_id,
    accounts.customer_id,
    events.customer_id is not null                   as is_identified,
    events.event_ts,
    cast(events.event_ts as date)                    as event_date,
    lower(trim(events.event_type))                   as event_type,
    lower(trim(events.device))                       as device,
    case
        when lower(trim(events.device)) in ('ios', 'android') then 'app'
        when lower(trim(events.device)) = 'mobile_web'        then 'mobile web'
        else 'desktop'
    end                                              as platform,
    nullif(lower(trim(events.utm_source)), '')       as utm_source,
    nullif(lower(trim(events.utm_medium)), '')       as utm_medium,
    nullif(lower(trim(events.utm_campaign)), '')     as utm_campaign,
    -- Each platform tags its traffic slightly differently; display in
    -- particular arrives as utm_medium = 'display' rather than 'cpc'.
    case
        when lower(events.utm_medium) = 'cpc'       then lower(events.utm_source)
        when lower(events.utm_medium) = 'display'   then 'display'
        when lower(events.utm_medium) = 'affiliate' then 'affiliate'
        when lower(events.utm_medium) = 'organic'   then 'organic_search'
        when lower(events.utm_medium) = 'referral'  then 'referral'
        else 'direct'
    end                                              as channel,
    events.product_id,
    -- Position in the purchase funnel; used to derive session-level flags.
    case lower(trim(events.event_type))
        when 'page_view'      then 1
        when 'product_view'   then 2
        when 'add_to_cart'    then 3
        when 'checkout_start' then 4
        when 'purchase'       then 5
    end                                              as funnel_step
from raw.web_events events
left join staging.stg_customer_accounts accounts
    on events.customer_id = accounts.source_customer_id
   and not accounts.is_internal_account
where lower(trim(events.event_type)) in
    ('page_view', 'product_view', 'add_to_cart', 'checkout_start', 'purchase');
