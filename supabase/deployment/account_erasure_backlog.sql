-- OPERATOR ONLY, after ACCOUNT_ERASURE.md steps 1-3. Queues what was missed
-- before every provider was covered. It ends in ROLLBACK: run it as it is and
-- compare the counts. CHANGING THE LAST LINE TO COMMIT STARTS REAL DELETIONS at
-- OneSignal and Gamebase for step 1, two a minute each: those two are live. The
-- other four follow their switch. The mailing list has its own script.
BEGIN;
SET LOCAL lock_timeout = '3s';
SET LOCAL statement_timeout = '30s';

-- Accounts that once signed in and no longer exist. An account that exists is
-- never in this list; the worker checks that again before each request.
CREATE TEMP TABLE gone ON COMMIT DROP AS
SELECT a.uid::uuid AS user_id, a.emails
FROM (
  SELECT payload->>'actor_id' AS uid,
    array_agg(DISTINCT lower(btrim(payload->>'actor_username')))
      FILTER (WHERE payload->>'actor_username' LIKE '%@%') AS emails
  FROM auth.audit_log_entries
  WHERE payload->>'actor_id' ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
    AND payload->>'actor_id' <> '00000000-0000-0000-0000-000000000000'
  GROUP BY 1
) a
WHERE NOT EXISTS (SELECT 1 FROM auth.users u WHERE u.id = a.uid::uuid)
  AND NOT EXISTS (SELECT 1 FROM public.subscriptions s WHERE s.rc_original_app_user_id = a.uid);

-- Some tools show only the last result, so every step reports in here.
CREATE TEMP TABLE report(step text, accounts bigint, jobs bigint, real_deletions_from_now_on bigint) ON COMMIT DROP;

-- 1. Deleted before the queue existed. Guests are left out at Google Analytics,
-- which never got their id, and at Amplitude until step 2.
WITH missed AS (
  SELECT g.user_id, g.emails IS NOT NULL AS signed_in FROM gone g
  WHERE NOT EXISTS (SELECT 1 FROM private.account_cleanup_jobs j WHERE j.user_id = g.user_id)
    AND NOT EXISTS (SELECT 1 FROM private.account_erasure_receipts r WHERE r.user_id = g.user_id)
), queued AS (
  INSERT INTO private.account_cleanup_jobs(user_id, kind)
  SELECT m.user_id, k FROM missed m,
    unnest(ARRAY['revenuecat','onesignal','gamebase','appsflyer','ga4','amplitude']) k
  WHERE m.signed_in OR k NOT IN ('ga4', 'amplitude')
  RETURNING user_id, kind
)
INSERT INTO report SELECT 'deleted before the queue', count(DISTINCT user_id), count(*),
  count(*) FILTER (WHERE kind IN ('onesignal','gamebase')) FROM queued;

-- 2. Queued before Amplitude was covered. Amplitude mails its admins for each
-- request and only the phone app uses it, so guests who never opened the phone
-- app are left out: RevenueCat, also phone only, does not know them.
WITH queued AS (
  INSERT INTO private.account_cleanup_jobs(user_id, kind)
  SELECT r.user_id, 'amplitude' FROM private.account_cleanup_jobs r
  WHERE r.kind = 'revenuecat'
    AND (coalesce(r.dry_run_result, 'not_found') <> 'not_found'
      OR EXISTS (SELECT 1 FROM gone g WHERE g.user_id = r.user_id AND g.emails IS NOT NULL))
    AND NOT EXISTS (SELECT 1 FROM private.account_cleanup_jobs j WHERE j.user_id = r.user_id AND j.kind = 'amplitude')
    AND NOT EXISTS (SELECT 1 FROM private.account_erasure_receipts x WHERE x.user_id = r.user_id AND x.kind = 'amplitude')
  RETURNING user_id
)
INSERT INTO report SELECT 'Amplitude for queued accounts', count(*), count(*), 0 FROM queued;
INSERT INTO report SELECT 'RevenueCat not looked up yet (repeat step 2 later)', count(*), 0, 0
FROM private.account_cleanup_jobs WHERE kind = 'revenuecat' AND dry_run_at IS NULL AND submitted_at IS NULL;

-- 3. The guests removed together on November 7 have nothing at Google Analytics
-- under their id. Closed with a receipt that says so.
WITH closed AS (
  DELETE FROM private.account_cleanup_jobs j
  WHERE j.kind = 'ga4' AND j.submitted_at IS NULL
    AND j.created_at >= '2026-11-07 00:17:00+00' AND j.created_at < '2026-11-07 00:18:00+00'
    AND NOT EXISTS (SELECT 1 FROM gone g WHERE g.user_id = j.user_id AND g.emails IS NOT NULL)
  RETURNING *
), receipts AS (
  INSERT INTO private.account_erasure_receipts(job_id, user_id, kind, outcome, provider_ref, requested_at)
  SELECT id, user_id, kind, 'no_identifier', 'guest', created_at FROM closed RETURNING 1
)
INSERT INTO report SELECT 'guests closed at Google Analytics', count(*), 0, 0 FROM receipts;

DO $$ BEGIN
  IF to_regclass('day_alerts.blitz_default') IS NOT NULL THEN
    EXECUTE 'DELETE FROM day_alerts.blitz_default b WHERE NOT EXISTS (SELECT 1 FROM auth.users u WHERE u.id = b.user_id)';
  END IF;
END $$;

SELECT * FROM report;

ROLLBACK;
