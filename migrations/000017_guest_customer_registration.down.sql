-- Refuse rollback if new guest and registered profiles now share an email.
-- Never delete or merge a buyer's historical records to make a down migration pass.
BEGIN;
DO $$
BEGIN
    IF EXISTS (
        SELECT 1 FROM crm.customers GROUP BY lower(email::text) HAVING count(*) > 1
    ) THEN
        RAISE EXCEPTION 'Cannot restore customers_email_key while duplicate guest/registered emails exist';
    END IF;
END
$$;
ALTER TABLE crm.customers ADD CONSTRAINT customers_email_key UNIQUE (email);
DROP INDEX crm.customers_registered_email_key;
DROP INDEX auth.users_email_ci_key;
COMMIT;
