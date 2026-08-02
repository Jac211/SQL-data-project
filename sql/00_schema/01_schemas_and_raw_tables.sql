-- Raw landing tables.
--
-- These mirror the source extracts exactly: permissive types, no constraints,
-- no cleaning. Anything that arrives broken is allowed to land broken so that
-- the staging layer has something to fix and the tests have something to catch.

create schema if not exists raw;
create schema if not exists staging;
create schema if not exists marts;

drop table if exists raw.customers;
create table raw.customers (
    customer_id         bigint,
    email               varchar,
    first_name          varchar,
    last_name           varchar,
    signup_ts           timestamp,
    country             varchar,   -- free text, inconsistently cased
    acquisition_channel varchar,
    birth_year          integer,
    marketing_opt_in    boolean
);

drop table if exists raw.products;
create table raw.products (
    product_id      bigint,
    sku             varchar,
    product_name    varchar,
    category        varchar,
    subcategory     varchar,
    unit_cost       decimal(10, 2),
    list_price      decimal(10, 2),
    launched_on     date,
    discontinued_on date
);

drop table if exists raw.orders;
create table raw.orders (
    order_id         bigint,
    customer_id      bigint,
    ordered_at       timestamp,
    status           varchar,
    order_channel    varchar,
    promo_code       varchar,
    currency         varchar,
    shipping_country varchar,   -- nullable in the source
    shipping_cost    decimal(10, 2),
    shipped_at       timestamp,
    delivered_at     timestamp  -- occasionally earlier than shipped_at
);

drop table if exists raw.order_items;
create table raw.order_items (
    order_item_id   bigint,
    order_id        bigint,    -- not always present in raw.orders
    product_id      bigint,
    quantity        integer,   -- occasionally zero or negative
    unit_price      decimal(10, 2),
    discount_amount decimal(10, 2)
);

drop table if exists raw.returns;
create table raw.returns (
    return_id     bigint,
    order_item_id bigint,
    returned_at   timestamp,
    reason        varchar,
    refund_amount decimal(10, 2)
);

drop table if exists raw.web_events;
create table raw.web_events (
    event_id     bigint,
    session_id   bigint,
    customer_id  bigint,   -- null for anonymous traffic
    event_ts     timestamp,
    event_type   varchar,
    device       varchar,
    utm_source   varchar,
    utm_medium   varchar,
    utm_campaign varchar,
    product_id   bigint
);

drop table if exists raw.marketing_spend;
create table raw.marketing_spend (
    spend_date  date,
    channel     varchar,
    campaign    varchar,
    cost        decimal(12, 2),   -- USD
    impressions bigint,
    clicks      bigint
);

drop table if exists raw.fx_rates;
create table raw.fx_rates (
    rate_date   date,
    currency    varchar,
    rate_to_usd decimal(12, 6)
);
