-- Date spine covering the full order history, plus a single-row table holding
-- the reporting as-of date. Every "days since" calculation in the analysis
-- queries reads from warehouse_meta rather than current_date, so results stay
-- reproducible no matter when the project is run.

create or replace table marts.dim_date as
with spine as (
    select unnest(generate_series(
        (select min(order_date) from staging.stg_orders),
        (select max(order_date) from staging.stg_orders),
        interval 1 day
    )) as date_day
)
select
    cast(date_day as date)                       as date_day,
    year(date_day)                               as year,
    quarter(date_day)                            as quarter,
    month(date_day)                              as month,
    monthname(date_day)                          as month_name,
    date_trunc('month', cast(date_day as date))  as month_start,
    date_trunc('week', cast(date_day as date))   as week_start,
    dayofweek(date_day)                          as day_of_week,
    dayname(date_day)                            as day_name,
    dayofweek(date_day) in (0, 6)                as is_weekend,
    month(date_day) in (11, 12)                  as is_peak_season
from spine;

create or replace table marts.warehouse_meta as
select
    (select max(order_date) from staging.stg_orders) as as_of_date,
    (select min(order_date) from staging.stg_orders) as history_start_date,
    (select min(event_date) from staging.stg_web_events) as clickstream_start_date,
    current_localtimestamp()                         as built_at;
