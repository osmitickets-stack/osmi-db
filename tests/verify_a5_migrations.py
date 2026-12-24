"""Apply checked-in migrations to a disposable, networkless PG18/PostGIS container."""
import hashlib
from pathlib import Path
import re
import subprocess
import time
import uuid

ROOT = Path(__file__).resolve().parents[1]


def run(*args, data=None):
    result = subprocess.run(args, input=data, capture_output=True, text=True, encoding='utf-8', timeout=180)
    if result.returncode:
        raise RuntimeError(result.stderr[-3000:])
    return result.stdout


def main():
    files = sorted((ROOT / 'migrations').glob('*.up.sql'))
    versions = [int(p.name.split('_')[0]) for p in files]
    assert versions == list(range(1, 29)), 'Unexpected migration sequence'
    before = {p.name: hashlib.sha256(p.read_bytes()).hexdigest() for p in files}
    name = 'osmi-a5-migrations-' + uuid.uuid4().hex[:12]
    cid = run('docker', 'create', '--network', 'none', '--label', 'osmi.a5.isolated=migration-check',
              '--name', name, '-e', 'POSTGRES_HOST_AUTH_METHOD=trust', '-e', 'POSTGRES_USER=osmi',
              'postgis/postgis:18-3.6').strip()
    assert re.fullmatch('[a-f0-9]{64}', cid)

    def sql(db, statement):
        return run('docker', 'exec', '-i', cid, 'psql', '-X', '-v', 'ON_ERROR_STOP=1',
                   '-U', 'osmi', '-d', db, '-At', data=statement)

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
                sql(db, path.read_text(encoding='utf-8-sig'))
            assert sql(db, "SELECT to_regclass('auth.customer_registration_send_attempts') IS NOT NULL AND to_regclass('billing.refund_review_cases') IS NOT NULL").strip() == 't'
        assert sql('a5_upgrade', "SELECT count(*) FROM auth.users WHERE email='synthetic-a5@example.invalid'").strip() == '1'
        assert sql('a5_upgrade', "SELECT count(*) FROM crm.customers WHERE email='synthetic-a5@example.invalid' AND user_id IS NULL").strip() == '1'
        dumps = [run('docker', 'exec', cid, 'pg_dump', '-U', 'osmi', '-d', db, '--schema-only', '--no-owner', '--no-privileges') for db in ('a5_fresh','a5_upgrade')]
        normalized = [re.sub(r'^\\(?:un)?restrict .*$', '', s, flags=re.M) for s in dumps]
        assert normalized[0] == normalized[1], 'Fresh and upgraded schemas differ'
        assert before == {p.name: hashlib.sha256(p.read_bytes()).hexdigest() for p in files}
        print('A5_MIGRATIONS=PASS|FRESH=1_TO_28|UPGRADE=16_TO_28|SYNTHETIC_ROWS_PRESERVED=PASS|SCHEMAS_EQUAL=PASS')
    finally:
        label = run('docker', 'inspect', '-f', '{{index .Config.Labels "osmi.a5.isolated"}}', cid).strip()
        assert label == 'migration-check', 'Cleanup refused: unexpected container'
        run('docker', 'rm', '-f', '-v', cid)
        print('ISOLATED_CONTAINER_CLEANUP=PASS')


if __name__ == '__main__':
    main()
