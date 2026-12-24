BEGIN;
LOCK TABLE billing.refund_guest_access, billing.refund_guest_send_attempts IN ACCESS EXCLUSIVE MODE;
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM billing.refund_guest_send_attempts)
    OR EXISTS (SELECT 1 FROM billing.refund_guest_access WHERE challenge_expires_at IS NOT NULL)
  THEN
    RAISE EXCEPTION 'refund guest email work must be preserved before downgrade';
  END IF;
END $$;
DROP INDEX billing.refund_guest_email_sending_idx;
DROP INDEX billing.refund_guest_email_pending_idx;
DROP TABLE billing.refund_guest_send_attempts;
ALTER TABLE billing.refund_guest_access
  DROP CONSTRAINT refund_guest_access_challenge_delivery_status_check,
  DROP COLUMN challenge_send_lease_until,
  DROP COLUMN challenge_recipient_sha256,
  ADD CONSTRAINT refund_guest_access_challenge_delivery_status_check
    CHECK (challenge_delivery_status IN ('pending','accepted','acceptance_unknown',
      'delayed','delivered','bounced','complained','rejected'));
COMMIT;
