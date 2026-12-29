BEGIN;

-- An exceptional recovery gets its own signed scanner alias. Its source
-- fingerprint binds the alias to the exact original credential approved for
-- this case. Neither the original QR nor the access state of the ticket changes.
ALTER TABLE billing.buyer_support_tickets
  ADD COLUMN qr_alias uuid NOT NULL DEFAULT gen_random_uuid(),
  ADD COLUMN qr_source_sha256 bytea
    CHECK (qr_source_sha256 IS NULL OR octet_length(qr_source_sha256)=32),
  ADD CONSTRAINT buyer_support_tickets_qr_alias_key UNIQUE (qr_alias);

COMMIT;
