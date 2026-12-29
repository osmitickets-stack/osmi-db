-- Guest purchases remain attached only to their existing records. A later
-- public registration with the same email creates a distinct buyer profile;
-- email ownership alone never transfers orders or tickets.
-- The old constraint allowed only one customer row per email, even when its
-- user_id was NULL. Keep one profile per registered email and per user.
BEGIN;
-- Existing case variants must be reconciled before deployment; a failed
-- index creation rolls back the whole migration, including the constraint drop.
CREATE UNIQUE INDEX users_email_ci_key ON auth.users (lower(email::text));
ALTER TABLE crm.customers DROP CONSTRAINT customers_email_key;
CREATE UNIQUE INDEX customers_registered_email_key
    ON crm.customers (lower(email::text))
    WHERE user_id IS NOT NULL;
COMMIT;
