BEGIN;

-- Preserve the local-part spelling of the checkout mailbox. Some providers
-- treat local parts as case-sensitive. The domain is case-insensitive.
CREATE FUNCTION billing.guest_recovery_mailbox_key(address text)
RETURNS bytea LANGUAGE sql IMMUTABLE STRICT PARALLEL SAFE AS $$
  SELECT public.digest(
    'osmi:guest-purchase:' || split_part(btrim(address), '@', 1)
    || '@' || lower(split_part(btrim(address), '@', 2)), 'sha256')
$$;

CREATE INDEX guest_recovery_paid_mailbox_idx
  ON billing.orders (billing.guest_recovery_mailbox_key(customer_email::text), id)
  WHERE payment_status IN ('paid','partially_refunded','refunded');

CREATE VIEW billing.guest_recoverable_orders AS
SELECT o.id, o.public_uuid, o.customer_id, o.customer_email::text AS original_email,
       o.payment_status, o.created_at,
       billing.guest_recovery_mailbox_key(o.customer_email::text) AS mailbox_key
FROM billing.orders o
LEFT JOIN crm.customers c ON c.id = o.customer_id
WHERE o.payment_status IN ('paid','partially_refunded','refunded')
  AND (o.customer_id IS NULL OR
       (c.id IS NOT NULL AND c.user_id IS NULL AND
        billing.guest_recovery_mailbox_key(c.email::text) =
        billing.guest_recovery_mailbox_key(o.customer_email::text)));

CREATE VIEW billing.guest_recoverable_tickets AS
SELECT t.id, t.public_uuid, t.order_id, t.event_id, t.ticket_type_id, t.code,
       t.status, t.qr_code_data, t.checked_in_at, t.final_price, t.currency, t.created_at
FROM ticketing.tickets t
JOIN billing.guest_recoverable_orders o ON o.id = t.order_id
WHERE t.status IN ('sold','checked_in','cancelled','refunded')
  AND t.transferred_at IS NULL AND t.transferred_from IS NULL
  AND (t.customer_id IS NULL OR t.customer_id = o.customer_id);

CREATE TABLE billing.guest_purchase_challenges (
  mailbox_key bytea PRIMARY KEY CHECK (octet_length(mailbox_key)=32),
  challenge_hash bytea CHECK (octet_length(challenge_hash)=32),
  wrong_attempts integer NOT NULL DEFAULT 0 CHECK (wrong_attempts BETWEEN 0 AND 5),
  created_at timestamptz NOT NULL DEFAULT now(),
  expires_at timestamptz NOT NULL,
  window_at timestamptz NOT NULL DEFAULT now(),
  window_count integer NOT NULL DEFAULT 1 CHECK (window_count BETWEEN 1 AND 3),
  attempt_id uuid,
  lease_until timestamptz,
  delivery_status text NOT NULL DEFAULT 'pending' CHECK (delivery_status IN (
    'pending','unavailable','sending','accepted','acceptance_unknown',
    'delayed','delivered','bounced','complained','rejected'))
);
CREATE INDEX guest_purchase_pending_idx ON billing.guest_purchase_challenges(created_at,mailbox_key)
  WHERE delivery_status='pending';
CREATE INDEX guest_purchase_lease_idx ON billing.guest_purchase_challenges(lease_until)
  WHERE delivery_status='sending';
CREATE INDEX guest_purchase_challenge_expiry_idx ON billing.guest_purchase_challenges(expires_at);

CREATE TABLE billing.guest_purchase_send_attempts (
  id uuid PRIMARY KEY,
  recipient_sha256 text NOT NULL CHECK (length(recipient_sha256)=64),
  status text NOT NULL CHECK (status IN ('sending','accepted','acceptance_unknown','delayed','delivered','bounced','complained','rejected')),
  message_id text,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX guest_purchase_send_created_idx ON billing.guest_purchase_send_attempts(created_at);

CREATE TABLE billing.guest_purchase_sessions (
  token_hash bytea PRIMARY KEY CHECK(octet_length(token_hash)=32),
  mailbox_key bytea NOT NULL CHECK(octet_length(mailbox_key)=32),
  expires_at timestamptz NOT NULL
);
CREATE INDEX guest_purchase_session_expiry_idx ON billing.guest_purchase_sessions(expires_at);

CREATE TABLE billing.guest_purchase_session_orders (
  token_hash bytea NOT NULL REFERENCES billing.guest_purchase_sessions(token_hash) ON DELETE CASCADE,
  order_id bigint NOT NULL REFERENCES billing.orders(id) ON DELETE CASCADE,
  PRIMARY KEY(token_hash,order_id)
);

COMMIT;
