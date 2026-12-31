"""Apply checked-in migrations to a disposable, networkless PG18/PostGIS container."""
import hashlib
import difflib
import json
from pathlib import Path
import re
import subprocess
import time
import uuid

ROOT = Path(__file__).resolve().parents[1]


def canonical_schema(text):
    # PG18 may deparse varchar-array-to-text-array casts element by element
    # after restore. Normalize only literal varchar arrays, retaining every
    # value/operator/constraint; no schema or CHECK definition is discarded.
    text = re.sub(r'^\\(?:un)?restrict .*$', '', text, flags=re.M)
    literal = r"'(?:[^']|'')*'::character varying"
    pattern = r"\(ARRAY\[(" + literal + r"(?:, " + literal + r")*)\]\)::text\[\]"
    return re.sub(pattern, lambda m: 'ARRAY[' + re.sub(literal, lambda v: '(' + v.group(0) + ')::text', m.group(1)) + ']', text)


def run(*args, data=None):
    result = subprocess.run(args, input=data, capture_output=True, text=True, encoding='utf-8', timeout=180)
    if result.returncode:
        raise RuntimeError(result.stderr[-3000:])
    return result.stdout


def main():
    files = sorted((ROOT / 'migrations').glob('*.up.sql'))
    versions = [int(p.name.split('_')[0]) for p in files]
    assert versions == list(range(1, 34)), 'Unexpected migration sequence'
    before = {p.name: hashlib.sha256(p.read_bytes()).hexdigest() for p in files}
    account_audit = (ROOT / 'scripts' / 'a5_2_audit_accounts.sql').read_text(encoding='utf-8')
    name = 'osmi-a5-migrations-' + uuid.uuid4().hex[:12]
    cid = run('docker', 'create', '--network', 'none', '--label', 'osmi.a5.isolated=migration-check',
              '--name', name, '-e', 'POSTGRES_HOST_AUTH_METHOD=trust', '-e', 'POSTGRES_USER=osmi',
              'postgis/postgis:18-3.6').strip()
    assert re.fullmatch('[a-f0-9]{64}', cid)

    def sql(db, statement):
        return run('docker', 'exec', '-i', cid, 'psql', '-X', '-v', 'ON_ERROR_STOP=1',
                   '-U', 'osmi', '-d', db, '-At', data=statement)

    def check_account_audit(db, expected):
        report = [line for line in sql(db, account_audit).splitlines() if line.startswith('{')]
        assert len(report) == 1 and 'synthetic-a5' not in report[0], 'Audit leaked fixture data'
        counts = json.loads(report[0])
        assert all(type(value) is int and value >= 0 for value in counts.values())
        for key, count in expected.items():
            assert counts[key] == count, f'Unexpected account audit count for {key}'

    def historical_rows(db):
        return sql(db, """
          SELECT
            (SELECT row_to_json(o) FROM billing.orders o WHERE o.customer_email='synthetic-a56@example.invalid'),
            (SELECT row_to_json(t) FROM ticketing.tickets t WHERE t.public_uuid='37ea21f2-2b73-4e0e-8871-368ee61d84b2'),
            (SELECT json_agg(json_build_array(u.public_uuid,u.role_id,u.is_staff,u.is_superuser) ORDER BY u.id)
               FROM auth.users u WHERE u.email='synthetic-a5@example.invalid');
        """).strip()

    try:
        run('docker', 'start', cid)
        for _ in range(45):
            result = subprocess.run(['docker', 'exec', cid, 'pg_isready', '-U', 'osmi'], capture_output=True)
            logs = subprocess.run(['docker', 'logs', cid], capture_output=True, text=True)
            if result.returncode == 0 and 'PostgreSQL init process complete' in logs.stdout + logs.stderr:
                break
            time.sleep(1)
        else:
            raise RuntimeError('Disposable database did not start')
        for db in ('a5_fresh', 'a5_upgrade'):
            sql('postgres', 'CREATE DATABASE ' + db)
            for path in files:
                if db == 'a5_upgrade' and int(path.name.split('_')[0]) == 17:
                    sql(db, "INSERT INTO auth.users(email,password_hash,full_name) VALUES('synthetic-a5@example.invalid','not-a-credential','Synthetic'); INSERT INTO crm.customers(full_name,email) VALUES('Synthetic guest','synthetic-a5@example.invalid');")
                    check_account_audit(db, {'active_customers_without_profile': 1, 'guest_profiles_sharing_account_email': 1})
                if db == 'a5_upgrade' and int(path.name.split('_')[0]) == 32:
                    sql(db, """
                      WITH organizer AS (
                        INSERT INTO ticketing.organizers(name,slug,contact_email)
                        VALUES ('A56 migration fixture','a56-migration-fixture','synthetic-a56@example.invalid') RETURNING id
                      ), event_record AS (
                        INSERT INTO ticketing.events(organizer_id,slug,name,starts_at,ends_at,status)
                        SELECT id,'a56-migration-event','A56 historical event',now(),now()+interval '2 hours','published' FROM organizer
                        RETURNING id
                      ), ticket_type AS (
                        INSERT INTO ticketing.ticket_types(event_id,name,base_price,currency,total_quantity)
                        SELECT id,'A56 historical general',25,'MXN',5 FROM event_record RETURNING event_id,id
                      ), legacy_order AS (
                        INSERT INTO billing.orders(customer_email,subtotal,total_amount,currency,status,payment_status)
                        VALUES ('synthetic-a56@example.invalid',25,25,'MXN','completed','paid') RETURNING id
                      )
                      INSERT INTO ticketing.tickets(public_uuid,event_id,ticket_type_id,order_id,code,secret_hash,qr_code_data,final_price,currency,status)
                      SELECT '37ea21f2-2b73-4e0e-8871-368ee61d84b2',t.event_id,t.id,o.id,'A56-LEGACY-FIXTURE','synthetic','local-legacy-qr-fixture',25,'MXN','sold'
                      FROM ticket_type t CROSS JOIN legacy_order o;
                    """)
                    legacy_before = historical_rows(db)
                    assert 'local-legacy-qr-fixture' in legacy_before and 'synthetic-a56@example.invalid' in legacy_before
                sql(db, path.read_text(encoding='utf-8-sig'))
                if db == 'a5_upgrade' and int(path.name.split('_')[0]) == 32:
                    assert historical_rows(db) == legacy_before, 'Migration modified historical purchase, QR or roles'
            assert sql(db, "SELECT to_regclass('auth.customer_registration_send_attempts') IS NOT NULL AND to_regclass('billing.refund_review_cases') IS NOT NULL").strip() == 't'
            assert sql(db, "SELECT count(*) FROM billing.checkout_acceptances").strip() == '0'
            assert sql(db, "SELECT to_regclass('billing.guest_purchase_sessions') IS NOT NULL AND to_regclass('billing.guest_recoverable_tickets') IS NOT NULL").strip() == 't'
        assert sql('a5_upgrade', "SELECT count(*) FROM auth.users WHERE email='synthetic-a5@example.invalid'").strip() == '1'
        assert sql('a5_upgrade', "SELECT count(*) FROM crm.customers WHERE email='synthetic-a5@example.invalid' AND user_id IS NULL").strip() == '1'
        check_account_audit('a5_fresh', {'accounts': 0, 'guest_profiles_sharing_account_email': 0})
        check_account_audit('a5_upgrade', {
            'accounts': 1, 'active_customers_without_profile': 1,
            'active_customers_email_unverified': 1, 'guest_profiles_sharing_account_email': 1,
            'case_insensitive_registered_profile_email_collisions': 0,
        })
        dumps = [run('docker', 'exec', cid, 'pg_dump', '-U', 'osmi', '-d', db, '--schema-only', '--no-owner', '--no-privileges') for db in ('a5_fresh','a5_upgrade')]
        normalized = [canonical_schema(s) for s in dumps]
        assert normalized[0] == normalized[1], 'Fresh and upgraded schemas differ'
        backup = run('docker', 'exec', cid, 'pg_dump', '-U', 'osmi', '-d', 'a5_upgrade', '--no-owner', '--no-privileges')
        backup_hash = hashlib.sha256(backup.encode('utf-8')).hexdigest()
        sql('postgres', 'CREATE DATABASE a5_restored')
        sql('a5_restored', backup)
        assert sql('a5_restored', "SELECT count(*) FROM auth.users WHERE email='synthetic-a5@example.invalid'").strip() == '1'
        assert sql('a5_restored', "SELECT count(*) FROM crm.customers WHERE email='synthetic-a5@example.invalid' AND user_id IS NULL").strip() == '1'
        restored = run('docker', 'exec', cid, 'pg_dump', '-U', 'osmi', '-d', 'a5_restored', '--schema-only', '--no-owner', '--no-privileges')
        restored_normalized = canonical_schema(restored)
        if restored_normalized != normalized[1]:
            print('\n'.join(list(difflib.unified_diff(normalized[1].splitlines(), restored_normalized.splitlines()))[:45]))
            raise AssertionError('Restored schema differs')
        assert historical_rows('a5_restored') == legacy_before, 'Restore lost historical purchase, QR or roles'
        down33 = ROOT / 'migrations' / '000033_checkout_acceptance.down.sql'
        sql('a5_restored', down33.read_text(encoding='utf-8-sig'))
        assert sql('a5_restored', "SELECT to_regclass('billing.checkout_acceptances') IS NULL").strip() == 't'
        down32 = ROOT / 'migrations' / '000032_buyer_support_qr_scope.down.sql'
        sql('a5_restored', down32.read_text(encoding='utf-8-sig'))
        assert sql('a5_restored', "SELECT count(*) FROM information_schema.columns WHERE table_schema='billing' AND table_name='buyer_support_tickets' AND column_name IN ('qr_alias','qr_source_sha256')").strip() == '0'
        assert historical_rows('a5_restored') == legacy_before, 'Rollback modified historical purchase, QR or roles'
        for migration in files[-2:]:
            sql('a5_restored', migration.read_text(encoding='utf-8-sig'))
        assert historical_rows('a5_restored') == legacy_before, 'Reapplying migrations changed historical rows'
        print('A56_MIGRATION_ROLLBACK=PASS|ORDERS_QR_ROLES_PRESERVED=PASS')

        sql('a5_restored', """
            INSERT INTO billing.checkout_policy_versions(version, terms_sha256, privacy_notice_sha256, published_at)
            VALUES ('synthetic-ci-v1', decode(repeat('01', 32), 'hex'), decode(repeat('02', 32), 'hex'), now());
            INSERT INTO billing.checkout_acceptances(order_id, policy_version, buyer_kind)
            SELECT id, 'synthetic-ci-v1', 'guest' FROM billing.orders
            WHERE customer_email = 'synthetic-a56@example.invalid';
        """)
        try:
            sql('a5_restored', down33.read_text(encoding='utf-8-sig'))
        except RuntimeError as error:
            assert 'checkout policy versions or acceptance evidence exist' in str(error), 'Unexpected rollback failure'
        else:
            raise AssertionError('Rollback removed checkout acceptance evidence')
        assert sql('a5_restored', """
            SELECT count(*) FROM billing.checkout_acceptances AS a
            JOIN billing.checkout_policy_versions AS p ON p.version = a.policy_version
            WHERE p.version = 'synthetic-ci-v1' AND a.buyer_kind = 'guest'
              AND encode(p.terms_sha256, 'hex') = repeat('01', 32)
              AND encode(p.privacy_notice_sha256, 'hex') = repeat('02', 32)
        """).strip() == '1', 'Checkout acceptance evidence was altered'
        print('A5_ACCEPTANCE_SCHEMA33=PASS|EMPTY_DOWN_UP=PASS|EVIDENCE_ROLLBACK_BLOCKED=PASS')
        assert before == {p.name: hashlib.sha256(p.read_bytes()).hexdigest() for p in files}
        print('A5_MIGRATIONS=PASS|FRESH=1_TO_33|UPGRADE=16_TO_33|SYNTHETIC_ROWS_PRESERVED=PASS|SCHEMAS_EQUAL=PASS')
        print('SYNTHETIC_BACKUP_RESTORE=PASS|SHA256=' + backup_hash)
        print('A5_2_ACCOUNT_AUDIT=PASS|PRE_17=PASS|UPGRADED=PASS|REDACTED=PASS')
    finally:
        label = run('docker', 'inspect', '-f', '{{index .Config.Labels "osmi.a5.isolated"}}', cid).strip()
        assert label == 'migration-check', 'Cleanup refused: unexpected container'
        run('docker', 'rm', '-f', '-v', cid)
        print('ISOLATED_CONTAINER_CLEANUP=PASS')


if __name__ == '__main__':
    main()
