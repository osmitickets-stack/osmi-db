BEGIN;

ALTER TABLE billing.buyer_support_tickets
  DROP CONSTRAINT buyer_support_tickets_qr_alias_key,
  DROP COLUMN qr_source_sha256,
  DROP COLUMN qr_alias;

COMMIT;
