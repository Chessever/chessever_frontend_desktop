-- Use only the public name. Keep the last initial when a suffix needs room.
set local lock_timeout = '3s';

create function friend_rewards.username_stem(display_name text)
returns text language plpgsql immutable set search_path=pg_catalog as $$
declare
  parts text[] := regexp_split_to_array(lower(normalize(trim(coalesce(display_name,'')), NFKD)), '[[:space:]]+');
  given text := regexp_replace(parts[1], '[^a-z0-9]', '', 'g');
  initial text := '';
begin
  if given !~ '^[a-z]' then return 'player'; end if;
  if cardinality(parts)>1 then
    initial := left(regexp_replace(parts[cardinality(parts)], '[^a-z]', '', 'g'),1);
  end if;
  if (given||initial) ~ '^(chessever|admin|support|moderator|official|system|security)' then
    return 'player';
  end if;
  return given||initial;
end $$;
revoke all on function friend_rewards.username_stem(text) from public,anon,authenticated;

-- Keep the final letter and trim the prefix only if the 24-character limit requires it.
create function friend_rewards.username_candidate(stem text, n integer)
returns text language sql immutable set search_path=pg_catalog as $$
  select case when length(stem)+length(suffix)<=24 then stem
              else left(stem,23-length(suffix))||right(stem,1) end || suffix
  from (select case when n=0 then '' else n::text end as suffix) s
$$;
revoke all on function friend_rewards.username_candidate(text,integer) from public,anon,authenticated;

create or replace function friend_rewards.ensure_username(account uuid, backfill boolean default false)
returns text language plpgsql set search_path=pg_catalog,friend_rewards,pg_temp as $$
declare
  h text;
  stem text;
  n integer := 0;
begin
  select handle into h from usernames where owner=account and active;
  if found then return h; end if;
  stem := username_stem(profile_name(account));
  loop
    h := username_candidate(stem,n);
    if allowed_username(h) then
      -- Only eight-character handles can race the random share-code allocator.
      if not backfill and length(h)=8 then
        perform pg_advisory_xact_lock(hashtextextended(h,1));
      end if;
      if not exists(select from links where code=h)
         and not exists(select from usernames where handle=h) then
        insert into usernames(handle,owner) values(h,account) on conflict do nothing;
        select handle into h from usernames where owner=account and active;
        if found then return h; end if;
      end if;
    end if;
    n := n+1;
  end loop;
end $$;

-- Match only accounts with one name, reconstructed using the old algorithm.
-- Older accounts get first choice. Retired handles still resolve in friend_click.
lock table friend_rewards.links, friend_rewards.usernames in share row exclusive mode;
do $$
declare
  r record;
  old_stem text;
  stem text;
begin
  for r in
    select u.owner,u.handle,friend_rewards.profile_name(u.owner) as display_name
    from friend_rewards.usernames u join auth.users a on a.id=u.owner
    where u.active and a.email_confirmed_at is not null and not a.is_anonymous
      and a.deleted_at is null
      and not exists(select from friend_rewards.usernames other where other.owner=u.owner and not other.active)
    order by a.created_at,a.id
  loop
    old_stem := left(regexp_replace(lower(normalize(coalesce(r.display_name,''), NFKD)),'[^a-z0-9]','','g'),24);
    if old_stem !~ '^[a-z]' or old_stem ~ '^(chessever|admin|support|moderator|official|system|security)' then
      old_stem := 'player';
    end if;
    stem := friend_rewards.username_stem(r.display_name);
    if (r.handle=old_stem or r.handle ~ ('^'||left(old_stem,17)||'_[a-f0-9]{6}$'))
       and r.handle<>friend_rewards.username_candidate(stem,0) then
      update friend_rewards.usernames set active=false where handle=r.handle;
      perform friend_rewards.ensure_username(r.owner,true);
    end if;
  end loop;
end $$;
