-- Private storage. Public RPCs derive account identity from Supabase Auth.
set local lock_timeout='3s';
create schema friend_rewards;
revoke all on schema friend_rewards from public, anon, authenticated;
set search_path = friend_rewards, pg_catalog;

-- Enable separately after validating the queue, opt-outs and install handoff.
create table switches (singleton boolean primary key default true check(singleton),
  sending boolean not null default false, awarding boolean not null default false);
insert into switches default values;
create table links (
  owner uuid primary key references auth.users on delete cascade,
  code text unique not null default replace(gen_random_uuid()::text,'-',''),
  clicks bigint not null default 0
);
create table clicks (
  id uuid primary key default gen_random_uuid(),
  owner uuid not null references links on delete cascade,
  used boolean not null default false,
  clicked timestamptz not null default now()
);
create index on clicks(clicked);
create table invites (
  id uuid primary key default gen_random_uuid(),
  owner uuid not null references links on delete cascade,
  email text not null, sent timestamptz not null default now(),
  campaign uuid, joined boolean not null default false
);
create index on invites(email,sent);
create index on invites(owner,sent desc);
create table signups (
  account uuid primary key references auth.users on delete cascade,
  registered timestamptz not null default now(),
  verified timestamptz, email text, click_id uuid
);
create index on signups(verified);
create table wins (
  id uuid primary key default gen_random_uuid(),
  account uuid unique references auth.users on delete set null,
  owner uuid not null references links on delete cascade,
  earned timestamptz not null default now(),
  invitation uuid unique references invites on delete set null,
  check(account <> owner)
);
create index on wins(owner,earned desc);
-- Source event IDs identify independent awards, including future sources.
create table points (
  owner uuid not null references auth.users on delete cascade,
  source text not null, event_id uuid not null, amount integer not null,
  earned timestamptz not null default now(), primary key(source,event_id)
);
create index on points(owner,earned desc);

-- Deny direct access even if the private schema is exposed later.
alter table switches enable row level security;
alter table links enable row level security;
alter table clicks enable row level security;
alter table invites enable row level security;
alter table signups enable row level security;
alter table wins enable row level security;
alter table points enable row level security;
revoke all on all tables in schema friend_rewards from public, anon, authenticated;

create function friend_rewards.on_registration() returns trigger
language plpgsql security definer set search_path = pg_catalog, friend_rewards, pg_temp as $$
begin
  if new.is_anonymous is true then return new; end if;
  -- Never enroll existing accounts on a later login or email change.
  if tg_op='INSERT' or old.is_anonymous is true then
    if not exists(select from clicks where clicked>now()-interval '30 days')
      and not exists(select from invites where email=lower(new.email) and sent>now()-interval '30 days')
      then return new; end if;
    insert into signups(account) values(new.id) on conflict do nothing;
  end if;
  if new.email_confirmed_at is not null and new.email is not null then
    -- Only a matching invitation needs an address for the fallback.
    update signups set verified=now(), email=(
      select i.email from invites i where i.email=lower(trim(new.email))
        and i.campaign is not null and not i.joined
        and i.sent<=signups.registered and i.sent>signups.registered-interval '30 days'
      limit 1
    )
      where account=new.id and verified is null;
  end if;
  return new;
end $$;
create trigger friend_registration after insert or update of is_anonymous,email_confirmed_at,email
on auth.users for each row execute function friend_rewards.on_registration();

create function public.friend_click(p_code text) returns uuid
language plpgsql security definer set search_path = pg_catalog, friend_rewards, pg_temp as $$
declare sender uuid; token uuid;
begin
  update links set clicks=clicks+1 where code=p_code returning owner into sender;
  if found then
    insert into clicks(owner) values(sender) returning id into token;
  end if;
  return token;
end $$;

-- Bind only evidence from before registration. A late install callback cannot
-- replace a newer tap. The same click cannot be consumed by another account.
create unique index on signups(click_id) where click_id is not null;
create function public.friend_attach(p_click uuid) returns void
language plpgsql security definer set search_path = pg_catalog, friend_rewards, pg_temp as $$
begin
  perform 1 from clicks where id=p_click and not used for update;
  if not found then return; end if;
  update signups s set click_id=c.id from clicks c
  where s.account=auth.uid() and c.id=p_click
    and c.owner<>s.account and c.clicked<=s.registered
    and c.clicked>s.registered-interval '30 days'
    and not exists(select from clicks prior where prior.id=s.click_id and prior.clicked>=c.clicked);
  if found then update clicks set used=true where id=p_click; end if;
end $$;

create function friend_rewards.settle() returns void
language plpgsql security definer set search_path = pg_catalog, friend_rewards, pg_temp as $$
declare s record; sender uuid; event uuid; invitation uuid;
begin
  delete from signups where verified is null and registered<now()-interval '30 days';
  if not (select awarding from switches) then
    delete from signups where verified<now()-interval '5 minutes'
      and email is null and click_id is null;
    return;
  end if;
  -- Allow deferred callbacks before evaluating the email fallback.
  for s in select * from signups where verified<=now()-interval '5 minutes'
    order by verified limit 1000 for update skip locked
  loop
    select owner into sender from clicks where id=s.click_id;
    select i.id into invitation from invites i
      where i.email=s.email and i.owner<>s.account and not i.joined
      and (sender is null or i.owner=sender) and i.campaign is not null
      and i.sent<=s.registered and i.sent>s.registered-interval '30 days'
      order by i.sent,i.id limit 1 for update;
    if sender is null then select owner into sender from invites where id=invitation; end if;
    if sender is not null then
      insert into wins(account,owner,invitation) values(s.account,sender,invitation) returning id into event;
      insert into points(owner,source,event_id,amount) values(sender,'referral',event,100);
      update invites set joined=true where id=invitation;
    end if;
    delete from signups where account=s.account;
  end loop;
  delete from clicks c where clicked<now()-interval '30 days'
    and not exists(select from signups where click_id=c.id);

end $$;

create function public.friend_invite(p_email text) returns void
language plpgsql security definer set search_path = pg_catalog, friend_rewards, pg_temp as $$
declare address text:=lower(trim(p_email)); sender uuid:=auth.uid(); link text;
  ticket uuid;
begin
  if not (select sending from switches) then raise exception 'Sending disabled'; end if;
  if address is null or length(address)>254 or address !~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$' then
    raise exception 'Invalid address';
  end if;
  select 'https://chessever.com/r/'||code into strict link from links where owner=sender for update;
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

create function public.friend_dashboard(p_view text default 'summary',p_offset integer default 0)
returns jsonb language plpgsql security definer set search_path = pg_catalog, friend_rewards, pg_temp as $$
declare me uuid:=auth.uid(); result jsonb;
begin
  if not exists(select from auth.users where id=me and email_confirmed_at is not null and not is_anonymous)
    then raise exception 'Verified account required'; end if;
  insert into links(owner) values(me) on conflict do nothing;
  select jsonb_build_object('code',code,'clicks',clicks,
    'joined',(select count(*) from wins where owner=me),
    'balance',(select coalesce(sum(amount),0) from points where owner=me),
    'referralPoints',(select coalesce(sum(amount),0) from points where owner=me and source='referral'),
    'sending',(select sending from switches))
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
revoke all on function public.friend_dashboard(text,integer),public.friend_invite(text),public.friend_attach(uuid),public.friend_click(text) from public,anon,authenticated;
grant execute on function public.friend_dashboard(text,integer),public.friend_invite(text),public.friend_attach(uuid) to authenticated;
grant execute on function public.friend_click(text) to service_role;
revoke all on all functions in schema friend_rewards from public,anon,authenticated;
reset search_path;
select cron.schedule('settle-friend-rewards','* * * * *','select friend_rewards.settle()');
