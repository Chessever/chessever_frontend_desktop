-- Disposable local database only. Exercise the real settlement job after close.
begin;
set local search_path=friend_rewards,public,pg_catalog;
do $$
declare person uuid; sender uuid; token uuid; board jsonb; winners text[]; fifth uuid;
begin
  if exists(select from auth.users) then raise exception 'Use an empty fixture'; end if;
  -- Advance only the two jobs in this rolled-back test transaction.
  execute replace(pg_get_functiondef('friend_rewards.settle()'::regprocedure),
                  'now()', 'timestamptz ''2027-01-05 00:06Z''');
  execute replace(pg_get_functiondef('friend_rewards.freeze_year_end()'::regprocedure),
                  'now()', 'timestamptz ''2027-01-05 00:06Z''');
  update switches set awarding=true;
  for i in 1..51 loop
    sender:=gen_random_uuid();
    insert into auth.users(id,email,email_confirmed_at,is_anonymous)
      values(sender,i||'@example.invalid',now(),false);
    insert into links(owner) values(sender);
    insert into wins(owner,verified_at) values(sender,'2026-12-24 20:37:25Z'::timestamptz + (i-1)*interval '1 minute');
  end loop;
  perform set_config('request.jwt.claim.sub',sender::text,true);
  board:=year_end_leaderboard(3);
  assert (board#>>'{mine,rank}')::int=51 and jsonb_array_length(board->'rows')=1;
  assert (year_end_leaderboard(1)#>>'{rows,24,rank}')::int=25;
  assert (year_end_leaderboard(2)#>>'{rows,0,rank}')::int=26;
  insert into wins(owner,verified_at) values(sender,'2026-12-24 20:37:24Z'),(sender,'2027-01-05 00:00Z');
  assert (year_end_leaderboard(1)#>>'{mine,score}')::int=1;
  person:=gen_random_uuid();
  -- Exercise the same public link and attach calls used at signup.
  token:=friend_click((select handle from usernames where owner=sender and active));
  insert into auth.users(id,email,is_anonymous) values(person,'recipient@example.invalid',false);
  perform set_config('request.jwt.claim.sub',person::text,true);
  perform friend_attach(token);
  assert (select click_id=token from signups where account=person);
  update auth.users set email_confirmed_at=now() where id=person;
  assert (select verified is not null from signups where account=person);
  update signups set registered='2026-12-24 00:00Z',verified='2027-01-04 23:59Z'
    where account=person;
  perform set_config('request.jwt.claim.sub',sender::text,true);
  perform freeze_year_end();
  assert (select frozen_at is null from year_end_state);
  perform settle();
  perform settle();
  assert (select sum(amount)=100 from points where owner=sender);
  assert (select frozen_at is not null from year_end_state);
  assert (year_end_leaderboard(1)#>>'{mine,rank}')::int=1;
  assert not has_function_privilege('authenticated','friend_rewards.publish_year_end(text[],text)','execute');
  assert has_function_privilege('anon','public.year_end_leaderboard(integer)','execute');
  -- A signed-out visitor reads the same list, with no row of their own.
  perform set_config('request.jwt.claim.sub','',true);
  board:=year_end_leaderboard(1);
  assert board->'mine'='null'::jsonb and (board->>'total')::int=51;
  assert not exists(select from jsonb_array_elements(board->'rows') r
    where r->'mine'<>'false'::jsonb or r ? 'owner');
  perform set_config('request.jwt.claim.sub',sender::text,true);
  select owner into fifth from year_end_ranks(false) where position_no=5;
  update year_end_entries set excluded_reason='Fixture exclusion' where owner=fifth;
  assert exists(select from year_end_ranks(false) where owner=fifth);
  assert not exists(select from year_end_ranks(true) where owner=fifth);
  select array_agg(handle order by position_no) into winners from year_end_ranks(true) where position_no<=5;
  perform publish_year_end(winners,'fixture');
  board:=year_end_leaderboard(2);
  assert jsonb_array_length(board->'winners')=5 and (board->>'total')::int=50;
  assert not exists(select from year_end_ranks(false) where owner=fifth);
  begin
    perform publish_year_end(winners,'fixture');
    raise exception 'Duplicate publication' using errcode='22000';
  exception when raise_exception then null;
  end;
end $$;
rollback;
