DROP TABLE IF EXISTS billing.refund_guest_access;
DROP TRIGGER IF EXISTS refund_status_notice ON billing.refund_request_audit;
DROP FUNCTION IF EXISTS notifications.enqueue_refund_status_notice();
DROP INDEX IF EXISTS notifications.refund_notice_provider_idx;
DROP INDEX IF EXISTS notifications.refund_notice_attempt_idx;
DROP INDEX IF EXISTS notifications.refund_notice_lease_idx;
DROP INDEX IF EXISTS notifications.refund_notice_due_idx;
ALTER TABLE notifications.messages
  DROP COLUMN IF EXISTS last_event_at,
  DROP COLUMN IF EXISTS lease_until,
  DROP COLUMN IF EXISTS current_attempt_id,
  DROP COLUMN IF EXISTS refund_audit_id;
