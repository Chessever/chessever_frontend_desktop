-- Capture first verification before the settlement job discards signups.
set local lock_timeout = '3s';
set local search_path = pg_catalog, friend_rewards, pg_temp;
alter table friend_rewards.wins add column verified_at timestamptz;
create index on friend_rewards.wins(verified_at,owner) where verified_at is not null;

create table friend_rewards.year_end_state (
  singleton boolean primary key default true check(singleton),
  frozen_at timestamptz, published_at timestamptz, reviewer text
);
insert into friend_rewards.year_end_state default values;
create table friend_rewards.year_end_entries (
  event uuid primary key, owner uuid not null, handle text not null,
  verified_at timestamptz not null, excluded_reason text check(trim(excluded_reason)<>'')
);
alter table friend_rewards.year_end_state enable row level security;
alter table friend_rewards.year_end_entries enable row level security;
revoke all on friend_rewards.year_end_state, friend_rewards.year_end_entries from public,anon,authenticated;

create view friend_rewards.year_end_live with (security_invoker=true) as
 select w.id event,w.owner,u.handle,w.verified_at
 from friend_rewards.wins w join friend_rewards.usernames u on u.owner=w.owner and u.active
 where w.verified_at >= '2026-12-25 00:00Z' and w.verified_at < '2027-01-05 00:00Z';

-- Called by the existing minute job. Keep a frozen copy for audit and review.
create function friend_rewards.freeze_year_end() returns void
language plpgsql set search_path=pg_catalog,friend_rewards,pg_temp as $$
begin
  if now() < '2027-01-05 00:05Z' then return; end if;
  perform from year_end_state where frozen_at is null for update;
  if not found then return; end if;
  lock table signups in share mode;
  if exists(select from signups where verified >= '2026-12-25 00:00Z'
             and verified < '2027-01-05 00:00Z') then return; end if;
  insert into year_end_entries(event,owner,handle,verified_at) select * from year_end_live;
  update year_end_state set frozen_at=now() where singleton;
end $$;

-- Only the private preview sees exclusions before approval.
create function friend_rewards.year_end_ranks(preview boolean)
returns table(owner uuid, handle text, score bigint, position_no bigint)
language sql stable set search_path=pg_catalog,friend_rewards,pg_temp as $$
  with events as (
    select l.owner,l.handle,l.verified_at from year_end_live l,year_end_state s
    where s.frozen_at is null
    union all
    select e.owner,e.handle,e.verified_at from year_end_entries e,year_end_state s
    where s.frozen_at is not null and
      (e.excluded_reason is null or (not preview and s.published_at is null))
  )
  select e.owner,e.handle,count(*),
    row_number() over(order by count(*) desc,max(e.verified_at),e.owner)
  from events e group by e.owner,e.handle
$$;

-- Operator-only, compare against the exact ordered list of reviewed winners.
create function friend_rewards.publish_year_end(approved text[], reviewed_by text)
returns void language plpgsql set search_path=pg_catalog,friend_rewards,pg_temp as $$
declare winners text[];
begin
  perform from year_end_state where frozen_at is not null and published_at is null for update;
  if not found then raise exception 'Results not ready or already published'; end if;
  lock table year_end_entries in share mode;
  select array_agg(handle order by position_no) into winners
    from year_end_ranks(true) where position_no<=5;
  if winners is null or approved is distinct from winners or coalesce(trim(reviewed_by),'')='' then
    raise exception 'Confirm the current winners and reviewer';
  end if;
  update year_end_state set published_at=now(),reviewer=reviewed_by where singleton;
end $$;

create function friend_rewards.guard_year_end_review() returns trigger
language plpgsql set search_path=pg_catalog,friend_rewards,pg_temp as $$
begin
  if exists(select from year_end_state where published_at is not null) then
    raise exception 'Results already published';
  end if;
  return new;
end $$;
create trigger protect_results before insert or update or delete on friend_rewards.year_end_entries
for each row execute function friend_rewards.guard_year_end_review();

create function public.year_end_leaderboard(p_page integer default 1)
returns jsonb language plpgsql stable security definer
set search_path=pg_catalog,friend_rewards,pg_temp as $$
declare me uuid:=auth.uid(); result jsonb;
begin
  if not exists(select from auth.users where id=me and email_confirmed_at is not null
      and not is_anonymous) then raise exception 'Verified account required'; end if;
  with standings as materialized (
    select position_no as rank,handle,score,owner=me as mine from year_end_ranks(false)
  ), paging as (
    select count(*) total,least(greatest(1,p_page),greatest(1,(count(*)+24)/25)) page
    from standings
  )
  select jsonb_build_object(
    'updated',now(),'published',s.published_at is not null,
    'page',p.page,'total',p.total,
    'mine',(select to_jsonb(r) from standings r where mine),
    'winners',case when s.published_at is not null then
      (select jsonb_agg(r order by rank) from standings r where rank<=5) end,
    'rows',coalesce((select jsonb_agg(r order by rank) from standings r
        where rank>(p.page-1)*25 and rank<=p.page*25),'[]'::jsonb)
  ) into result from paging p,year_end_state s;
  return result;
end $$;
revoke all on function public.year_end_leaderboard(integer) from public,anon,authenticated;
grant execute on function public.year_end_leaderboard(integer) to authenticated;
revoke all on function friend_rewards.freeze_year_end(),friend_rewards.year_end_ranks(boolean),
 friend_rewards.publish_year_end(text[],text),friend_rewards.guard_year_end_review()
 from public,anon,authenticated;

create or replace function friend_rewards.settle() returns void
language plpgsql security definer set search_path = pg_catalog, friend_rewards, pg_temp as $$
declare s record; sender uuid; event uuid; invitation uuid;
begin
  delete from signups where verified is null and registered<now()-interval '30 days';
  if not (select awarding from switches) and not exists(select from pilot) then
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
    if sender is not null and exists(
      select from auth.users where id=sender and email_confirmed_at is not null
        and not is_anonymous and deleted_at is null
    ) and ((select awarding from switches) or exists(
      select from pilot p join auth.users u on u.id=s.account
      where p.owner=sender and p.recipient=lower(u.email))) then
      insert into wins(account,owner,invitation,verified_at) values(s.account,sender,invitation,s.verified) returning id into event;
      insert into points(owner,source,event_id,amount) values(sender,'referral',event,100);
      update invites set joined=true where id=invitation;
    end if;
    delete from signups where account=s.account;
  end loop;
  delete from clicks c where clicked<now()-interval '30 days'
    and not exists(select from signups where click_id=c.id);

  perform freeze_year_end();
end $$;
