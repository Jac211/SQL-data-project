-- Customers.
--
-- Two problems to solve here. The signup form let people register the same
-- email more than once (differing only by case), and QA accounts on the
-- internal test domain were never filtered out of the extract. Both inflate
-- customer counts and drag down average order value if left alone.
--
-- stg_customer_accounts keeps every source row and maps it to the surviving
-- master account, so downstream tables can re-point orders at the right
-- customer instead of silently dropping them.

create or replace view staging.stg_customer_accounts as
with normalised as (
    select
        customer_id                                          as source_customer_id,
        lower(trim(email))                                   as email,
        trim(first_name)                                     as first_name,
        trim(last_name)                                      as last_name,
        signup_ts,
        upper(trim(country))                                 as country_key,
        lower(trim(acquisition_channel))                     as acquisition_channel,
        birth_year,
        coalesce(marketing_opt_in, false)                    as marketing_opt_in
    from raw.customers
),

ranked as (
    select
        *,
        row_number() over (
            partition by email
            order by signup_ts, source_customer_id
        ) as account_seq
    from normalised
),

master as (
    select email, source_customer_id as customer_id
    from ranked
    where account_seq = 1
)

select
    ranked.source_customer_id,
    master.customer_id,
    ranked.email,
    ranked.first_name,
    ranked.last_name,
    ranked.signup_ts,
    cast(ranked.signup_ts as date)                           as signup_date,
    case ranked.country_key
        when 'US'             then 'United States'
        when 'USA'            then 'United States'
        when 'UNITED STATES'  then 'United States'
        when 'UNITED KINGDOM' then 'United Kingdom'
        when 'CANADA'         then 'Canada'
        when 'GERMANY'        then 'Germany'
        when 'FRANCE'         then 'France'
        when 'AUSTRALIA'      then 'Australia'
        else 'Unknown'
    end                                                      as country,
    ranked.acquisition_channel,
    ranked.birth_year,
    ranked.marketing_opt_in,
    ranked.account_seq > 1                                   as is_duplicate_account,
    ranked.email like '%@solstice-internal.test'             as is_internal_account
from ranked
join master
    on ranked.email = master.email;

-- One row per real customer.
create or replace view staging.stg_customers as
select
    customer_id,
    email,
    first_name,
    last_name,
    signup_ts,
    signup_date,
    date_trunc('month', signup_date)                         as cohort_month,
    country,
    acquisition_channel,
    acquisition_channel in ('paid_search', 'paid_social', 'display', 'affiliate')
                                                             as is_paid_acquisition,
    birth_year,
    marketing_opt_in
from staging.stg_customer_accounts
where not is_duplicate_account
  and not is_internal_account;
