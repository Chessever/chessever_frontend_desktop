-- OPERATOR ONLY, after 20261227200000_deleted_accounts_leave_mailing_list.sql.
-- Takes people off the mailing list whose account was deleted earlier: the
-- deleted accounts we can prove, because the sign-in log knows them. Touches
-- nothing but admin_portal.email_contacts and calls no provider.
--
-- It ends in ROLLBACK and prints one line. Run it as it is, compare the line with
-- the numbers below, then change the last line to COMMIT. If the list no longer
-- matches these numbers it stops with the real ones and changes nothing.
--
-- REPEAT RUN: the trigger skips a person if the list is locked or broken, so a
-- deletion never fails because of it. Run this again before a mailing or once a
-- month, as it is. It has work to do when taken_off is above 0: it then stops and
-- names the real numbers. Look at them, enter them below, run it again, commit.
-- The database log has "mailing list not cleaned after an account deletion".
BEGIN;
SET LOCAL lock_timeout = '3s';
SET LOCAL statement_timeout = '30s';

CREATE TEMP TABLE expected ON COMMIT DROP AS
SELECT 22 AS deleted_accounts_we_can_prove, 18 AS taken_off, 4 AS said_no_before, 0 AS joined_later;

CREATE TEMP TABLE forget ON COMMIT DROP AS
WITH signed_in AS (
  SELECT payload->>'actor_id' AS uid, lower(btrim(payload->>'actor_username')) AS email, max(created_at) AS seen
  FROM auth.audit_log_entries WHERE payload->>'actor_username' LIKE '%@%' GROUP BY 1, 2
), queued AS (
  SELECT user_id::text AS uid, min(created_at) AS ended FROM private.account_cleanup_jobs GROUP BY 1
), gone AS (
  -- Without a queued job the last sign of life stands in for the end.
  SELECT s.email, max(coalesce(q.ended, s.seen)) AS ended
  FROM signed_in s LEFT JOIN queued q USING (uid)
  WHERE NOT EXISTS (SELECT 1 FROM auth.users u WHERE u.id::text = s.uid)
  GROUP BY 1
)
SELECT c.email,
  NOT c.suppressed AND (c.marketing_opt_in OR coalesce(c.email_weekly, false)) AS mailed,
  -- Joined or answered after the account ended: a new decision, not a leftover.
  -- The OneSignal import only copied old addresses, so its own dates say nothing;
  -- an answer the person gave later still counts.
  coalesce(c.email_choice_at > g.ended, false)
    OR (coalesce(c.created_at > g.ended OR c.consent_at > g.ended, false)
      AND c.consent_source NOT LIKE 'OneSignal export%') AS joined_later
FROM gone g JOIN admin_portal.email_contacts c ON c.email = g.email
WHERE NOT EXISTS (SELECT 1 FROM auth.users u WHERE lower(u.email) = g.email);

CREATE TEMP TABLE found ON COMMIT DROP AS
SELECT count(*)::integer AS deleted_accounts_we_can_prove,
  coalesce(sum(CASE WHEN joined_later THEN 0 ELSE private.forget_email_contact(email) END), 0)::integer AS taken_off,
  count(*) FILTER (WHERE NOT mailed)::integer AS said_no_before,
  count(*) FILTER (WHERE joined_later)::integer AS joined_later
FROM forget;

DO $$ BEGIN
  IF EXISTS (SELECT * FROM found EXCEPT SELECT * FROM expected) THEN
    RAISE EXCEPTION 'Nothing changed, the numbers differ. Found: %, expected: %',
      (SELECT to_jsonb(f) FROM found f), (SELECT to_jsonb(e) FROM expected e);
  END IF;
END $$;

-- The only result: some tools show nothing but the last one.
SELECT * FROM found;

ROLLBACK;
