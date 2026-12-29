\set ON_ERROR_STOP on
BEGIN TRANSACTION ISOLATION LEVEL REPEATABLE READ READ ONLY;

WITH accounts AS (
    SELECT u.id, lower(u.email::text) AS email_key, u.is_active,
           u.email_verified, u.role_id, r.name AS stored_role,
           CASE WHEN u.is_superuser IS TRUE THEN 'admin'
                WHEN u.is_staff IS TRUE THEN 'staff'
                ELSE 'customer' END AS effective_role
    FROM auth.users u LEFT JOIN auth.roles r ON r.id = u.role_id
), profiles AS (
    SELECT c.user_id, lower(c.email::text) AS email_key, c.is_active
    FROM crm.customers c
)
SELECT json_build_object(
    'accounts', (SELECT count(*) FROM accounts),
    'active_customers_without_profile', (SELECT count(*) FROM accounts a
        WHERE a.is_active IS TRUE AND a.effective_role = 'customer'
          AND NOT EXISTS (SELECT 1 FROM profiles p WHERE p.user_id = a.id AND p.is_active IS TRUE)),
    'linked_profile_email_mismatches', (SELECT count(*) FROM profiles p JOIN accounts a ON a.id = p.user_id
        WHERE p.email_key IS DISTINCT FROM a.email_key),
    'accounts_with_multiple_profiles', (SELECT count(*) FROM (
        SELECT user_id FROM profiles WHERE user_id IS NOT NULL GROUP BY user_id HAVING count(*) > 1
    ) duplicates),
    'case_insensitive_account_email_collisions', (SELECT count(*) FROM (
        SELECT email_key FROM accounts GROUP BY email_key HAVING count(*) > 1
    ) duplicates),
    'case_insensitive_registered_profile_email_collisions', (SELECT count(*) FROM (
        SELECT email_key FROM profiles WHERE user_id IS NOT NULL GROUP BY email_key HAVING count(*) > 1
    ) duplicates),
    'guest_profiles_sharing_account_email', (SELECT count(*) FROM profiles p
        WHERE p.user_id IS NULL AND EXISTS (SELECT 1 FROM accounts a WHERE a.email_key = p.email_key)),
    'active_customers_email_unverified', (SELECT count(*) FROM accounts
        WHERE is_active IS TRUE AND effective_role = 'customer' AND email_verified IS NOT TRUE),
    'accounts_with_stored_role_different_from_flags', (SELECT count(*) FROM accounts
        WHERE role_id IS NOT NULL AND stored_role IS DISTINCT FROM effective_role),
    'effective_customer_accounts', (SELECT count(*) FROM accounts WHERE effective_role = 'customer'),
    'effective_staff_accounts', (SELECT count(*) FROM accounts WHERE effective_role = 'staff'),
    'effective_admin_accounts', (SELECT count(*) FROM accounts WHERE effective_role = 'admin')
);

ROLLBACK;
