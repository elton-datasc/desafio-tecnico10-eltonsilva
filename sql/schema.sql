CREATE SCHEMA IF NOT EXISTS olist;

CREATE TABLE IF NOT EXISTS olist.customers (
    customer_id text PRIMARY KEY,
    customer_state text NOT NULL
);

CREATE TABLE IF NOT EXISTS olist.products (
    product_id text PRIMARY KEY,
    product_category_name text
);

CREATE TABLE IF NOT EXISTS olist.orders (
    order_id text PRIMARY KEY,
    customer_id text NOT NULL REFERENCES olist.customers,
    order_status text NOT NULL,
    order_purchase_timestamp timestamp NOT NULL
);

CREATE TABLE IF NOT EXISTS olist.items (
    order_id text REFERENCES olist.orders,
    order_item_id integer,
    product_id text NOT NULL REFERENCES olist.products,
    price numeric(14, 2) NOT NULL,
    freight_value numeric(14, 2) NOT NULL,
    PRIMARY KEY (order_id, order_item_id)
);

CREATE TABLE IF NOT EXISTS olist.payments (
    order_id text REFERENCES olist.orders,
    payment_sequential integer,
    payment_value numeric(14, 2) NOT NULL,
    PRIMARY KEY (order_id, payment_sequential)
);
