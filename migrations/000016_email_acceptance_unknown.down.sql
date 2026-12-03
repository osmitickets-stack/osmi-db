-- Revert only on an empty or fully reconciled database. Production rollback
-- keeps this additive schema and rolls back the Worker image instead.
DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM notifications.email_dlq_recovery_audit)
       OR EXISTS (SELECT 1 FROM notifications.ticket_email_jobs
               WHERE status IN ('preparing','acceptance_unknown'))
       OR EXISTS (SELECT 1 FROM notifications.ticket_email_attempts
                  WHERE status IN ('preparing','acceptance_unknown')) THEN
        RAISE EXCEPTION 'cannot remove A3 states while rows use them';
    END IF;
END
$$;

DROP TABLE notifications.email_dlq_recovery_audit;

DROP INDEX notifications.ticket_email_attempts_recent_failures_idx;
DROP INDEX notifications.ticket_email_jobs_attention_idx;

DROP INDEX notifications.ticket_email_jobs_expired_lease_idx;
CREATE INDEX ticket_email_jobs_expired_lease_idx
    ON notifications.ticket_email_jobs (lease_until, id)
    WHERE status = 'sending';

ALTER TABLE notifications.ticket_email_attempts
    DROP CONSTRAINT ticket_email_attempts_status_check,
    ADD CONSTRAINT ticket_email_attempts_status_check
        CHECK (status IN ('sending', 'transport_failed', 'accepted',
                         'delayed', 'delivered', 'bounced', 'complained',
                         'rejected'));

ALTER TABLE notifications.ticket_email_jobs
    DROP CONSTRAINT ticket_email_jobs_status_check,
    ADD CONSTRAINT ticket_email_jobs_status_check
        CHECK (status IN ('pending', 'sending', 'retrying', 'accepted',
                         'delayed', 'delivered', 'bounced', 'complained',
                         'rejected', 'exhausted'));
