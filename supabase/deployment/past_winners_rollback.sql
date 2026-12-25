-- Takes 20261225140000_past_winners.sql back. Nothing else depends on it: the
-- app shows its built-in winners when the function is missing.
--
-- Every version goes with it. Keep a copy first:
--   \copy (select * from past_winners.publishes order by version) to 'past_winners_publishes.tsv'
-- If the migration was recorded, also remove 20261225140000 from
-- supabase_migrations.schema_migrations, or it is never applied again.
begin;
drop function if exists public.event_past_winners(text, text[]);
drop function if exists public.past_winners_publish(jsonb, bigint, text, boolean, boolean);
drop function if exists public.past_winners_patch(jsonb, bigint, text, boolean, boolean);
drop function if exists public.past_winners_restore(bigint, bigint, text, boolean, boolean);
drop schema if exists past_winners cascade;
commit;
