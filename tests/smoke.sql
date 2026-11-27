-- Run with ON_ERROR_STOP enabled. Closing the session also rolls back on failure.
BEGIN;
SELECT pg_advisory_xact_lock(164227, 10);
TRUNCATE olist.customers, olist.products, olist.orders, olist.items, olist.payments;

INSERT INTO olist.customers VALUES ('customer', 'MG');
INSERT INTO olist.products VALUES ('product', NULL);
INSERT INTO olist.orders VALUES
    ('split', 'customer', 'delivered', '2018-02-01'),
    ('one-cent', 'customer', 'delivered', '2018-02-02'),
    ('two-cents', 'customer', 'shipped', '2018-02-02'),
    ('missing', 'customer', 'canceled', '2018-02-03');
INSERT INTO olist.items VALUES
    ('split', 1, 'product', 20.00, 3.00),
    ('split', 2, 'product', 10.00, 2.00),
    ('one-cent', 1, 'product', 14.00, 1.00),
    ('two-cents', 1, 'product', 7.00, 1.00);
INSERT INTO olist.payments VALUES
    ('split', 1, 10.00), ('split', 2, 25.00),
    ('one-cent', 1, 15.01), ('two-cents', 1, 7.98);

DO $$
BEGIN
    IF (SELECT count(*) FROM olist.payment_exceptions) <> 2
       OR NOT EXISTS (
           SELECT 1 FROM olist.payment_exceptions
           WHERE order_id = 'two-cents' AND difference = -0.02
                 AND reason = 'amount_mismatch'
       )
       OR NOT EXISTS (
           SELECT 1 FROM olist.payment_exceptions
           WHERE order_id = 'missing' AND paid_amount IS NULL AND expected_amount = 0
                 AND reason = 'missing_payment'
       ) THEN
        RAISE EXCEPTION 'Unexpected reconciliation';
    END IF;
    IF NOT EXISTS (
        SELECT 1 FROM olist.monthly_sales
        WHERE month = '2018-02-01' AND customer_state = 'MG'
              AND sales = 44.00 AND order_count = 2 AND average_ticket = 22.00
    ) OR NOT EXISTS (
        SELECT 1 FROM olist.top_categories
        WHERE month = '2018-02-01' AND category = 'uncategorized'
              AND category_rank = 1 AND sales = 44.00
    ) THEN
        RAISE EXCEPTION 'Unexpected sales or category totals';
    END IF;
END $$;

ROLLBACK;
