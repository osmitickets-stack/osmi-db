-- A5.1.22: durable ownership for financial outcomes requiring investigation.
-- This does not settle money or release any ticket credential.
CREATE TABLE billing.refund_review_cases (
  id bigserial PRIMARY KEY,
  request_id bigint UNIQUE REFERENCES billing.refund_requests(id),
  refund_id bigint UNIQUE REFERENCES billing.refunds(id),
  owner_role text NOT NULL DEFAULT 'admin' CHECK (owner_role='admin'),
  owner_user_id bigint REFERENCES auth.users(id),
  status text NOT NULL DEFAULT 'open' CHECK (status IN ('open','resolved')),
  opened_at timestamptz NOT NULL DEFAULT now(),
  due_at timestamptz NOT NULL DEFAULT (now()+interval '1 hour'),
  resolved_at timestamptz,
  resolved_by bigint REFERENCES auth.users(id),
  resolution_source text CHECK (resolution_source IN ('provider_reconciled','admin_verified')),
  resolution_note text,
  CHECK ((request_id IS NULL) <> (refund_id IS NULL)),
  CHECK ((status='open' AND resolved_at IS NULL AND resolved_by IS NULL AND resolution_source IS NULL) OR
         (status='resolved' AND resolved_at IS NOT NULL AND resolution_source IS NOT NULL AND
          (resolution_source='provider_reconciled' OR resolved_by IS NOT NULL)))
);
CREATE INDEX refund_review_cases_open_idx ON billing.refund_review_cases(due_at,id)
  WHERE status='open';

CREATE OR REPLACE FUNCTION billing.open_refund_request_review() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
  IF NEW.status='review_required' AND OLD.status IS DISTINCT FROM NEW.status THEN
    INSERT INTO billing.refund_review_cases(request_id,owner_user_id)
    VALUES(NEW.id,NEW.approved_by)
    ON CONFLICT(request_id) DO NOTHING;
  ELSIF NEW.status='succeeded' AND OLD.status IS DISTINCT FROM NEW.status THEN
    UPDATE billing.refund_review_cases SET status='resolved',resolved_at=now(),
      resolution_source='provider_reconciled',resolution_note='Provider settlement reconciled'
      WHERE request_id=NEW.id AND status='open';
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER refund_request_needs_review AFTER UPDATE OF status ON billing.refund_requests
FOR EACH ROW EXECUTE FUNCTION billing.open_refund_request_review();

CREATE OR REPLACE FUNCTION billing.open_external_refund_review() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
  IF NEW.reconciliation_status='review_required' AND NEW.request_id IS NULL THEN
    INSERT INTO billing.refund_review_cases(refund_id)
    VALUES(NEW.id)
    ON CONFLICT(refund_id) DO NOTHING;
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER external_refund_needs_review
AFTER INSERT OR UPDATE OF reconciliation_status,request_id ON billing.refunds
FOR EACH ROW EXECUTE FUNCTION billing.open_external_refund_review();

-- Operators can monitor this aggregate without exposing customers or tickets.
CREATE VIEW billing.refund_review_alert_counts AS
SELECT count(*) FILTER (WHERE status='open') AS open_cases,
       count(*) FILTER (WHERE status='open' AND due_at<now()) AS overdue_cases,
       count(*) FILTER (WHERE status='open' AND owner_user_id IS NULL) AS unassigned_cases
FROM billing.refund_review_cases;
