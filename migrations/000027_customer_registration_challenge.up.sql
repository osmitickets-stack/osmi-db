-- Pending public registrations never create a login before mailbox ownership
-- is proved. Only the password hash and challenge hash are stored.
CREATE TABLE auth.customer_registration_challenges (
  email global.email_address PRIMARY KEY,
  full_name varchar(255) NOT NULL,
  password_hash text NOT NULL,
  challenge_hash bytea NOT NULL CHECK (octet_length(challenge_hash)=32),
  attempt_id uuid NOT NULL UNIQUE,
  provider_message_id text,
  delivery_status text NOT NULL DEFAULT 'pending'
    CHECK (delivery_status IN ('pending','accepted','acceptance_unknown')),
  expires_at timestamptz NOT NULL,
  attempts smallint NOT NULL DEFAULT 0 CHECK (attempts BETWEEN 0 AND 5),
  window_started_at timestamptz NOT NULL DEFAULT now(),
  window_count smallint NOT NULL DEFAULT 0 CHECK (window_count BETWEEN 0 AND 3),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX customer_registration_expiry_idx
  ON auth.customer_registration_challenges(expires_at);

-- This audit survives consumption of the code so a late SES feedback event
-- still has a known origin. It stores a recipient hash, never the code.
CREATE TABLE auth.customer_registration_send_attempts (
  id uuid PRIMARY KEY,
  recipient_sha256 char(64) NOT NULL,
  provider_message_id text,
  status text NOT NULL DEFAULT 'pending'
    CHECK (status IN ('pending','accepted','acceptance_unknown','delayed','delivered','bounced','complained','rejected')),
  created_at timestamptz NOT NULL DEFAULT now(),
  last_event_at timestamptz
);
