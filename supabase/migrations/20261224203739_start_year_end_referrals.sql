-- Open scoring immediately. Apply the same window when draining late settlements.
set local lock_timeout='3s';
create or replace view friend_rewards.year_end_live with (security_invoker=true) as
 select w.id event,w.owner,u.handle,w.verified_at
 from friend_rewards.wins w join friend_rewards.usernames u on u.owner=w.owner and u.active
 where w.verified_at >= '2026-12-24 20:37:25Z' and w.verified_at < '2027-01-05 00:00Z';

-- Called by the existing minute job. Keep a frozen copy for audit and review.
create or replace function friend_rewards.freeze_year_end() returns void
language plpgsql set search_path=pg_catalog,friend_rewards,pg_temp as $$
begin
  if now() < '2027-01-05 00:05Z' then return; end if;
  perform from year_end_state where frozen_at is null for update;
  if not found then return; end if;
  lock table signups in share mode;
  if exists(select from signups where verified >= '2026-12-24 20:37:25Z'
             and verified < '2027-01-05 00:00Z') then return; end if;
  insert into year_end_entries(event,owner,handle,verified_at) select * from year_end_live;
  update year_end_state set frozen_at=now() where singleton;
end $$;
