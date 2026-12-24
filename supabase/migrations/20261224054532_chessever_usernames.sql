-- Public identity is independent of game sync and of rewards enrollment.
-- The public profile URL resolves only the current name. Former names keep
-- routing previously shared invitations to the same account.
set local lock_timeout='3s';
create table friend_rewards.usernames (
  handle text primary key check (handle ~ '^[a-z][a-z0-9_]{2,23}$'),
  owner uuid not null references auth.users(id) on delete cascade,
  active boolean not null default true,
  claimed_at timestamptz not null default now()
);
create unique index one_active_username on friend_rewards.usernames(owner) where active;
create index username_history on friend_rewards.usernames(owner,claimed_at);
alter table friend_rewards.usernames enable row level security;
revoke all on friend_rewards.usernames from public,anon,authenticated;

-- Share codes and usernames occupy one path. Both allocators take the same
-- transaction lock, so an eight-letter name can never steal a random link.
create or replace function friend_rewards.new_share_code() returns text
language plpgsql volatile set search_path = pg_catalog, friend_rewards, pg_temp as $$
declare
  alphabet constant text := '23456789abcdefghjkmnpqrstuvwxyz'; -- no 0, 1, i, l or o
  candidate text;
  n bigint;
begin
  loop
    n := ('x'||left(replace(gen_random_uuid()::text,'-',''),12))::bit(48)::bigint;
    candidate := '';
    for j in 1..8 loop
      candidate := candidate || substr(alphabet, (n % length(alphabet))::int + 1, 1);
      n := n / length(alphabet);
    end loop;
    -- Serialize competing allocations. The unique index remains authoritative.
    perform pg_advisory_xact_lock(hashtextextended(candidate, 1));
    if not exists(select from links where code=candidate)
       and not exists(select from usernames where handle=candidate) then
      return candidate;
    end if;
  end loop;
end $$;
revoke all on function friend_rewards.new_share_code() from public,anon,authenticated;

create function friend_rewards.allowed_username(h text) returns boolean
language sql immutable set search_path=pg_catalog as $$
  select h ~ '^[a-z][a-z0-9_]{2,23}$'
    and h !~ '^(chessever|admin|support|moderator|official|system|security)'
    and h not in ('help','staff','team','settings','profile','referral','referrals','points','anonymous','player','chess','root','api','www','login','signup','null','undefined')
$$;

-- Prefer the editable play profile. Ignore placeholder names, email addresses
-- and control characters. Never expose raw auth metadata or a sign-in ID.
create function friend_rewards.profile_name(account uuid) returns text
language sql stable set search_path=pg_catalog,friend_rewards,pg_temp as $$
  select left(trim(n.value),80)
  from auth.users a left join public.user_play_profiles p on p.user_id=a.id
  cross join lateral (values (1,p.display_name),(2,a.raw_user_meta_data->>'full_name'),
    (3,a.raw_user_meta_data->>'name'),(4,a.raw_user_meta_data->>'display_name')) n(priority,value)
  where a.id=account and trim(n.value) not in ('','ChessEver Player')
    and n.value !~ '[@[:cntrl:]]' and lower(trim(n.value)) is distinct from lower(a.email)
  order by n.priority limit 1
$$;

create function friend_rewards.ensure_username(account uuid, backfill boolean default false) returns text
language plpgsql set search_path=pg_catalog,friend_rewards,pg_temp as $$
declare h text; stem text;
begin
  select handle into h from usernames where owner=account and active;
  if found then return h; end if;
  stem:=left(regexp_replace(lower(normalize(coalesce(profile_name(account),''), NFKD)),'[^a-z0-9]','','g'),24);
  if stem !~ '^[a-z]' or stem ~ '^(chessever|admin|support|moderator|official|system|security)' then stem:='player'; end if;
  h:=stem;
  loop
    if allowed_username(h) then
      -- During the initial backfill the registry is not visible to other transactions.
      if not backfill and length(h)=8 then perform pg_advisory_xact_lock(hashtextextended(h,1)); end if;
      if not exists(select from links where code=h) then
        insert into usernames(handle,owner) values(h,account) on conflict do nothing;
        select handle into h from usernames where owner=account and active;
        if found then return h; end if;
      end if;
    end if;
    h:=left(stem,17)||'_'||left(gen_random_uuid()::text,6);
  end loop;
end $$;

create function friend_rewards.assign_username() returns trigger
language plpgsql security definer set search_path=pg_catalog,friend_rewards,pg_temp as $$
begin
  perform ensure_username(new.id);
  return new;
end $$;
revoke all on function friend_rewards.profile_name(uuid),friend_rewards.ensure_username(uuid,boolean),
  friend_rewards.assign_username() from public,anon,authenticated;

-- Protect the one-time allocation against concurrent random-code generation.
lock table friend_rewards.links in share row exclusive mode;
create trigger assign_chess_username after insert or update of email_confirmed_at,is_anonymous on auth.users
  for each row when (new.email_confirmed_at is not null and not new.is_anonymous and new.deleted_at is null)
  execute function friend_rewards.assign_username();
do $$
declare account uuid;
begin
  for account in select id from auth.users where email_confirmed_at is not null and not is_anonymous
    and deleted_at is null order by created_at,id loop
    perform friend_rewards.ensure_username(account,true);
  end loop;
end $$;

create function public.my_chess_username(p_username text default null, p_expected_owner uuid default null) returns jsonb
language plpgsql security definer set search_path=pg_catalog,friend_rewards,pg_temp as $$
declare me uuid:=auth.uid(); h text;
begin
  if not exists(select from auth.users where id=me and not is_anonymous
    and email_confirmed_at is not null and deleted_at is null) then raise exception 'Verified account required'; end if;
  if p_username is not null then
    if me is distinct from p_expected_owner then raise exception 'Account changed' using errcode='42501'; end if;
    h:=lower(trim(p_username));
    if not allowed_username(h) then raise exception 'Invalid username' using errcode='22023'; end if;
    perform pg_advisory_xact_lock(hashtextextended(me::text,2));
    perform pg_advisory_xact_lock(hashtextextended(h,1));
    if exists(select from links where code=h)
       or exists(select from usernames where handle=h and owner<>me) then
      raise exception 'Username taken' using errcode='23505';
    end if;
    if not exists(select from usernames where owner=me and handle=h)
       and (select count(*) from usernames where owner=me and claimed_at>now()-interval '30 days')>=6 then
      raise exception 'Username change limit reached' using errcode='P0001';
    end if;
    update usernames set active=false where owner=me and active and handle<>h;
    insert into usernames(handle,owner) values(h,me)
      on conflict(handle) do update set active=true where usernames.owner=me;
    if not found then raise exception 'Username taken' using errcode='23505'; end if;
  end if;
  return jsonb_build_object('username',ensure_username(me),
    'displayName',coalesce(profile_name(me),'ChessEver Player'));
end $$;

create function public.chess_public_profile(p_username text) returns jsonb
language sql stable security definer set search_path=pg_catalog,friend_rewards,pg_temp as $$
  select jsonb_build_object('username',u.handle,'displayName',coalesce(profile_name(u.owner),'ChessEver Player'))
  from usernames u join auth.users a on a.id=u.owner
  where u.handle=lower(p_username) and u.active and a.email_confirmed_at is not null and not a.is_anonymous
    and a.deleted_at is null
$$;
revoke all on function friend_rewards.allowed_username(text),public.my_chess_username(text,uuid),public.chess_public_profile(text) from public,anon,authenticated;
grant execute on function public.my_chess_username(text,uuid) to authenticated;
grant execute on function public.chess_public_profile(text) to service_role;

create or replace function public.friend_click(p_code text) returns uuid
language plpgsql security definer set search_path=pg_catalog,friend_rewards,pg_temp as $$
declare sender uuid; token uuid; h text:=lower(p_code);
begin
  select u.owner into sender from usernames u join auth.users a on a.id=u.owner
    where u.handle=h and a.email_confirmed_at is not null and not a.is_anonymous and a.deleted_at is null;
  if found then
    insert into links(owner) values(sender) on conflict(owner) do nothing;
  end if;
  update links set clicks=clicks+1 where owner=sender or code=h or legacy_code=h returning owner into sender;
  if found then
    insert into clicks(owner) values(sender) returning id into token;
  end if;
  return token;
end $$;

create or replace function public.friend_invite(p_email text) returns void
language plpgsql security definer set search_path = pg_catalog, friend_rewards, pg_temp as $$
declare address text:=lower(trim(p_email)); sender uuid:=auth.uid(); link text;
  ticket uuid;
begin
  if not (select sending from switches)
    and not exists(select from pilot where owner=sender and recipient=address) then raise exception 'Sending disabled'; end if;
  if address is null or length(address)>254 or address !~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$' then
    raise exception 'Invalid address';
  end if;
  select 'https://chessever.com/r/'||coalesce((select handle from usernames where owner=sender and active),code) into strict link from links where owner=sender for update;
  perform pg_advisory_xact_lock(hashtextextended(address,0));
  if (select count(*) from invites where owner=sender and sent>now()-interval '1 day')>=10 then
    raise exception 'Daily limit reached';
  end if;
  if exists(select from invites where owner=sender and email=address and sent>now()-interval '30 days') then return; end if;
  -- Return an indistinguishable pending row for suppressed or existing addresses.
  if not exists(select from auth.users where lower(email)=address)
     and not exists(select from admin_portal.email_contacts where email=address and (suppressed or not marketing_opt_in))
     and (select count(*) from invites where email=address and sent>now()-interval '1 day')<3 then
    ticket:=public.gift_queue_email(address,'','ChessEver friend invitation','A friend invited you to ChessEver',
      '<p>A friend invited you to ChessEver.</p><p><a href="'||link||'">Join ChessEver</a></p><p>Your friend can see your display name and earn 100 points if you join within 30 days.</p>',
      'Join ChessEver: '||link||' Your friend can see your display name and earn 100 points if you join within 30 days.',
      'Friend invitation',now());
  end if;
  insert into invites(owner,email,campaign) values(sender,address,ticket);
end $$;

create or replace function public.friend_dashboard(p_view text default 'summary',p_offset integer default 0)
returns jsonb language plpgsql security definer set search_path = pg_catalog, friend_rewards, pg_temp as $$
declare me uuid:=auth.uid(); result jsonb;
begin
  if not exists(select from auth.users where id=me and email_confirmed_at is not null and not is_anonymous)
    then raise exception 'Verified account required'; end if;
  if not (select awarding from switches) and not exists(select from pilot where owner=me) then
    return jsonb_build_object('available',false);
  end if;
  insert into links(owner) values(me) on conflict do nothing;
  select jsonb_build_object('code',coalesce((select handle from usernames where owner=me and active),code),'clicks',clicks,
    'joined',(select count(*) from wins where owner=me),
    'balance',(select coalesce(sum(amount),0) from points where owner=me),
    'referralPoints',(select coalesce(sum(amount),0) from points where owner=me and source='referral'),
    'sending',((select sending from switches) or exists(select from pilot where owner=me)))
    into result from links where owner=me;
  if p_view='summary' then return result; end if;
  return result || jsonb_build_object('rows',coalesce((select jsonb_agg(to_jsonb(item)) from (
    select * from (
      select p.event_id id,p.earned at_time,
        case when p.source='referral' then 'Friend joined'||
          coalesce(' · '||coalesce(i.email,nullif(left(u.display_name,80),'')),'')
          else p.source end label,p.amount,'earned' status
      from points p
      left join wins w on p.source='referral' and w.id=p.event_id and w.owner=me
      left join invites i on i.id=w.invitation and i.owner=me
      left join public.user_play_profiles u on w.account=u.user_id
      where p.owner=me and p_view='points'
      union all
      select w.id,w.earned,coalesce(i.email,nullif(left(u.display_name,80),''),'ChessEver player'),
        p.amount,'joined'
      from wins w
      join points p on p.source='referral' and p.event_id=w.id and p.owner=me
      left join public.user_play_profiles u on w.account=u.user_id
      left join invites i on i.id=w.invitation and i.owner=me
      where w.owner=me and p_view='referrals'
      union all
      select i.id,i.sent,i.email,0,case when i.sent+interval '30 days'<=now() then 'expired' else 'pending' end
      from invites i where i.owner=me and not i.joined and p_view='referrals'
    ) history order by at_time desc,id limit 25 offset greatest(p_offset,0)
  ) item),'[]'::jsonb));
end $$;
