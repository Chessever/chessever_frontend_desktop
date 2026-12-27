-- OPERATOR ONLY, after ACCOUNT_ERASURE.md steps 1-3. Queues what was missed
-- before every provider was covered. Sends nothing itself. It ends in ROLLBACK:
-- run it as it is, compare the counts, and only then change the last line.
BEGIN;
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

-- 1. Deleted before the queue existed: every provider.
WITH missed AS (
  SELECT g.user_id FROM gone g
  WHERE NOT EXISTS (SELECT 1 FROM private.account_cleanup_jobs j WHERE j.user_id = g.user_id)
    AND NOT EXISTS (SELECT 1 FROM private.account_erasure_receipts r WHERE r.user_id = g.user_id)
), queued AS (
  INSERT INTO private.account_cleanup_jobs(user_id, kind)
  SELECT m.user_id, k FROM missed m,
    unnest(ARRAY['revenuecat','onesignal','gamebase','ga4','appsflyer','amplitude']) k
  RETURNING user_id
)
SELECT 'deleted before the queue' AS step, count(DISTINCT user_id) AS accounts, count(*) AS jobs FROM queued;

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
SELECT 'Amplitude for queued accounts' AS step, count(*) AS accounts FROM queued;
SELECT 'RevenueCat not looked up yet (repeat step 2 later)' AS step, count(*) AS accounts
FROM private.account_cleanup_jobs WHERE kind = 'revenuecat' AND dry_run_at IS NULL AND submitted_at IS NULL;

-- 3. Mailing list. Somebody who signed up again with the same address stays.
CREATE TEMP TABLE forget ON COMMIT DROP AS
SELECT DISTINCT c.id, c.email, c.marketing_opt_in AND NOT c.suppressed AS mailed
FROM gone g JOIN admin_portal.email_contacts c ON c.email = ANY (g.emails)
WHERE NOT EXISTS (SELECT 1 FROM auth.users u WHERE lower(u.email) = c.email);
SELECT 'mailing list' AS step, count(*) AS contacts, count(*) FILTER (WHERE mailed) AS still_mailed FROM forget;
SELECT count(private.forget_email_contact(email)) AS taken_off FROM forget;

DELETE FROM day_alerts.blitz_default b WHERE NOT EXISTS (SELECT 1 FROM auth.users u WHERE u.id = b.user_id);

ROLLBACK;
