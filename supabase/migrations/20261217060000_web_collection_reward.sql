-- Depends on 20261001044952_rewarded_premium_sessions in the primary project.
-- Only the Edge Function may attest to a Google-signed ad. The attempt is
-- opaque to Google. The viewer and secret hash come from rewarded_prepare.
begin;
create or replace function public.rewarded_web_confirm(
  p_attempt uuid, p_transaction text, p_unit text, p_event_ms bigint
) returns boolean language plpgsql security invoker set search_path = '' as $$
declare
  a rewarded_private.attempts;
  event_time timestamptz := to_timestamp(p_event_ms / 1000.0);
begin
  if p_unit is null or p_unit not in ('23411604155','23411162831')
    or p_transaction is null or length(p_transaction) > 256 or p_transaction !~ '^[a-zA-Z0-9_-]+$'
    or event_time is null then return false; end if;
  select * into a from rewarded_private.attempts where id=p_attempt for update;
  if not found or a.ad_unit <> ('web:' || p_unit) then return false; end if;
  if a.transaction_id is not null then
    return a.transaction_id = p_transaction;
  end if;
  if a.created_at < now() - interval '15 minutes'
    or event_time < a.created_at - interval '30 seconds'
    or event_time > now() + interval '1 minute'
    or event_time < now() - interval '10 minutes' then return false; end if;
  -- Set expiry together with verification. Delayed activation or a duplicate
  -- delivery can never start another ten-minute window.
  update rewarded_private.attempts set transaction_id=p_transaction,
    verified_at=now(), expires_at=now() + interval '10 minutes'
    where id=a.id;
  return true;
exception when unique_violation then
  return false;
end;
$$;
revoke all on function public.rewarded_web_confirm(uuid,text,text,bigint)
  from public, anon, authenticated;
grant execute on function public.rewarded_web_confirm(uuid,text,text,bigint) to service_role;
commit;
