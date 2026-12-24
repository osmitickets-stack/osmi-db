DROP VIEW IF EXISTS billing.refund_review_alert_counts;
DROP TRIGGER IF EXISTS external_refund_needs_review ON billing.refunds;
DROP FUNCTION IF EXISTS billing.open_external_refund_review();
DROP TRIGGER IF EXISTS refund_request_needs_review ON billing.refund_requests;
DROP FUNCTION IF EXISTS billing.open_refund_request_review();
DROP TABLE IF EXISTS billing.refund_review_cases;
