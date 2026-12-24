BEGIN;
ALTER TABLE billing.refund_guest_access
  DROP CONSTRAINT refund_guest_access_challenge_delivery_status_check,
  ADD COLUMN challenge_send_lease_until timestamptz,
  ADD COLUMN challenge_recipient_sha256 text,
  ADD CONSTRAINT refund_guest_access_challenge_delivery_status_check
    CHECK (challenge_delivery_status IN ('pending','sending','accepted','acceptance_unknown',
      'delayed','delivered','bounced','complained','rejected'));

CREATE TABLE billing.refund_guest_send_attempts (
  id uuid PRIMARY KEY,
  request_id bigint NOT NULL REFERENCES billing.refund_guest_access(request_id) ON DELETE CASCADE,
  recipient_sha256 text NOT NULL,
  status text NOT NULL CHECK (status IN ('sending','accepted','acceptance_unknown',
    'delayed','delivered','bounced','complained','rejected')),
  message_id text,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX refund_guest_send_attempt_request_idx ON billing.refund_guest_send_attempts(request_id);
CREATE INDEX refund_guest_email_pending_idx ON billing.refund_guest_access(updated_at,request_id)
  WHERE challenge_delivery_status='pending' AND challenge_attempt_id IS NULL;
CREATE INDEX refund_guest_email_sending_idx ON billing.refund_guest_access(challenge_send_lease_until)
  WHERE challenge_delivery_status='sending';

-- An old pending row with an attempt ID may already have reached SES.
UPDATE billing.refund_guest_access SET challenge_delivery_status='acceptance_unknown'
  WHERE challenge_attempt_id IS NOT NULL AND challenge_delivery_status='pending';
INSERT INTO billing.refund_guest_send_attempts(id,request_id,recipient_sha256,status,message_id)
  SELECT a.challenge_attempt_id,a.request_id,
    encode(sha256(convert_to(lower(btrim(o.customer_email::text)), 'UTF8')), 'hex'),
    a.challenge_delivery_status,a.challenge_message_id
  FROM billing.refund_guest_access a JOIN billing.refund_requests r ON r.id=a.request_id
  JOIN billing.orders o ON o.id=r.order_id WHERE a.challenge_attempt_id IS NOT NULL;
COMMIT;
