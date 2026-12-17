-- Run against a disposable local database with the mobile reward migration.
begin;
do $test$
declare
  viewer uuid := gen_random_uuid();
  other uuid := gen_random_uuid();
  capability text := repeat('a',43);
  h text := encode(extensions.digest(capability,'sha256'),'hex');
  first_id uuid;
  next_id uuid;
  first_expiry timestamptz;
  ms bigint := (extract(epoch from now())*1000)::bigint;
begin
  insert into auth.users(id) values (viewer),(other);
  assert not has_function_privilege('authenticated','public.rewarded_web_confirm(uuid,text,text,bigint)','EXECUTE');
  assert not has_function_privilege('anon','public.rewarded_web_confirm(uuid,text,text,bigint)','EXECUTE');
  assert has_function_privilege('service_role','public.rewarded_web_confirm(uuid,text,text,bigint)','EXECUTE');
  perform set_config('request.jwt.claim.sub',viewer::text,true);
  first_id:=public.rewarded_prepare(viewer,h,'web:23411604155');
  assert public.rewarded_activate(first_id,viewer,h)->>'status'='pending';
  assert not public.rewarded_premium_access(capability);
  assert not public.rewarded_web_confirm(first_id,'tx','23411162831',ms);
  assert not public.rewarded_web_confirm(first_id,'tx','23411604155',ms-700000);
  assert public.rewarded_web_confirm(first_id,'tx','23411604155',ms);
  assert public.rewarded_premium_access(capability);
  assert not public.rewarded_premium_access(repeat('b',43));
  perform set_config('request.jwt.claim.sub',other::text,true);
  assert not public.rewarded_premium_access(capability);
  perform set_config('request.jwt.claim.sub',viewer::text,true);
  first_expiry:=(public.rewarded_activate(first_id,viewer,h)->>'expires_at')::timestamptz;
  assert first_expiry=now()+interval '10 minutes';
  assert not public.rewarded_web_confirm(first_id,'newtx','23411604155',ms);
  next_id:=public.rewarded_prepare(other,h,'web:23411162831');
  assert not public.rewarded_web_confirm(next_id,'tx','23411162831',ms);
  assert public.rewarded_web_confirm(next_id,'mixedtx','23411162831',ms);
  update rewarded_private.attempts set expires_at=now() where id=first_id;
  assert public.rewarded_web_confirm(first_id,'tx','23411604155',ms);
  assert not public.rewarded_premium_access(capability);
  assert public.rewarded_activate(first_id,viewer,h)->>'status'='expired';
end;
$test$;
rollback;
