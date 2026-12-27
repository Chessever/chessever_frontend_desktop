-- Takes back 20261227210000_account_erasure_every_provider.sql. First delete the
-- keys of the four providers, then deploy the worker from before the change,
-- then run this. Waiting jobs, their answers and all receipts stay.
BEGIN;
SET LOCAL lock_timeout = '3s';
-- If the newer worker is still running, it must read every job as a dry run.
UPDATE private.account_cleanup_jobs SET dry_run = true;

CREATE OR REPLACE FUNCTION public.account_claim_cleanup_jobs(p_user_id uuid DEFAULT NULL, p_limit integer DEFAULT 10)
RETURNS SETOF private.account_cleanup_jobs
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
BEGIN
  RETURN QUERY
  WITH due AS (
    SELECT j.id FROM private.account_cleanup_jobs j
    WHERE (p_user_id IS NULL OR j.user_id = p_user_id)
      AND j.next_attempt_at <= clock_timestamp()
      AND (j.lease_until IS NULL OR j.lease_until <= clock_timestamp())
    ORDER BY j.next_attempt_at, j.id
    LIMIT greatest(1, least(coalesce(p_limit, 10), 100))
    FOR UPDATE SKIP LOCKED
  )
  UPDATE private.account_cleanup_jobs j SET
    lease_until = clock_timestamp() + interval '2 minutes', lease_token = gen_random_uuid(),
    attempts = j.attempts + 1
  FROM due WHERE j.id = due.id RETURNING j.*;
END;
$$;

CREATE OR REPLACE FUNCTION public.account_finish_cleanup_job(
  p_id uuid, p_lease_token uuid, p_success boolean, p_error_code text
) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
BEGIN
  IF p_success THEN
    DELETE FROM private.account_cleanup_jobs
    WHERE id = p_id AND lease_token = p_lease_token AND lease_until > clock_timestamp();
  ELSE
    UPDATE private.account_cleanup_jobs SET lease_token = NULL, lease_until = NULL,
      next_attempt_at = clock_timestamp() + make_interval(secs => least(86400,
        30 * power(2::numeric, least(attempts, 12)))::integer),
      last_error_code = CASE WHEN p_error_code IN
        ('configuration_missing','provider_unavailable','rate_limited','invalid_payload','integration_required','request_failed')
        THEN p_error_code ELSE 'request_failed' END
    WHERE id = p_id AND lease_token = p_lease_token AND lease_until > clock_timestamp();
  END IF;
END;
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
    (OLD.id, 'revenuecat'), (OLD.id, 'onesignal'), (OLD.id, 'gamebase'), (OLD.id, 'ga4');
  INSERT INTO private.account_cleanup_jobs(user_id, kind, payload)
    SELECT OLD.id, 'appsflyer', jsonb_build_object('identities', coalesce(
      jsonb_agg(DISTINCT jsonb_build_object('appsflyer_id', appsflyer_id, 'app_id', app_id))
      FILTER (WHERE appsflyer_id IS NOT NULL), '[]'::jsonb))
    FROM public.payment_analytics_outbox WHERE user_id = OLD.id;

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

DROP FUNCTION public.account_complete_cleanup_job(uuid,uuid,text,text);
DROP FUNCTION public.account_submit_cleanup_job(uuid,uuid,text,integer);
DROP FUNCTION public.account_dry_run_cleanup_job(uuid,uuid,text);
DROP FUNCTION public.account_note_identities(uuid,uuid,jsonb);
DROP FUNCTION public.account_erasure_conflicts(uuid,text[]);
DROP FUNCTION public.account_erasure_overview();
DROP FUNCTION private.requeue_not_found(text);
DROP FUNCTION private.set_account_erasure(text,text,integer);
DROP TABLE private.account_erasure_providers;
DROP FUNCTION private.one_provider_at_a_time();
NOTIFY pgrst, 'reload schema';
COMMIT;
