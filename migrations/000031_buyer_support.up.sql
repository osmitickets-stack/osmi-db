BEGIN;

CREATE TABLE auth.buyer_support_staff (
  user_id bigint PRIMARY KEY REFERENCES auth.users(id),
  can_approve boolean NOT NULL DEFAULT false,
  active boolean NOT NULL DEFAULT true
);

CREATE TABLE billing.buyer_support_cases (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  receipt_hash bytea NOT NULL UNIQUE CHECK (octet_length(receipt_hash)=32),
  reason text NOT NULL CHECK (reason IN ('wrong_email','mailbox_lost','not_received')),
  order_hint uuid,
  purchase_day date,
  amount_hint_minor bigint CHECK (amount_hint_minor BETWEEN 1 AND 999999999999999),
  event_soon_reported boolean NOT NULL DEFAULT false,
  state text NOT NULL DEFAULT 'received' CHECK (state IN (
    'received','in_review','needs_verification','second_review','approved','access_issued','unverified','revoked')),
  owner_id bigint REFERENCES auth.users(id),
  first_reviewer bigint REFERENCES auth.users(id),
  second_reviewer bigint REFERENCES auth.users(id),
  order_id bigint REFERENCES billing.orders(id),
  payment_id bigint REFERENCES billing.payments(id),
  evidence_ref uuid,
  relation text CHECK (relation IN ('payer','authorized_recipient')),
  outcome text CHECK (outcome IN ('insufficient','contradictory','ineligible','authorization_revoked')),
  opened_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  receipt_expires_at timestamptz NOT NULL DEFAULT now()+interval '14 days',
  approved_until timestamptz,
  contact_verified_at timestamptz,
  escalated_at timestamptz,
  CHECK (second_reviewer IS NULL OR (first_reviewer IS NOT NULL AND first_reviewer<>second_reviewer))
);
CREATE INDEX buyer_support_queue_idx ON billing.buyer_support_cases(state,opened_at,id);

CREATE TABLE billing.buyer_support_tickets (
  case_id uuid NOT NULL REFERENCES billing.buyer_support_cases(id),
  ticket_id bigint NOT NULL REFERENCES ticketing.tickets(id),
  PRIMARY KEY(case_id,ticket_id)
);

CREATE TABLE billing.buyer_support_audit (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  case_id uuid NOT NULL REFERENCES billing.buyer_support_cases(id),
  actor_id bigint REFERENCES auth.users(id),
  assigned_to bigint REFERENCES auth.users(id),
  action text NOT NULL CHECK (action IN ('received','assigned','needs_verification','recommended',
    'approved','unverified','contact_requested','contact_verified','access_issued','revoked','scheduled','escalated')),
  reason text NOT NULL CHECK (reason IN ('intake','claimed','verification_required',
    'independent_evidence','confirmed','insufficient','contradictory','ineligible',
    'control_of_mailbox','limited_session','authorization_revoked','institutional_call','event_proximity','delegated')),
  meeting_at timestamptz,
  evidence_categories text[] NOT NULL DEFAULT '{}',
  occurred_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX buyer_support_audit_case_idx ON billing.buyer_support_audit(case_id,id);

-- The approved institutional link is coordination data. It is dropped after
-- the meeting window and is never copied to the audit log.
CREATE TABLE billing.buyer_support_meetings (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  case_id uuid NOT NULL REFERENCES billing.buyer_support_cases(id),
  stage smallint NOT NULL CHECK (stage IN (1,2)),
  reviewer_id bigint NOT NULL REFERENCES auth.users(id),
  starts_at timestamptz NOT NULL,
  ends_at timestamptz NOT NULL CHECK (ends_at>starts_at),
  join_url text,
  UNIQUE(case_id,stage)
);
CREATE INDEX buyer_support_meeting_expiry_idx ON billing.buyer_support_meetings(ends_at) WHERE join_url IS NOT NULL;

ALTER TABLE billing.guest_purchase_challenges ADD COLUMN purpose text NOT NULL DEFAULT 'guest_purchase'
  CHECK (purpose IN ('guest_purchase','buyer_support'));

-- Only the delivery process needs this address. Remove it when verified or
-- expired. The durable case stores neither the address nor the code.
CREATE TABLE billing.buyer_support_contact (
  case_id uuid PRIMARY KEY REFERENCES billing.buyer_support_cases(id),
  challenge_key bytea NOT NULL UNIQUE REFERENCES billing.guest_purchase_challenges(mailbox_key) ON DELETE CASCADE,
  recipient text NOT NULL CHECK (length(recipient) BETWEEN 3 AND 254)
);

-- This distinct mailbox key and explicit ticket allowlist prevent old
-- A5.4 readers from accepting the access even during binary rollback.
CREATE TABLE billing.buyer_support_sessions (
  token_hash bytea PRIMARY KEY REFERENCES billing.guest_purchase_sessions(token_hash) ON DELETE CASCADE,
  case_id uuid NOT NULL UNIQUE REFERENCES billing.buyer_support_cases(id)
);

COMMIT;
