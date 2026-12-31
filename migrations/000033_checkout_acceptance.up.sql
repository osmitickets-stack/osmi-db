BEGIN;

CREATE TABLE billing.checkout_policy_versions (
    version text PRIMARY KEY CHECK (version ~ '^[a-z0-9][a-z0-9-]{0,62}$'),
    terms_sha256 bytea NOT NULL CHECK (octet_length(terms_sha256) = 32),
    privacy_notice_sha256 bytea NOT NULL CHECK (octet_length(privacy_notice_sha256) = 32),
    published_at timestamptz NOT NULL,
    retired_at timestamptz CHECK (retired_at >= published_at)
);

CREATE UNIQUE INDEX checkout_one_unretired_policy
    ON billing.checkout_policy_versions ((true)) WHERE retired_at IS NULL;

CREATE FUNCTION billing.prevent_checkout_policy_rewrite()
RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF (NEW.version, NEW.terms_sha256, NEW.privacy_notice_sha256, NEW.published_at)
        IS DISTINCT FROM
        (OLD.version, OLD.terms_sha256, OLD.privacy_notice_sha256, OLD.published_at)
        OR (OLD.retired_at IS NOT NULL AND NEW.retired_at IS DISTINCT FROM OLD.retired_at) THEN
        RAISE EXCEPTION 'published checkout policy cannot be rewritten';
    END IF;
    RETURN NEW;
END;
$$;

CREATE TRIGGER checkout_policy_immutable
    BEFORE UPDATE ON billing.checkout_policy_versions
    FOR EACH ROW EXECUTE FUNCTION billing.prevent_checkout_policy_rewrite();

CREATE TABLE billing.checkout_acceptances (
    order_id bigint PRIMARY KEY REFERENCES billing.orders(id) ON DELETE RESTRICT,
    policy_version text NOT NULL REFERENCES billing.checkout_policy_versions(version) ON DELETE RESTRICT,
    accepted_at timestamptz NOT NULL DEFAULT statement_timestamp(),
    buyer_kind text NOT NULL CHECK (buyer_kind IN ('account', 'guest'))
);

COMMIT;
