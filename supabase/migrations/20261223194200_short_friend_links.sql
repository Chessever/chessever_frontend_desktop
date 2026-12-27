-- Roll out both URL parsers before this migration. Share codes are public
-- identifiers. The one-use claim token remains a full UUID.
set local lock_timeout = '3s';
create function friend_rewards.new_share_code() returns text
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
    if not exists(select from links where code=candidate) then return candidate; end if;
  end loop;
end $$;
revoke all on function friend_rewards.new_share_code() from public,anon,authenticated;

alter table friend_rewards.links
  add column legacy_code text unique,
  alter column code set default friend_rewards.new_share_code();
update friend_rewards.links set legacy_code=code, code=default;
alter table friend_rewards.links add constraint share_code_format
  check (code ~ '^[2-9a-hj-km-np-z]{8}$' and (legacy_code is null or legacy_code ~ '^[a-f0-9]{32}$'));

create or replace function public.friend_click(p_code text) returns uuid
language plpgsql security definer set search_path = pg_catalog, friend_rewards, pg_temp as $$
declare sender uuid; token uuid;
begin
  update links set clicks=clicks+1 where code=p_code or legacy_code=p_code returning owner into sender;
  if found then
    insert into clicks(owner) values(sender) returning id into token;
  end if;
  return token;
end $$;
