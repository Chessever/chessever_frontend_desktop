-- Run separately after validating email delivery, opt-outs and referral redirects.
-- This enables the shared rewards service for all verified accounts.
begin;
do $$
begin
  if to_regprocedure('public.year_end_leaderboard(integer)') is null or
     not exists(select from cron.job where jobname='settle-friend-rewards' and active)
  then raise exception 'Install the migration and verify settlement first'; end if;
end $$;
update friend_rewards.switches set awarding=true,sending=true where singleton;
commit;
