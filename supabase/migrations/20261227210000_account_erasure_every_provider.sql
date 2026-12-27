-- Account erasure at every provider: RevenueCat, Google Analytics, AppsFlyer,
-- Amplitude. Order of rollout and the backlog plan:
-- ../deployment/ACCOUNT_ERASURE.md. Undo: ../deployment/account_erasure_undo.sql.
-- Applying this deletes nothing at these four: they start 'paused'.
BEGIN;
SET LOCAL lock_timeout = '3s';

ALTER TABLE private.account_cleanup_jobs DROP CONSTRAINT account_cleanup_jobs_kind_check;
ALTER TABLE private.account_cleanup_jobs ADD CONSTRAINT account_cleanup_jobs_kind_check
  CHECK (kind IN ('storage', 'revenuecat', 'onesignal', 'gamebase', 'ga4', 'appsflyer', 'amplitude'));
ALTER TABLE private.account_cleanup_jobs
  ADD COLUMN submitted_at timestamptz,      -- the provider accepted the request
  ADD COLUMN provider_ref text CHECK (length(provider_ref) <= 2000),
  ADD COLUMN dry_run boolean NOT NULL DEFAULT true, -- set by each claim
  ADD COLUMN dry_run_at timestamptz,
  ADD COLUMN dry_run_result text CHECK (length(dry_run_result) <= 100);

-- paused: never claimed. dry_run: looked up once, nothing deleted. live: deletes.
-- remaining: how many more jobs may be tried live. The four new providers cannot
-- go live without it, and AppsFlyer not at all yet: a phone that stays in use
-- carries the same AppsFlyer id under its next account, and we only recognise
-- that account if it bought something.
CREATE TABLE private.account_erasure_providers (
  kind text PRIMARY KEY,
  mode text NOT NULL CHECK (mode IN ('paused', 'dry_run', 'live')),
  per_run integer NOT NULL CHECK (per_run BETWEEN 1 AND 10),
  remaining integer CHECK (remaining >= 0),
  live_since timestamptz,
  CONSTRAINT live_needs_a_number CHECK (
    mode <> 'live' OR kind IN ('storage', 'onesignal', 'gamebase') OR remaining IS NOT NULL),
  CONSTRAINT appsflyer_only_looks CHECK (kind <> 'appsflyer' OR mode <> 'live')
);
-- One run a minute, ten jobs a run: the per_run values add up to ten.
INSERT INTO private.account_erasure_providers(kind, mode, per_run) VALUES
  ('storage', 'live', 2), ('onesignal', 'live', 2), ('gamebase', 'live', 2),
  ('revenuecat', 'paused', 1), ('ga4', 'paused', 1),
  ('appsflyer', 'paused', 1), ('amplitude', 'paused', 1);

CREATE FUNCTION private.one_provider_at_a_time() RETURNS trigger
LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp AS $$
BEGIN
  IF (SELECT count(*) FROM changed) > 1 THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'Change one provider at a time';
  END IF;
  RETURN NULL;
END;
$$;
CREATE TRIGGER one_provider_at_a_time AFTER UPDATE ON private.account_erasure_providers
  REFERENCING NEW TABLE AS changed FOR EACH STATEMENT EXECUTE FUNCTION private.one_provider_at_a_time();

-- The switch: select private.set_account_erasure('amplitude', 'live', 5);
CREATE FUNCTION private.set_account_erasure(p_kind text, p_mode text, p_remaining integer DEFAULT NULL)
RETURNS private.account_erasure_providers LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
DECLARE result private.account_erasure_providers;
BEGIN
  UPDATE private.account_erasure_providers SET mode = p_mode,
    remaining = CASE WHEN p_mode = 'live' THEN p_remaining END,
    live_since = CASE WHEN p_mode = 'live' THEN clock_timestamp() END
  WHERE kind = p_kind RETURNING * INTO result;
  IF result.kind IS NULL THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'Unknown provider';
  END IF;
  RETURN result;
END;
$$;

-- The proof per request. Finished jobs used to disappear without a trace.
-- erased: the provider confirmed. accepted: it took the request and offers no
-- way to confirm. not_found: it holds nothing under this id. no_identifier: we
-- know no id it could search by, so nothing was asked.
CREATE TABLE private.account_erasure_receipts (
  job_id uuid PRIMARY KEY,
  user_id uuid NOT NULL,
  kind text NOT NULL,
  outcome text NOT NULL CHECK (outcome IN ('erased', 'accepted', 'not_found', 'no_identifier')),
  provider_ref text,
  requested_at timestamptz NOT NULL,
  submitted_at timestamptz,
  completed_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  requeued_at timestamptz
);
CREATE INDEX account_erasure_receipts_user ON private.account_erasure_receipts(user_id);

ALTER TABLE private.account_erasure_providers ENABLE ROW LEVEL SECURITY;
ALTER TABLE private.account_erasure_receipts ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON private.account_erasure_providers, private.account_erasure_receipts
  FROM PUBLIC, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.account_claim_cleanup_jobs(p_user_id uuid DEFAULT NULL, p_limit integer DEFAULT 10)
RETURNS SETOF private.account_cleanup_jobs
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
DECLARE
  provider record;
  room integer := greatest(1, least(coalesce(p_limit, 10), 100));
  claimed private.account_cleanup_jobs;
  fresh integer;
BEGIN
  -- Locking the provider rows keeps `remaining` exact with two workers.
  FOR provider IN
    SELECT * FROM private.account_erasure_providers WHERE mode <> 'paused' ORDER BY kind FOR UPDATE
  LOOP
    EXIT WHEN room <= 0;
    fresh := 0;
    FOR claimed IN
      WITH due AS (
        SELECT j.id FROM private.account_cleanup_jobs j
        WHERE j.kind = provider.kind
          AND (p_user_id IS NULL OR j.user_id = p_user_id)
          AND j.next_attempt_at <= clock_timestamp()
          AND (j.lease_until IS NULL OR j.lease_until <= clock_timestamp())
          AND (j.submitted_at IS NOT NULL -- only asks how far the provider is
            OR (provider.mode = 'live' AND coalesce(provider.remaining, 1) > 0)
            OR (provider.mode = 'dry_run' AND j.dry_run_at IS NULL))
          -- RevenueCat holds the AppsFlyer id. Read it there before that
          -- customer is deleted, and before deciding that no id exists.
          AND (j.kind <> 'appsflyer' OR NOT EXISTS (
            SELECT 1 FROM private.account_cleanup_jobs r
            WHERE r.user_id = j.user_id AND r.kind = 'revenuecat'
              AND NOT coalesce((r.payload->>'identities_checked')::boolean, false)))
        -- Known people first, so a run of "not found" at the start means a wrong key.
        ORDER BY coalesce(j.dry_run_result, '') = 'not_found', j.next_attempt_at, j.id
        LIMIT least(room,
          CASE WHEN p_user_id IS NULL THEN provider.per_run ELSE 100 END,
          CASE WHEN provider.mode = 'live' AND provider.remaining > 0 THEN provider.remaining ELSE 100 END)
        FOR UPDATE SKIP LOCKED
      )
      UPDATE private.account_cleanup_jobs j SET
        lease_until = clock_timestamp() + interval '2 minutes', lease_token = gen_random_uuid(),
        attempts = j.attempts + 1, dry_run = (provider.mode <> 'live')
      FROM due WHERE j.id = due.id RETURNING j.*
    LOOP
      room := room - 1;
      IF claimed.submitted_at IS NULL THEN fresh := fresh + 1; END IF;
      RETURN NEXT claimed;
    END LOOP;
    IF provider.mode = 'live' AND provider.remaining IS NOT NULL AND fresh > 0 THEN
      UPDATE private.account_erasure_providers SET remaining = greatest(0, remaining - fresh)
        WHERE kind = provider.kind;
    END IF;
  END LOOP;
END;
$$;

CREATE OR REPLACE FUNCTION public.account_finish_cleanup_job(
  p_id uuid, p_lease_token uuid, p_success boolean, p_error_code text
) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
BEGIN
  IF p_success THEN
    PERFORM public.account_complete_cleanup_job(p_id, p_lease_token, 'accepted', NULL);
  ELSE
    UPDATE private.account_cleanup_jobs SET lease_token = NULL, lease_until = NULL,
      next_attempt_at = clock_timestamp() + make_interval(secs => least(86400,
        30 * power(2::numeric, least(attempts, 12)))::integer),
      last_error_code = CASE WHEN p_error_code IN
        ('configuration_missing','provider_unavailable','rate_limited','invalid_payload','integration_required','request_failed',
         'account_active','shared_with_active_account','subscription_running','lifetime_purchase','entitlement_active',
         'wrong_project','waiting_for_provider','not_confirmed')
        THEN p_error_code ELSE 'request_failed' END
    WHERE id = p_id AND lease_token = p_lease_token AND lease_until > clock_timestamp();
  END IF;
END;
$$;

-- Removes the job and writes its receipt in one step.
CREATE FUNCTION public.account_complete_cleanup_job(
  p_id uuid, p_lease_token uuid, p_outcome text, p_provider_ref text
) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
DECLARE done_kind text;
BEGIN
  WITH done AS (
    DELETE FROM private.account_cleanup_jobs
    WHERE id = p_id AND lease_token = p_lease_token AND lease_until > clock_timestamp()
    RETURNING *
  )
  INSERT INTO private.account_erasure_receipts
    (job_id, user_id, kind, outcome, provider_ref, requested_at, submitted_at)
  SELECT id, user_id, kind, p_outcome, left(coalesce(p_provider_ref, provider_ref), 2000), created_at, submitted_at
  FROM done RETURNING kind INTO done_kind;
  -- Five answers since going live and nobody known: more likely a wrong key
  -- than five strangers. Stop, and let somebody look.
  IF p_outcome = 'not_found' AND done_kind IN ('revenuecat', 'amplitude') THEN
    UPDATE private.account_erasure_providers p SET mode = 'paused'
    WHERE p.kind = done_kind AND p.mode = 'live'
      AND (SELECT count(*) FROM private.account_erasure_receipts r
        WHERE r.kind = p.kind AND r.completed_at >= p.live_since) >= 5
      AND NOT EXISTS (SELECT 1 FROM private.account_erasure_receipts r
        WHERE r.kind = p.kind AND r.completed_at >= p.live_since AND r.outcome <> 'not_found')
      AND NOT EXISTS (SELECT 1 FROM private.account_cleanup_jobs j
        WHERE j.kind = p.kind AND j.submitted_at >= p.live_since);
  END IF;
END;
$$;

-- "Not found" is not final: puts those people back in the queue.
CREATE FUNCTION private.requeue_not_found(p_kind text)
RETURNS integer LANGUAGE sql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
  WITH again AS (
    UPDATE private.account_erasure_receipts r SET requeued_at = clock_timestamp()
    WHERE r.kind = p_kind AND r.outcome IN ('not_found', 'no_identifier') AND r.requeued_at IS NULL
      AND NOT EXISTS (SELECT 1 FROM auth.users u WHERE u.id = r.user_id)
    RETURNING r.user_id, r.kind
  ), queued AS (
    INSERT INTO private.account_cleanup_jobs(user_id, kind)
    SELECT DISTINCT a.user_id, a.kind FROM again a
    WHERE NOT EXISTS (SELECT 1 FROM private.account_cleanup_jobs j WHERE j.user_id = a.user_id AND j.kind = a.kind)
    RETURNING 1
  )
  SELECT count(*)::integer FROM queued;
$$;

-- The provider has the request; look again later instead of asking twice.
CREATE FUNCTION public.account_submit_cleanup_job(
  p_id uuid, p_lease_token uuid, p_provider_ref text, p_check_after_seconds integer
) RETURNS void LANGUAGE sql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
  UPDATE private.account_cleanup_jobs SET lease_token = NULL, lease_until = NULL,
    submitted_at = coalesce(submitted_at, clock_timestamp()),
    provider_ref = coalesce(left(p_provider_ref, 2000), provider_ref), attempts = 0, last_error_code = NULL,
    next_attempt_at = clock_timestamp() + make_interval(secs => greatest(60, least(p_check_after_seconds, 604800)))
  WHERE id = p_id AND lease_token = p_lease_token AND lease_until > clock_timestamp();
$$;

CREATE FUNCTION public.account_dry_run_cleanup_job(p_id uuid, p_lease_token uuid, p_result text)
RETURNS void LANGUAGE sql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
  UPDATE private.account_cleanup_jobs SET lease_token = NULL, lease_until = NULL,
    dry_run_at = clock_timestamp(), dry_run_result = left(p_result, 100), attempts = 0,
    last_error_code = NULL, next_attempt_at = clock_timestamp()
  WHERE id = p_id AND lease_token = p_lease_token AND lease_until > clock_timestamp();
$$;

-- Hands the AppsFlyer ids read at RevenueCat to the same person's AppsFlyer job.
CREATE FUNCTION public.account_note_identities(p_id uuid, p_lease_token uuid, p_identities jsonb)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
DECLARE owner_id uuid;
BEGIN
  UPDATE private.account_cleanup_jobs SET payload = payload || '{"identities_checked":true}'::jsonb
    WHERE id = p_id AND lease_token = p_lease_token AND lease_until > clock_timestamp() AND kind = 'revenuecat'
    RETURNING user_id INTO owner_id;
  IF owner_id IS NULL THEN RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'Stale lease'; END IF;
  UPDATE private.account_cleanup_jobs SET payload = jsonb_set(payload, '{identities}', (
      SELECT coalesce(jsonb_agg(DISTINCT i), '[]'::jsonb)
      FROM jsonb_array_elements(coalesce(payload->'identities', '[]'::jsonb) || coalesce(p_identities, '[]'::jsonb)) i))
    WHERE user_id = owner_id AND kind = 'appsflyer' AND submitted_at IS NULL;
END;
$$;

-- Which of these ids belong to somebody who still has an account? Answers for
-- account ids, RevenueCat ids and AppsFlyer (device) ids alike.
CREATE FUNCTION public.account_erasure_conflicts(p_user_id uuid, p_ids text[])
RETURNS text[] LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
  SELECT coalesce(array_agg(DISTINCT x), '{}') FROM unnest(p_ids) x
  WHERE CASE WHEN x ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
      THEN EXISTS (SELECT 1 FROM auth.users u WHERE u.id = x::uuid) ELSE false END
    OR EXISTS (SELECT 1 FROM public.subscriptions s JOIN auth.users u ON u.id = s.user_id
      WHERE s.rc_original_app_user_id = x)
    OR EXISTS (SELECT 1 FROM public.payment_analytics_outbox o JOIN auth.users u ON u.id = o.user_id
      WHERE o.appsflyer_id = x AND o.user_id <> p_user_id);
$$;

-- Counts only, no ids: what waits where, why, and since when.
CREATE FUNCTION public.account_erasure_overview()
RETURNS TABLE(kind text, mode text, state text, detail text, jobs bigint, oldest timestamptz)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
  SELECT j.kind, p.mode, CASE WHEN j.submitted_at IS NULL THEN 'waiting' ELSE 'at_provider' END,
    coalesce(j.last_error_code, j.dry_run_result, 'not_tried'), count(*), min(j.created_at)
  FROM private.account_cleanup_jobs j LEFT JOIN private.account_erasure_providers p USING (kind)
  GROUP BY 1, 2, 3, 4
  UNION ALL
  SELECT r.kind, p.mode, 'finished', r.outcome, count(*), min(r.completed_at)
  FROM private.account_erasure_receipts r LEFT JOIN private.account_erasure_providers p USING (kind)
  GROUP BY 1, 2, 3, 4
  ORDER BY 1, 3, 4;
$$;

CREATE OR REPLACE FUNCTION private.before_account_deleted()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
DECLARE object_row record;
BEGIN
  -- Any insert failure aborts the entire DELETE, including every cascade.
  INSERT INTO private.apple_revoke_jobs(user_id, apple_sub, client_id, encrypted_tokens, key_id)
    SELECT user_id, apple_sub, client_id, encrypted_tokens, key_id
    FROM private.apple_tokens WHERE user_id = OLD.id;

  -- Storage metadata must NEVER be SQL-deleted: only the Storage API removes bytes.
  FOR object_row IN
    SELECT bucket_id, name FROM storage.objects
    WHERE owner_id = OLD.id::text OR owner = OLD.id
      OR (bucket_id = 'profile-avatars' AND split_part(name, '/', 1) = OLD.id::text)
  LOOP
    INSERT INTO private.account_cleanup_jobs(user_id, kind, payload)
    VALUES (OLD.id, 'storage', jsonb_build_object('bucket_id', object_row.bucket_id, 'path', object_row.name));
  END LOOP;

  -- Stable UUID is the account identifier in these SDK integrations. Do not
  -- enqueue shared/aliased rc_original_app_user_id belonging to another account.
  INSERT INTO private.account_cleanup_jobs(user_id, kind) VALUES
    (OLD.id, 'revenuecat'), (OLD.id, 'onesignal'), (OLD.id, 'gamebase'), (OLD.id, 'amplitude');
  -- Google Analytics only ever gets the id of somebody who signed in.
  IF OLD.is_anonymous IS NOT TRUE THEN
    INSERT INTO private.account_cleanup_jobs(user_id, kind) VALUES (OLD.id, 'ga4');
  END IF;
  INSERT INTO private.account_cleanup_jobs(user_id, kind, payload)
    SELECT OLD.id, 'appsflyer', jsonb_build_object('identities', coalesce(
      jsonb_agg(DISTINCT jsonb_build_object('appsflyer_id', appsflyer_id, 'app_id', app_id))
      FILTER (WHERE appsflyer_id IS NOT NULL), '[]'::jsonb))
    FROM public.payment_analytics_outbox WHERE user_id = OLD.id;

  -- Owned by another repo: without this table people must still get through.
  IF to_regclass('day_alerts.blitz_default') IS NOT NULL THEN
    EXECUTE 'DELETE FROM day_alerts.blitz_default WHERE user_id = $1' USING OLD.id;
  END IF;

  DELETE FROM public.app_feedback WHERE user_id = OLD.id;
  DELETE FROM public.notification_user_windows WHERE user_id = OLD.id;
  DELETE FROM public.user_notification_sends WHERE user_id = OLD.id;
  -- Analytics delivery is not a statutory payment ledger. Stop further sending.
  DELETE FROM public.payment_analytics_outbox WHERE user_id = OLD.id;
  -- Catalog/key-only audit found accounting corrections, commission and Stripe
  -- invoice facts in this JSON. Preserve those; remove observed profile copies.
  UPDATE public.affiliate_conversions SET referred_user_id = NULL,
    purchase_metadata = (purchase_metadata - ARRAY['attribution','email','display_name','user_id','supabase_user_id'])
      #- '{product,supabase_user_id}' #- '{subscription_metadata,supabase_user_id}'
    WHERE referred_user_id = OLD.id;
  UPDATE public.affiliate_discount_codes SET created_by = NULL WHERE created_by = OLD.id::text;
  UPDATE public.affiliate_payouts SET uploaded_by = NULL WHERE uploaded_by = OLD.id::text;
  UPDATE public.broadcast_tournaments SET created_by = NULL WHERE created_by = OLD.id::text;

  -- Operational audit actor FKs already SET NULL, but their copied email does not.
  UPDATE broadcasting_private.event_delegation_events SET actor_email = NULL WHERE actor_id = OLD.id;
  UPDATE broadcasting_private.game_override_events SET actor_email = NULL WHERE actor_id = OLD.id;
  UPDATE broadcasting_private.tour_approval_events SET actor_email = NULL WHERE actor_id = OLD.id;
  DELETE FROM broadcasting_private.video_stream_events WHERE actor_id = OLD.id;
  UPDATE broadcasting_private.event_writer_preparations SET prepared_by_email = NULL WHERE prepared_by = OLD.id;
  UPDATE broadcasting_private.event_writer_transitions SET requested_by_email = NULL WHERE requested_by = OLD.id;

  -- Old refresh-token rows need not have a session_id, so do not rely only on
  -- the session cascade. No still-valid JWT may authorize a second deletion:
  -- the public wrapper additionally requires a live auth.users row.
  DELETE FROM auth.refresh_tokens WHERE user_id = OLD.id::text;
  RETURN OLD;
END;
$$;

REVOKE ALL ON FUNCTION private.before_account_deleted(), private.one_provider_at_a_time(),
  private.set_account_erasure(text,text,integer), private.requeue_not_found(text)
  FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION
  public.account_complete_cleanup_job(uuid,uuid,text,text), public.account_submit_cleanup_job(uuid,uuid,text,integer),
  public.account_dry_run_cleanup_job(uuid,uuid,text), public.account_note_identities(uuid,uuid,jsonb),
  public.account_erasure_conflicts(uuid,text[]), public.account_erasure_overview() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION
  public.account_complete_cleanup_job(uuid,uuid,text,text), public.account_submit_cleanup_job(uuid,uuid,text,integer),
  public.account_dry_run_cleanup_job(uuid,uuid,text), public.account_note_identities(uuid,uuid,jsonb),
  public.account_erasure_conflicts(uuid,text[]), public.account_erasure_overview() TO service_role;
NOTIFY pgrst, 'reload schema';
COMMIT;
