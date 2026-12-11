-- A5.1.21: one durable order per checkout attempt, including concurrent requests.
-- Historical orders have no checkout_attempt_id and remain untouched.
CREATE UNIQUE INDEX orders_checkout_attempt_id_key
    ON billing.orders ((metadata->>'checkout_attempt_id'))
    WHERE metadata ? 'checkout_attempt_id';
