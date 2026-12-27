#!/usr/bin/env python3
"""Start an isolated Unix-socket PostgreSQL, never connect to a configured DB."""
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import time

ROOT = Path(__file__).resolve().parents[1]


def concurrency_checks(psql, env):
    def sql(statement):
        return subprocess.run([*psql, '-Atq', '-c', statement], env=env,
                              check=True, text=True, capture_output=True).stdout.strip()

    def concurrent(statement, label, during):
        child = subprocess.Popen([*psql, '-Atq', '-c',
                                  f"SET application_name='{label}'; {statement}"],
                                 env=env, text=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        try:
            # Observe a real acquired transaction/row lock before racing the other
            # connection. There is no remote DB or arbitrary timing assumption.
            for _ in range(100):
                if sql(f"SELECT EXISTS(SELECT FROM pg_stat_activity WHERE application_name='{label}' AND wait_event='PgSleep')") == 't':
                    break
                if child.poll() is not None:
                    raise AssertionError('locking connection ended before observation')
                time.sleep(0.01)
            else:
                raise AssertionError('locking transaction did not become ready')
            during()
            _, error = child.communicate(timeout=10)
            if child.returncode:
                raise AssertionError(error)
        finally:
            if child.poll() is None:
                child.kill()
                child.communicate()

    first = '00000000-0000-4000-8000-000000000011'
    second = '00000000-0000-4000-8000-000000000012'
    for identifier in (first, second):
        sql(f"INSERT INTO auth.users(id) VALUES ('{identifier}'); "
            f"INSERT INTO auth.identities(user_id,provider,provider_id) VALUES ('{identifier}','apple','concurrent-{identifier}');")

    concurrent(f"BEGIN; SELECT public.apple_store_tokens('{first}','concurrent-{first}','test-client','synthetic-cipher','test-v1'); "
               "SELECT pg_sleep(0.5); COMMIT;", 'token_capture_test',
               lambda: sql(f"SET request.jwt.claim.sub='{first}'; SELECT public.delete_user_account();"))
    assert sql(f"SELECT count(*) FROM private.apple_revoke_jobs WHERE user_id='{first}'") == '1'
    assert sql(f"SELECT count(*) FROM auth.users WHERE id='{first}'") == '0'

    def late_capture():
        result = subprocess.run([*psql, '-Atq', '-c',
                                 f"SELECT public.apple_store_tokens('{second}','concurrent-{second}','test-client','synthetic-late','test-v1');"],
                                env=env, text=True, capture_output=True)
        assert result.returncode != 0 and 'Account no longer exists' in result.stderr

    concurrent(f"BEGIN; SELECT id FROM auth.users WHERE id='{second}' FOR UPDATE; "
               f"SELECT pg_sleep(0.5); DELETE FROM auth.users WHERE id='{second}'; COMMIT;",
               'identity_delete_test', late_capture)
    assert sql(f"SELECT count(*) FROM private.apple_tokens WHERE user_id='{second}'") == '0'

    # The second worker must skip the first worker's locked job and claim the
    # other one immediately, rather than block or claim the same ciphertext.
    sql(f"INSERT INTO private.apple_revoke_jobs(user_id,apple_sub,client_id,encrypted_tokens,key_id) "
        f"VALUES ('{first}','test-sub','test-client','synthetic-two','test-v1');")
    claimed = []
    concurrent(f"BEGIN; SELECT id FROM public.apple_claim_revoke_jobs('{first}',1); SELECT pg_sleep(0.5); COMMIT;",
               'worker_claim_test',
               lambda: claimed.append(sql(f"SELECT count(*) FROM public.apple_claim_revoke_jobs('{first}',1)")))
    assert claimed == ['1']
    assert sql(f"SELECT sum(attempts) FROM private.apple_revoke_jobs WHERE user_id='{first}'") == '2'
    print('Three real concurrent PostgreSQL race checks passed.')


def mailing_list_backlog_checks(psql, env):
    def sql(statement):
        return subprocess.run([*psql, '-Atq', '-c', statement], env=env,
                              check=True, text=True, capture_output=True).stdout.strip()

    script = (ROOT / 'deployment/mailing_list_backlog.sql').read_text().rstrip()
    assert script.endswith('ROLLBACK;')

    def backlog(final, expected):
        text = script.removesuffix('ROLLBACK;') + final
        values = 'SELECT 22 AS deleted_accounts_we_can_prove, 18 AS taken_off, 4 AS said_no_before, 0 AS joined_later'
        assert text.count(values) == 1
        numbers = zip(expected, ('deleted_accounts_we_can_prove', 'taken_off', 'said_no_before', 'joined_later'))
        text = text.replace(values, 'SELECT ' + ', '.join(f'{n} AS {name}' for n, name in numbers))
        return subprocess.run([*psql, '-Atq', '-f', '-'], input=text, env=env, text=True, capture_output=True)

    # name: account still there?, contact source, days after the account ended, news, weekly, later answer
    people = {
        'live': (True, 'ChessEver signup', -5, True, 'NULL', False),
        'again': (True, 'ChessEver signup', -5, True, 'NULL', False),
        'left': (False, 'ChessEver signup', -5, True, 'NULL', False),
        'weekly': (False, 'ChessEver signup', -5, False, 'true', False),
        'imported': (False, 'OneSignal export 1', 5, True, 'NULL', False),
        'answered': (False, 'OneSignal export 2', 5, True, 'true', True),
        'newsletter': (False, 'ChessEver gift subscription', 5, True, 'NULL', False),
        'said-no': (False, 'ChessEver signup', -5, False, 'NULL', False),
    }
    for name, (alive, source, days, news, weekly, answered) in people.items():
        sql(f"INSERT INTO auth.audit_log_entries VALUES (json_build_object('actor_id',gen_random_uuid(),"
            f"'actor_username','{name}@x.invalid'), now()-interval '30 days');"
            f"INSERT INTO admin_portal.email_contacts(email,name,marketing_opt_in,consent_source,created_at,email_weekly,email_choice_at) "
            f"VALUES ('{name}@x.invalid','n',{news},'{source}',now()-interval '30 days'+interval '{days} days',{weekly},"
            f"{'now()' if answered else 'NULL'});"
            + (f"INSERT INTO auth.users(id,email) VALUES (gen_random_uuid(),'{name}@x.invalid');" if alive else ''))
    untouched = "SELECT count(*) FROM admin_portal.email_contacts WHERE suppressed"
    wrong = backlog('COMMIT;', (22, 18, 4, 0))
    assert wrong.returncode != 0 and '"taken_off": 3' in wrong.stderr and sql(untouched) == '0'
    assert backlog('ROLLBACK;', (6, 3, 1, 2)).stdout.strip() == '6|3|1|2' and sql(untouched) == '0'
    assert backlog('COMMIT;', (6, 3, 1, 2)).stdout.strip() == '6|3|1|2'
    assert sql("SELECT string_agg(split_part(email,'@',1), ',' ORDER BY email) FROM admin_portal.email_contacts "
               "WHERE NOT suppressed") == 'again,answered,live,newsletter,said-no'
    assert backlog('ROLLBACK;', (3, 0, 1, 2)).stdout.strip() == '3|0|1|2'

    # A mail being sent holds the row: the deletion goes through, the person is found later.
    sql("INSERT INTO auth.users(id,email) VALUES ('00000000-0000-4000-8000-0000000000d1','busy@x.invalid');"
        "INSERT INTO admin_portal.email_contacts(email,name,marketing_opt_in,consent_source) VALUES ('busy@x.invalid','n',true,'test')")
    holder = subprocess.Popen([*psql, '-Atq', '-c', "SET application_name='sending'; BEGIN; "
                               "SELECT 1 FROM admin_portal.email_contacts WHERE email='busy@x.invalid' FOR UPDATE; "
                               "SELECT pg_sleep(20)"], env=env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    try:
        for _ in range(200):
            if sql("SELECT EXISTS(SELECT FROM pg_stat_activity WHERE application_name='sending' AND wait_event='PgSleep')") == 't':
                break
            time.sleep(0.01)
        else:
            raise AssertionError('sending transaction did not start')
        started = time.monotonic()
        sql("DELETE FROM auth.users WHERE id='00000000-0000-4000-8000-0000000000d1'")
        assert time.monotonic() - started < 5
    finally:
        holder.kill()
        holder.communicate()
    assert sql("SELECT count(*) FROM auth.users WHERE email='busy@x.invalid'") == '0'
    print('Mailing list backlog checks passed.')


def erasure_backlog_checks(psql, env):
    def sql(statement):
        return subprocess.run([*psql, '-Atq', '-c', statement], env=env,
                              check=True, text=True, capture_output=True).stdout.strip()

    script = (ROOT / 'deployment/account_erasure_backlog.sql').read_text().rstrip()
    assert script.endswith('ROLLBACK;')

    def backlog(final):
        return subprocess.run([*psql, '-Atq', '-f', '-'], input=script.removesuffix('ROLLBACK;') + final, env=env,
                              check=True, text=True, capture_output=True).stdout.strip().split('\n')

    sql('TRUNCATE auth.audit_log_entries, private.account_cleanup_jobs, private.account_erasure_receipts')
    ids = {name: f'00000000-0000-4000-8000-0000000000{end}' for name, end in
           {'live': 'b1', 'missed': 'b2', 'guest': 'b3', 'queued': 'b4', 'bulk': 'b5', 'payer': 'b6'}.items()}
    for name, email in {'live': 'l@x.invalid', 'missed': 'm@x.invalid', 'guest': '', 'queued': 'q@x.invalid',
                        'payer': 'p@x.invalid'}.items():
        sql(f"INSERT INTO auth.audit_log_entries(payload) VALUES (json_build_object('actor_id','{ids[name]}','actor_username','{email}'))")
    sql(f"INSERT INTO auth.users(id) VALUES ('{ids['live']}'); "
        f"INSERT INTO public.subscriptions VALUES ('{ids['live']}','{ids['payer']}'); "
        f"INSERT INTO private.account_cleanup_jobs(user_id,kind) VALUES ('{ids['queued']}','revenuecat'),('{ids['queued']}','ga4'); "
        f"INSERT INTO private.account_cleanup_jobs(user_id,kind,created_at) SELECT '{ids['bulk']}',k,'2026-11-07 00:17:30+00' "
        "FROM unnest(ARRAY['revenuecat','ga4']) k;")
    expected = ['deleted before the queue|2|10|4', 'Amplitude for queued accounts|1|1|0',
                'RevenueCat not looked up yet (repeat step 2 later)|4|0|0', 'guests closed at Google Analytics|1|0|0']
    assert backlog('ROLLBACK;') == expected
    assert sql('SELECT count(*) FROM private.account_cleanup_jobs') == '4'
    assert backlog('COMMIT;') == expected
    assert sql(f"SELECT count(*) FROM private.account_cleanup_jobs WHERE user_id IN ('{ids['live']}','{ids['payer']}')") == '0'
    again = backlog('COMMIT;')
    assert [line.split('|')[1] for line in again] == ['0', '0', '4', '0']
    print('Erasure backlog checks passed.')


def undo_checks(psql, env):
    left = lambda statement: subprocess.run([*psql, '-Atq', '-c', statement], env=env, check=True, text=True,
                                            capture_output=True).stdout.strip()
    waiting = left('SELECT count(*) FROM private.account_cleanup_jobs')
    subprocess.run([*psql, '-q', '-f', str(ROOT / 'deployment/account_erasure_undo.sql')], env=env,
                   check=True, text=True, capture_output=True)
    assert left('SELECT count(*) FROM private.account_cleanup_jobs WHERE dry_run') == waiting
    assert left("INSERT INTO auth.users(id) VALUES ('00000000-0000-4000-8000-0000000000c1'); "
                "DELETE FROM auth.users WHERE id='00000000-0000-4000-8000-0000000000c1'; "
                "SELECT count(*) FROM public.account_claim_cleanup_jobs('00000000-0000-4000-8000-0000000000c1',10)") == '5'
    subprocess.run([*psql, '-q', '-f', str(ROOT / 'deployment/mailing_list_undo.sql')], env=env,
                   check=True, text=True, capture_output=True)
    left = subprocess.run([*psql, '-Atq', '-c', "DELETE FROM auth.users WHERE email='live@x.invalid'; "
                           "SELECT count(*) FROM admin_portal.email_contacts WHERE email='live@x.invalid' AND marketing_opt_in"],
                          env=env, check=True, text=True, capture_output=True).stdout.strip()
    assert left == '1'
    print('Undo check passed.')


def main():
    binaries = {name: shutil.which(name) for name in ('initdb', 'pg_ctl', 'psql')}
    if not all(binaries.values()):
        raise SystemExit('Local PostgreSQL initdb, pg_ctl and psql are required.')
    # Do not inherit a remote PGHOST, service definition or credential.
    env = {k: v for k, v in os.environ.items() if not k.startswith('PG')}
    with tempfile.TemporaryDirectory(prefix='account-deletion-tests-') as temp:
        directory = Path(temp)
        data = directory / 'data'
        run = lambda args, **kwargs: subprocess.run(args, env=env, check=True, text=True, **kwargs)
        run([binaries['initdb'], '-D', str(data), '--auth=trust', '--no-locale'], capture_output=True)
        started = False
        try:
            run([binaries['pg_ctl'], '-D', str(data), '-l', str(directory / 'server.log'), '-o',
                 f"-F -k {temp} -c listen_addresses=''", '-w', 'start'], capture_output=True)
            started = True
            psql = [binaries['psql'], '-X', '-h', temp, '-d', 'postgres', '-v', 'ON_ERROR_STOP=1']
            for script in (ROOT / 'tests/account_deletion_fixture.sql',
                           ROOT / 'migrations/20261029113000_account_deletion_cleanup.sql',
                           ROOT / 'migrations/20261227200000_deleted_accounts_leave_mailing_list.sql',
                           ROOT / 'migrations/20261227210000_account_erasure_every_provider.sql',
                           ROOT / 'tests/account_deletion_test.sql'):
                result = run([*psql, '-q', '-f', str(script)], capture_output=True)
                if script.name.endswith('_test.sql'):
                    print('Account deletion SQL regression checks passed.')
            concurrency_checks(psql, env)
            mailing_list_backlog_checks(psql, env)
            erasure_backlog_checks(psql, env)
            undo_checks(psql, env)
        except subprocess.CalledProcessError as error:
            print(error.stdout or '')
            print(error.stderr or '')
            raise SystemExit(error.returncode)
        finally:
            if started:
                run([binaries['pg_ctl'], '-D', str(data), '-m', 'immediate', '-w', 'stop'], capture_output=True)


if __name__ == '__main__':
    main()
