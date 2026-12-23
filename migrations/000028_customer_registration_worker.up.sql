-- The Email Worker, which alone has SES/IMDS access, creates the one-time
-- code immediately before the send. The Server never stores plaintext codes.
ALTER TABLE auth.customer_registration_challenges
  ALTER COLUMN challenge_hash DROP NOT NULL,
  ALTER COLUMN attempt_id DROP NOT NULL,
  ADD COLUMN lease_until timestamptz,
  ADD COLUMN next_attempt_at timestamptz NOT NULL DEFAULT now();
ALTER TABLE auth.customer_registration_challenges
  DROP CONSTRAINT customer_registration_challenges_delivery_status_check;
ALTER TABLE auth.customer_registration_challenges
  ADD CONSTRAINT customer_registration_challenges_delivery_status_check
  CHECK (delivery_status IN ('pending','preparing','sending','accepted',
    'acceptance_unknown','delayed','delivered','bounced','complained','rejected'));
CREATE INDEX customer_registration_due_idx
  ON auth.customer_registration_challenges(next_attempt_at,email)
  WHERE delivery_status='pending';
CREATE INDEX customer_registration_lease_idx
  ON auth.customer_registration_challenges(lease_until,email)
  WHERE delivery_status IN ('preparing','sending');
ALTER TABLE auth.customer_registration_send_attempts
  DROP CONSTRAINT customer_registration_send_attempts_status_check;
ALTER TABLE auth.customer_registration_send_attempts
  ADD CONSTRAINT customer_registration_send_attempts_status_check
  CHECK (status IN ('pending','sending','accepted','acceptance_unknown',
    'delayed','delivered','bounced','complained','rejected'));
