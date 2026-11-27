CREATE OR REPLACE VIEW olist.monthly_sales AS
SELECT date_trunc('month', o.order_purchase_timestamp)::date AS month,
       c.customer_state,
       coalesce(sum(i.price), 0.00) AS sales,
       count(DISTINCT o.order_id) AS order_count,
       round(coalesce(sum(i.price), 0.00) / count(DISTINCT o.order_id), 2) AS average_ticket
FROM olist.orders o
JOIN olist.customers c USING (customer_id)
LEFT JOIN olist.items i USING (order_id)
WHERE o.order_status = 'delivered'
GROUP BY 1, 2;

CREATE OR REPLACE VIEW olist.top_categories AS
WITH category_sales AS (
    SELECT date_trunc('month', o.order_purchase_timestamp)::date AS month,
           coalesce(p.product_category_name, 'uncategorized') AS category,
           sum(i.price) AS sales
    FROM olist.orders o
    JOIN olist.items i USING (order_id)
    JOIN olist.products p USING (product_id)
    WHERE o.order_status = 'delivered'
    GROUP BY 1, 2
), ranked AS (
    SELECT *, row_number() OVER (
        PARTITION BY month ORDER BY sales DESC, category COLLATE "C"
    ) AS category_rank
    FROM category_sales
)
SELECT month, category_rank, category, sales
FROM ranked
WHERE category_rank <= 10;

CREATE OR REPLACE VIEW olist.payment_exceptions AS
WITH item_totals AS (
    SELECT order_id, sum(price + freight_value) AS expected_amount
    FROM olist.items
    GROUP BY order_id
), payment_totals AS (
    SELECT order_id, sum(payment_value) AS paid_amount
    FROM olist.payments
    GROUP BY order_id
), comparisons AS (
    SELECT o.order_id, o.order_status,
           coalesce(i.expected_amount, 0.00) AS expected_amount,
           p.paid_amount
    FROM olist.orders o
    LEFT JOIN item_totals i USING (order_id)
    LEFT JOIN payment_totals p USING (order_id)
)
SELECT *, paid_amount - expected_amount AS difference,
       CASE WHEN paid_amount IS NULL THEN 'missing_payment'
            ELSE 'amount_mismatch' END AS reason
FROM comparisons
WHERE paid_amount IS NULL OR abs(paid_amount - expected_amount) > 0.01;

CREATE OR REPLACE VIEW olist.data_quality AS
SELECT
    (SELECT count(*) FROM olist.products WHERE product_category_name IS NULL)
        AS uncategorized_products,
    (SELECT count(*) FROM olist.orders o
     WHERE NOT EXISTS (SELECT 1 FROM olist.items i WHERE i.order_id = o.order_id))
        AS orders_without_items,
    (SELECT count(*) FROM olist.payment_exceptions WHERE reason = 'missing_payment')
        AS orders_without_payments,
    (SELECT count(*) FROM olist.payment_exceptions WHERE reason = 'amount_mismatch')
        AS payment_mismatches;
