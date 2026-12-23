DROP INDEX auth.customer_registration_lease_idx;
DROP INDEX auth.customer_registration_due_idx;
-- A rollback cannot discard an in-flight code/attempt. Stop explicitly
-- until those records have been reconciled by an operator.
DO $$ BEGIN
  IF EXISTS (SELECT 1 FROM auth.customer_registration_challenges
             WHERE challenge_hash IS NULL OR attempt_id IS NULL
                OR delivery_status IN ('preparing','sending')) THEN
    RAISE EXCEPTION 'registration challenges require reconciliation before downgrade';
  END IF;
  IF EXISTS (SELECT 1 FROM auth.customer_registration_send_attempts
             WHERE status='sending') THEN
    RAISE EXCEPTION 'registration send attempts require reconciliation before downgrade';
  END IF;
END $$;
ALTER TABLE auth.customer_registration_send_attempts
  DROP CONSTRAINT customer_registration_send_attempts_status_check;
ALTER TABLE auth.customer_registration_send_attempts
  ADD CONSTRAINT customer_registration_send_attempts_status_check
  CHECK (status IN ('pending','accepted','acceptance_unknown',
    'delayed','delivered','bounced','complained','rejected'));
ALTER TABLE auth.customer_registration_challenges
  DROP CONSTRAINT customer_registration_challenges_delivery_status_check;
ALTER TABLE auth.customer_registration_challenges
  ADD CONSTRAINT customer_registration_challenges_delivery_status_check
  CHECK (delivery_status IN ('pending','accepted','acceptance_unknown'));
ALTER TABLE auth.customer_registration_challenges
  DROP COLUMN lease_until,
  DROP COLUMN next_attempt_at,
  ALTER COLUMN challenge_hash SET NOT NULL,
  ALTER COLUMN attempt_id SET NOT NULL;
