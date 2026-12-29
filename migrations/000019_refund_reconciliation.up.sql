-- A5.1.22: one provider refund per ledger row, with a durable review queue.
-- A partial refund does not identify a ticket by amount alone.
ALTER TABLE billing.refunds
  ADD COLUMN reconciliation_status varchar(24) NOT NULL DEFAULT 'pending',
  ADD COLUMN reconciliation_note text,
  ADD COLUMN reconciled_at timestamptz,
  ADD CONSTRAINT refunds_reconciliation_status_check
    CHECK (reconciliation_status IN ('pending', 'review_required', 'reconciled', 'failed'));

CREATE UNIQUE INDEX refunds_provider_refund_id_unique
  ON billing.refunds (provider_refund_id)
  WHERE provider_refund_id IS NOT NULL;

CREATE INDEX refunds_reconciliation_open_idx
  ON billing.refunds (created_at, id)
  WHERE reconciliation_status IN ('pending', 'review_required');

CREATE TABLE billing.refund_ticket_allocations (
  refund_id bigint NOT NULL REFERENCES billing.refunds(id),
  ticket_id bigint NOT NULL REFERENCES ticketing.tickets(id),
  reviewed_by bigint NOT NULL REFERENCES auth.users(id),
  created_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (refund_id, ticket_id)
);

CREATE INDEX refund_ticket_allocations_ticket_idx
  ON billing.refund_ticket_allocations (ticket_id);
