-- A5.1.22: additive ticket-level refund provenance. Rates are not enabled.
CREATE TABLE billing.ticket_price_snapshots (
  ticket_id bigint PRIMARY KEY REFERENCES ticketing.tickets(id),
  order_id bigint NOT NULL REFERENCES billing.orders(id),
  currency global.currency_code NOT NULL,
  face_minor bigint NOT NULL CHECK (face_minor >= 0),
  tax_minor bigint NOT NULL DEFAULT 0 CHECK (tax_minor >= 0),
  service_fee_minor bigint NOT NULL DEFAULT 0 CHECK (service_fee_minor >= 0),
  payment_fee_minor bigint NOT NULL DEFAULT 0 CHECK (payment_fee_minor >= 0),
  discount_minor bigint NOT NULL DEFAULT 0 CHECK (discount_minor >= 0),
  paid_minor bigint NOT NULL CHECK (paid_minor >= 0),
  policy_version text NOT NULL,
  recorded_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT ticket_price_snapshot_sum CHECK
    (paid_minor = face_minor + tax_minor + service_fee_minor + payment_fee_minor - discount_minor)
);
CREATE INDEX ticket_price_snapshots_order_idx ON billing.ticket_price_snapshots(order_id);

CREATE TABLE billing.refund_requests (
  id bigserial PRIMARY KEY,
  public_uuid uuid NOT NULL DEFAULT gen_random_uuid() UNIQUE,
  order_id bigint NOT NULL REFERENCES billing.orders(id),
  payment_id bigint NOT NULL REFERENCES billing.payments(id),
  requested_by bigint REFERENCES auth.users(id),
  reason_code varchar(32) NOT NULL CHECK (reason_code IN (
    'voluntary', 'event_cancelled', 'event_changed', 'platform_error',
    'duplicate_charge', 'payment_error', 'fraud', 'chargeback', 'other')),
  reason_note text,
  status varchar(24) NOT NULL DEFAULT 'requested' CHECK (status IN (
    'requested', 'approved', 'rejected', 'processing', 'succeeded', 'failed', 'review_required')),
  requested_minor bigint NOT NULL CHECK (requested_minor > 0),
  approved_minor bigint CHECK (approved_minor > 0),
  customer_refund_minor bigint CHECK (customer_refund_minor >= 0),
  unrecovered_fee_minor bigint CHECK (unrecovered_fee_minor >= 0),
  legal_compensation_minor bigint CHECK (legal_compensation_minor >= 0),
  economic_responsibility varchar(24) NOT NULL DEFAULT 'pending_legal' CHECK
    (economic_responsibility IN ('pending_legal', 'osmi', 'organizer', 'processor', 'shared')),
  policy_version text NOT NULL,
  provider_idempotency_key varchar(255) UNIQUE,
  approved_by bigint REFERENCES auth.users(id),
  rejected_by bigint REFERENCES auth.users(id),
  rejection_reason text,
  requested_at timestamptz NOT NULL DEFAULT now(),
  approved_at timestamptz,
  processing_at timestamptz,
  completed_at timestamptz,
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT refund_approved_amount_check CHECK (approved_minor IS NULL OR approved_minor <= requested_minor)
);
CREATE INDEX refund_requests_order_idx ON billing.refund_requests(order_id, requested_at);
CREATE INDEX refund_requests_open_idx ON billing.refund_requests(status, requested_at)
  WHERE status IN ('requested', 'approved', 'processing', 'review_required');

CREATE TABLE billing.refund_request_tickets (
  request_id bigint NOT NULL REFERENCES billing.refund_requests(id),
  ticket_id bigint NOT NULL REFERENCES ticketing.tickets(id),
  amount_minor bigint NOT NULL CHECK (amount_minor > 0),
  PRIMARY KEY (request_id, ticket_id)
);
CREATE INDEX refund_request_tickets_ticket_idx ON billing.refund_request_tickets(ticket_id);

-- A claim prevents two live requests for the same ticket; it does not block QR.
CREATE TABLE billing.refund_ticket_claims (
  ticket_id bigint PRIMARY KEY REFERENCES ticketing.tickets(id),
  request_id bigint NOT NULL REFERENCES billing.refund_requests(id),
  claimed_at timestamptz NOT NULL DEFAULT now()
);

-- A processing hold blocks QR, check-in and transfer until a confirmed outcome.
CREATE TABLE billing.refund_ticket_holds (
  ticket_id bigint PRIMARY KEY REFERENCES ticketing.tickets(id),
  request_id bigint NOT NULL REFERENCES billing.refund_requests(id),
  held_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE billing.refund_request_audit (
  id bigserial PRIMARY KEY,
  request_id bigint NOT NULL REFERENCES billing.refund_requests(id),
  from_status varchar(24),
  to_status varchar(24) NOT NULL,
  actor_user_id bigint REFERENCES auth.users(id),
  provider_event_id varchar(255),
  note text,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX refund_request_audit_request_idx ON billing.refund_request_audit(request_id, id);

ALTER TABLE billing.refunds ADD COLUMN request_id bigint UNIQUE REFERENCES billing.refund_requests(id);
