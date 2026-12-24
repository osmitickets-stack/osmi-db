-- An open case assigned to an inactive or no-longer-authorized administrator
-- requires a new owner. Keep the original due_at and audit trail intact.
CREATE OR REPLACE VIEW billing.refund_review_alert_counts AS
SELECT count(*) FILTER (WHERE c.status='open') AS open_cases,
       count(*) FILTER (WHERE c.status='open' AND c.due_at<now()) AS overdue_cases,
       count(*) FILTER (WHERE c.status='open' AND
         (c.owner_user_id IS NULL OR coalesce(u.is_active AND u.is_superuser,false)=false)) AS unassigned_cases
FROM billing.refund_review_cases c
LEFT JOIN auth.users u ON u.id=c.owner_user_id;
