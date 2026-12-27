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

-- Exercise referral awards too when the scratch DB has both migrations.
begin;
do $friends$
declare
  a uuid := gen_random_uuid();
  b uuid := gen_random_uuid();
  guest uuid := gen_random_uuid();
  other uuid := gen_random_uuid();
  expired uuid := gen_random_uuid();
  first_click uuid;
  last_click uuid;
  expired_click uuid;
begin
  if to_regprocedure('friend_rewards.settle()') is null then return; end if;
  assert not has_function_privilege('anon','public.friend_dashboard(text,integer)','execute');
  assert not has_function_privilege('authenticated','public.friend_click(text)','execute');
  update friend_rewards.switches set awarding=true;
  insert into auth.users(id,email,email_confirmed_at,is_anonymous) values
    (a,'first@example.invalid',now(),false),(b,'second@example.invalid',now(),false);
  insert into friend_rewards.links(owner) values (a),(b);
  update friend_rewards.links set legacy_code=repeat('a',32) where owner=a;
  assert (select length(code)=8 from friend_rewards.links where owner=a);
  assert public.friend_click(repeat('a',32)) is not null;
  assert public.friend_click((select code from friend_rewards.links where owner=a)) is not null;
  assert (select clicks=2 from friend_rewards.links where owner=a);
  assert public.friend_click('invalid') is null;
  insert into friend_rewards.invites(owner,email,sent,campaign) values
    (a,'friend@example.invalid',now()-interval '2 days',gen_random_uuid()),
    (b,'friend@example.invalid',now()-interval '1 day',gen_random_uuid()),
    (a,'forwarded@example.invalid',now()-interval '1 day',gen_random_uuid());
  insert into friend_rewards.clicks(owner,clicked) values(a,now()-interval '1 day') returning id into first_click;
  insert into friend_rewards.clicks(owner,clicked) values(b,now()-interval '1 hour') returning id into last_click;
  insert into friend_rewards.clicks(owner,clicked) values(a,now()-interval '30 days') returning id into expired_click;
  insert into auth.users(id,is_anonymous) values(guest,true);
  update auth.users set email='different@example.invalid',email_confirmed_at=now(),is_anonymous=false where id=guest;
  perform set_config('request.jwt.claim.sub',guest::text,true);
  perform public.friend_attach(last_click);
  perform public.friend_attach(first_click);
  insert into auth.users(id,email,email_confirmed_at,is_anonymous) values
    (other,'friend@example.invalid',now(),false),(expired,'late@example.invalid',now(),false);
  perform set_config('request.jwt.claim.sub',expired::text,true);
  perform public.friend_attach(expired_click);
  update friend_rewards.signups set verified=now()-interval '6 minutes';
  perform friend_rewards.settle();
  perform friend_rewards.settle();
  assert (select owner=b from friend_rewards.wins where account=guest);
  assert (select owner=a from friend_rewards.wins where account=other);
  assert not exists(select from friend_rewards.wins where account=expired);
  assert (select count(*)=2 from friend_rewards.invites where owner in (a,b) and not joined);
  perform set_config('request.jwt.claim.sub',a::text,true);
  assert public.friend_dashboard()->>'balance'='100';
  assert jsonb_array_length(public.friend_dashboard('points')->'rows')=1;
end;
$friends$;
rollback;

-- Username generation, privacy, ownership and backward-compatible attribution.
begin;
do $handles$
declare
  a uuid:=gen_random_uuid();
  b uuid:=gen_random_uuid();
  guest uuid:=gen_random_uuid();
  prior text;
  token uuid;
begin
  if to_regprocedure('public.my_chess_username(text,uuid)') is null then return; end if;
  assert not has_function_privilege('anon','public.my_chess_username(text,uuid)','execute');
  assert not has_function_privilege('authenticated','public.chess_public_profile(text)','execute');
  insert into auth.users(id,email,email_confirmed_at,is_anonymous,raw_user_meta_data)
    values(a,'first@example.invalid',now(),false,'{"full_name":"Zoë Knight"}'),
          (b,'second@example.invalid',now(),false,'{"name":"Zoë Knight"}'),
          (guest,'third@example.invalid',null,true,'{"name":"third@example.invalid"}');
  assert (select handle='zoek' from friend_rewards.usernames where owner=a);
  assert (select handle='zoek1' from friend_rewards.usernames where owner=b);
  assert friend_rewards.username_stem('Zoë Mary Knight')='zoek';
  assert friend_rewards.username_candidate(repeat('a',30)||'b',12)=repeat('a',21)||'b12';
  assert friend_rewards.username_stem('Mina')='mina';
  assert friend_rewards.username_stem('Admin User')='player';
  assert not exists(select from friend_rewards.usernames where owner=guest);
  update auth.users set is_anonymous=false,email_confirmed_at=now() where id=guest;
  assert (select handle ~ '^player[1-9][0-9]*$' from friend_rewards.usernames where owner=guest);
  assert public.chess_public_profile('ZoEK')=
    jsonb_build_object('username','zoek','displayName','Zoë Knight');
  perform set_config('request.jwt.claim.sub',a::text,true);
  insert into friend_rewards.links(owner,code,legacy_code) values(a,'k7m2pz94',repeat('b',32));
  prior:=public.my_chess_username()->>'username';
  begin
    perform public.my_chess_username('stolen',b);
    raise exception 'An account change should be rejected';
  exception when insufficient_privilege then null; end;
  begin
    perform public.my_chess_username('admin',a);
    raise exception 'Reserved username accepted';
  exception when invalid_parameter_value then null; end;
  begin
    perform public.my_chess_username('k7m2pz94',a);
    raise exception 'Existing referral code claimed';
  exception when unique_violation then null; end;
  assert public.my_chess_username('Zoe_42',a)->>'username'='zoe_42';
  assert public.chess_public_profile(prior) is null;
  assert public.chess_public_profile('zoe_42')->>'displayName'='Zoë Knight';
  update friend_rewards.switches set awarding=true;
  assert public.friend_dashboard()->>'code'='zoe_42';
  perform set_config('request.jwt.claim.sub',b::text,true);
  foreach prior in array array['zoe_42','zoek'] loop
    begin
      perform public.my_chess_username(upper(prior),b);
      raise exception 'Another account claimed a current or former username';
    exception when unique_violation then null; end;
  end loop;
  foreach prior in array array['zoe_42','zoek','k7m2pz94',repeat('b',32)] loop
    token:=public.friend_click(prior);
    assert (select owner=a from friend_rewards.clicks where id=token);
  end loop;
  assert (select clicks=4 from friend_rewards.links where owner=a);
end;
$handles$;
rollback;
