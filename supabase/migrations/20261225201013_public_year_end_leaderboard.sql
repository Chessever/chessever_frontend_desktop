-- Everyone can read the contest leaderboard, signed in or not: it holds public
-- usernames, places and totals only. Scores still need a verified account.
set local lock_timeout='3s';
create or replace function public.year_end_leaderboard(p_page integer default 1)
returns jsonb language plpgsql stable security definer
set search_path=pg_catalog,friend_rewards,pg_temp as $$
declare me uuid:=auth.uid(); result jsonb;
begin
  with standings as materialized (
    select position_no as rank,handle,score,coalesce(owner=me,false) as mine from year_end_ranks(false)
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
revoke all on function public.year_end_leaderboard(integer) from public;
grant execute on function public.year_end_leaderboard(integer) to anon, authenticated;
