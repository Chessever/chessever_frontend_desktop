-- Takes 20261225140000_past_winners.sql back. Nothing else depends on it: the
-- app shows its built-in winners when the function is missing.
begin;
drop function if exists public.event_past_winners(text, text[]);
drop function if exists public.past_winners_undo(bigint);
drop function if exists public.past_winners_publish(jsonb, text, boolean, boolean, boolean);
drop schema if exists past_winners cascade;
commit;
