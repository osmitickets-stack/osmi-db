DROP TABLE IF EXISTS billing.refund_ticket_allocations;
DROP INDEX IF EXISTS billing.refunds_reconciliation_open_idx;
DROP INDEX IF EXISTS billing.refunds_provider_refund_id_unique;
ALTER TABLE billing.refunds
  DROP CONSTRAINT IF EXISTS refunds_reconciliation_status_check,
  DROP COLUMN IF EXISTS reconciled_at,
  DROP COLUMN IF EXISTS reconciliation_note,
  DROP COLUMN IF EXISTS reconciliation_status;
