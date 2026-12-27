-- OPERATOR ONLY, after 20261227200000_deleted_accounts_leave_mailing_list.sql.
-- Takes people off the mailing list whose account was deleted earlier. Touches
-- nothing but admin_portal.email_contacts and calls no provider. It ends in
-- ROLLBACK: run it as it is, compare the counts, then change the last line.
-- Safe to repeat.
BEGIN;
SET LOCAL lock_timeout = '3s';
SET LOCAL statement_timeout = '30s';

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
SELECT c.id, c.email, c.marketing_opt_in AND NOT c.suppressed AS mailed,
  -- Joined the list after the account ended: a new decision, not a leftover.
  -- The OneSignal import only copied old addresses; its dates are import dates.
  (c.created_at > g.ended OR c.consent_at > g.ended OR c.email_choice_at > g.ended)
    AND c.consent_source NOT LIKE 'OneSignal export%' AS joined_later
FROM gone g JOIN admin_portal.email_contacts c ON c.email = g.email
WHERE NOT EXISTS (SELECT 1 FROM auth.users u WHERE lower(u.email) = g.email);

SELECT 'contacts without an account' AS step, count(*) AS contacts,
  count(*) FILTER (WHERE mailed) AS still_mailed,
  count(*) FILTER (WHERE joined_later) AS left_alone_joined_later,
  count(*) FILTER (WHERE NOT mailed) AS said_no_before
FROM forget;
SELECT 'taken off the list' AS step, coalesce(sum(private.forget_email_contact(email)), 0) AS contacts
FROM forget WHERE NOT coalesce(joined_later, false);

ROLLBACK;
