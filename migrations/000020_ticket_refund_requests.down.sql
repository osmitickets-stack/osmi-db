-- Safe only before any real refund request or snapshot has been written.
ALTER TABLE billing.refunds DROP COLUMN IF EXISTS request_id;
DROP TABLE IF EXISTS billing.refund_request_audit;
DROP TABLE IF EXISTS billing.refund_ticket_holds;
DROP TABLE IF EXISTS billing.refund_ticket_claims;
DROP TABLE IF EXISTS billing.refund_request_tickets;
DROP TABLE IF EXISTS billing.refund_requests;
DROP TABLE IF EXISTS billing.ticket_price_snapshots;
