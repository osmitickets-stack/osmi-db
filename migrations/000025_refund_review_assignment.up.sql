-- A5.1.22: record every individual claim or authorized reassignment of an
-- external financial exception. The existing case remains the source of truth.
CREATE TABLE billing.refund_review_assignments (
  id bigserial PRIMARY KEY,
  case_id bigint NOT NULL REFERENCES billing.refund_review_cases(id),
  previous_owner_id bigint REFERENCES auth.users(id),
  assigned_owner_id bigint NOT NULL REFERENCES auth.users(id),
  assigned_by bigint NOT NULL REFERENCES auth.users(id),
  assigned_at timestamptz NOT NULL DEFAULT now(),
  reason text NOT NULL CHECK (length(reason) BETWEEN 10 AND 500)
);
CREATE INDEX refund_review_assignments_case_idx
  ON billing.refund_review_assignments(case_id,assigned_at,id);
