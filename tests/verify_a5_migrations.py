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
    assert versions == list(range(1, 31)), 'Unexpected migration sequence'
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
                sql(db, path.read_text(encoding='utf-8-sig'))
            assert sql(db, "SELECT to_regclass('auth.customer_registration_send_attempts') IS NOT NULL AND to_regclass('billing.refund_review_cases') IS NOT NULL").strip() == 't'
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
        assert before == {p.name: hashlib.sha256(p.read_bytes()).hexdigest() for p in files}
        print('A5_MIGRATIONS=PASS|FRESH=1_TO_30|UPGRADE=16_TO_30|SYNTHETIC_ROWS_PRESERVED=PASS|SCHEMAS_EQUAL=PASS')
        print('SYNTHETIC_BACKUP_RESTORE=PASS|SHA256=' + backup_hash)
        print('A5_2_ACCOUNT_AUDIT=PASS|PRE_17=PASS|UPGRADED=PASS|REDACTED=PASS')
    finally:
        label = run('docker', 'inspect', '-f', '{{index .Config.Labels "osmi.a5.isolated"}}', cid).strip()
        assert label == 'migration-check', 'Cleanup refused: unexpected container'
        run('docker', 'rm', '-f', '-v', cid)
        print('ISOLATED_CONTAINER_CLEANUP=PASS')


if __name__ == '__main__':
    main()
