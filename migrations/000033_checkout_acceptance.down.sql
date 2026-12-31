BEGIN;

LOCK TABLE billing.checkout_policy_versions, billing.checkout_acceptances IN ACCESS EXCLUSIVE MODE;

DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM billing.checkout_acceptances)
       OR EXISTS (SELECT 1 FROM billing.checkout_policy_versions) THEN
        RAISE EXCEPTION 'checkout policy versions or acceptance evidence exist';
    END IF;
END;
$$;

DROP TABLE billing.checkout_acceptances;
DROP TABLE billing.checkout_policy_versions;
DROP FUNCTION billing.prevent_checkout_policy_rewrite();

COMMIT;
