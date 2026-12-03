-- A3: distinguish preparation (no SES call yet) from an uncertain acceptance.
-- Only acceptance_unknown jobs are held for reconciliation.
ALTER TABLE notifications.ticket_email_jobs
    DROP CONSTRAINT ticket_email_jobs_status_check,
    ADD CONSTRAINT ticket_email_jobs_status_check
        CHECK (status IN ('pending', 'preparing', 'sending', 'retrying', 'accepted',
                         'delayed', 'delivered', 'bounced', 'complained',
                         'rejected', 'exhausted', 'acceptance_unknown'));

ALTER TABLE notifications.ticket_email_attempts
    DROP CONSTRAINT ticket_email_attempts_status_check,
    ADD CONSTRAINT ticket_email_attempts_status_check
        CHECK (status IN ('preparing', 'sending', 'transport_failed', 'accepted',
                         'delayed', 'delivered', 'bounced', 'complained',
                         'rejected', 'acceptance_unknown'));

DROP INDEX notifications.ticket_email_jobs_expired_lease_idx;
CREATE INDEX ticket_email_jobs_expired_lease_idx
    ON notifications.ticket_email_jobs (lease_until, id)
    WHERE status IN ('preparing', 'sending');

-- Keep the once-per-minute alarm query bounded as historical jobs grow.
CREATE INDEX ticket_email_jobs_attention_idx
    ON notifications.ticket_email_jobs (status)
    WHERE status IN ('exhausted', 'rejected', 'acceptance_unknown');
CREATE INDEX ticket_email_attempts_recent_failures_idx
    ON notifications.ticket_email_attempts (created_at)
    WHERE status = 'transport_failed';

-- A selected archive replay is recorded in the same transaction as the
-- event state change. No recipient address, body or QR is stored here.
CREATE TABLE notifications.email_dlq_recovery_audit (
    body_sha256 char(64) PRIMARY KEY,
    archive_sha256 char(64) NOT NULL,
    attempt_id uuid NOT NULL REFERENCES notifications.ticket_email_attempts(id),
    event_type text NOT NULL,
    approval_ref text NOT NULL CHECK (length(approval_ref) BETWEEN 1 AND 128),
    applied_at timestamptz NOT NULL DEFAULT now()
);
