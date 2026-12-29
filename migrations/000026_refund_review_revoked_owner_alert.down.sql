CREATE OR REPLACE VIEW billing.refund_review_alert_counts AS
SELECT count(*) FILTER (WHERE status='open') AS open_cases,
       count(*) FILTER (WHERE status='open' AND due_at<now()) AS overdue_cases,
       count(*) FILTER (WHERE status='open' AND owner_user_id IS NULL) AS unassigned_cases
FROM billing.refund_review_cases;
