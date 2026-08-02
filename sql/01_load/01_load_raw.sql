-- Load the gzipped source extracts into the raw schema.
-- Paths are relative to the repository root, which is where the runner sets
-- DuckDB's working directory.

copy raw.customers       from 'data/raw/customers.csv.gz'       (format csv, header true);
copy raw.products        from 'data/raw/products.csv.gz'        (format csv, header true);
copy raw.orders          from 'data/raw/orders.csv.gz'          (format csv, header true);
copy raw.order_items     from 'data/raw/order_items.csv.gz'     (format csv, header true);
copy raw.returns         from 'data/raw/returns.csv.gz'         (format csv, header true);
copy raw.web_events      from 'data/raw/web_events.csv.gz'      (format csv, header true);
copy raw.marketing_spend from 'data/raw/marketing_spend.csv.gz' (format csv, header true);
copy raw.fx_rates        from 'data/raw/fx_rates.csv.gz'        (format csv, header true);
