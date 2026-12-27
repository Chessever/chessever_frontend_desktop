-- A player's whole published FIDE rating history (standard since 1967, rapid
-- and blitz since 2012) for the profile chart, which until now began in 2017.
-- One row per run of lists with the same rating, and only ratings read from a
-- published list, never an estimate. Official ratings are public.
set local lock_timeout='3s';
create or replace function public.player_rating_history(p_fide_id integer)
returns table (time_control text, valid_from date, valid_until date, rating smallint, games smallint)
language sql stable security definer
set search_path=pg_catalog,pg_temp as $$
  select h.time_control, h.valid_from, h.valid_until, h.rating, h.games
  from chess_history.players p
  join chess_history.rating_history h on h.player_key=p.player_key
    and h.time_control in ('standard','rapid','blitz')
  where p.fide_id=p_fide_id and h.basis=0
  order by h.time_control, h.valid_from
$$;
revoke all on function public.player_rating_history(integer) from public;
grant execute on function public.player_rating_history(integer) to anon, authenticated;
