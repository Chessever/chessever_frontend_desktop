-- Who won a recurring event before, served by event.
--
-- Additive only: a schema of its own, and functions in public. No existing
-- table, policy or function changes. The tables are closed to every client;
-- the one way to read is public.event_past_winners(), the one way to write is
-- public.past_winners_publish() with the service role.
set local lock_timeout = '3s';

create schema past_winners;
revoke all on schema past_winners from public, anon, authenticated;

-- One run of the publish step, so that it can be taken back as a whole.
create table past_winners.publishes (
  id bigint generated always as identity primary key,
  created_at timestamptz not null default now(),
  note text not null check (length(note) between 1 and 500),
  changes jsonb not null default '[]',
  undone_at timestamptz
);

-- One list of winners: "World Rapid Championship". doc is what the client
-- gets: own, partial, editions, players. sources stay on the server.
create table past_winners.series (
  slug text primary key check (slug ~ '^[a-z0-9]{2,40}$'),
  name text not null check (length(name) between 1 and 120),
  doc jsonb not null check (
    jsonb_typeof(doc -> 'editions') = 'array'
    and jsonb_typeof(doc -> 'players') = 'object'
  ),
  sources jsonb not null default '[]' check (jsonb_typeof(sources) = 'array'),
  published boolean not null default true,
  revision integer not null default 1,
  publish_id bigint references past_winners.publishes (id),
  updated_at timestamptz not null default now()
);

-- A recurring event: the series it shows, and the names it goes by.
create table past_winners.events (
  slug text primary key check (slug ~ '^[a-z0-9-]{2,60}$'),
  position integer not null,
  section text,
  -- [[series, speed or null, group or null], ...]
  tabs jsonb not null check (jsonb_typeof(tabs) = 'array' and jsonb_array_length(tabs) between 1 and 8),
  patterns text[] not null default '{}',
  names text[] not null default '{}',
  need text,
  published boolean not null default true,
  revision integer not null default 1,
  publish_id bigint references past_winners.publishes (id),
  updated_at timestamptz not null default now()
);

-- The explicit word on one event; it wins over the names. event_slug null
-- says: this event shows no winners.
create table past_winners.links (
  -- group_broadcasts.id, or the calendar's own key ("calendar~fide-21369")
  event_key text primary key check (length(event_key) between 1 and 300),
  event_slug text references past_winners.events (slug),
  -- the tab to open first: "Women", "Blitz"
  tab text check (length(tab) <= 40),
  reason text not null check (length(reason) between 1 and 500),
  revision integer not null default 1,
  publish_id bigint references past_winners.publishes (id),
  updated_at timestamptz not null default now()
);
create index links_event_slug on past_winners.links (event_slug);

-- Every earlier state of every row above.
create table past_winners.revisions (
  relation text not null,
  key text not null,
  revision integer not null,
  data jsonb not null,
  replaced_at timestamptz not null default now(),
  primary key (relation, key, revision)
);

alter table past_winners.publishes enable row level security;
alter table past_winners.series enable row level security;
alter table past_winners.events enable row level security;
alter table past_winners.links enable row level security;
alter table past_winners.revisions enable row level security;
revoke all on all tables in schema past_winners from public, anon, authenticated;

-- Keeps the old row and counts the revision, whoever writes.
create function past_winners.keep_revision() returns trigger
language plpgsql set search_path = pg_catalog, past_winners, pg_temp as $$
declare
  pk text := tg_argv[0];
  k text := to_jsonb(coalesce(new, old)) ->> pk;
  meta text[] := array['revision', 'publish_id', 'updated_at'];
begin
  if tg_op = 'UPDATE' and to_jsonb(new) - meta = to_jsonb(old) - meta then
    return null; -- nothing changed: no new revision
  end if;
  if tg_op <> 'INSERT' then
    insert into revisions (relation, key, revision, data)
    values (tg_table_name, k, old.revision, to_jsonb(old));
    if tg_op = 'DELETE' then return old; end if;
    if to_jsonb(new) ->> pk <> k then raise exception 'the key of a row cannot change'; end if;
  end if;
  new.revision := 1 + coalesce(
    (select max(r.revision) from revisions r where r.relation = tg_table_name and r.key = k), 0);
  new.updated_at := now();
  -- Only the publish step names itself; any other hand leaves null, and the
  -- next publish will not overwrite it unasked.
  new.publish_id := nullif(current_setting('past_winners.publish_id', true), '')::bigint;
  return new;
end $$;

create trigger keep_revision before insert or update or delete on past_winners.series
  for each row execute function past_winners.keep_revision('slug');
create trigger keep_revision before insert or update or delete on past_winners.events
  for each row execute function past_winners.keep_revision('slug');
create trigger keep_revision before insert or update or delete on past_winners.links
  for each row execute function past_winners.keep_revision('event_key');

-- PastWinners.normalize in lib/utils/past_winners.dart and normalize() in
-- tool/past_winners/build.py. The three must agree.
create function past_winners.normalize(name text) returns text
language sql immutable parallel safe set search_path = pg_catalog as $$
  select regexp_replace(
    btrim(regexp_replace(regexp_replace(regexp_replace(
      translate(replace(lower(name), U&'\0307', ''),
        'áàâäãåāăąçčćĉďđðéèêëēėęěğģíìîïīįıķłļľñńňņóòôöõøőōřŕšșşśțţťúùûüūůűųýÿžżź',
        'aaaaaaaaaccccdddeeeeeeeeggiiiiiiiklllnnnnoooooooorrsssstttuuuuuuuuyyzzz'),
      '[^a-z0-9]+', ' ', 'g'),
      '\y(19|20)\d\d\y', ' ', 'g'),
      ' +', ' ', 'g')),
    '^((\d+(st|nd|rd|th)?|[ivxl]+|fide|gct|the) )+', '')
$$;

-- The read. p_event is a group_broadcasts id or a calendar key; p_titles are
-- the names the page shows, for events we do not store under that id.
-- null: nothing known. {"none": true}: this event shows no winners.
create function public.event_past_winners(p_event text, p_titles text[] default '{}')
returns jsonb
language plpgsql stable security definer
set search_path = pg_catalog, past_winners, pg_temp as $$
declare
  link past_winners.links;
  event past_winners.events;
  titles text[];
begin
  if p_event is null or length(p_event) not between 1 and 300
     or coalesce(cardinality(p_titles), 0) > 4 then
    return null;
  end if;

  select * into link from links where event_key = p_event;
  if found then
    if link.event_slug is null then return jsonb_build_object('v', 1, 'none', true); end if;
    select * into event from events e where e.slug = link.event_slug and e.published;
  else
    -- A youth event can carry the plain name of the national championship.
    if (select bool_and(t.name ~* '\y(u|under|sub)[- ]?\d{1,2}\y')
        from public.tours t where t.group_broadcast_id = p_event) then
      return jsonb_build_object('v', 1, 'none', true);
    end if;
    select array_agg(past_winners.normalize(left(n.title, 300)) order by n.place) into titles
    from (
      select u.title, u.place from unnest(p_titles) with ordinality u (title, place)
      union all
      select g.name, 100 from public.group_broadcasts g where g.id = p_event
    ) n where n.title is not null;
    select e.* into event
    from unnest(titles) with ordinality t (title, place)
    join events e on e.published and (
      t.title = any (e.names)
      or ((e.need is null or strpos(t.title, e.need) > 0)
          and exists (select from unnest(e.patterns) p where t.title ~ ('^(?:' || p || ')$'))))
    order by t.place, e.position limit 1;
  end if;
  if event.slug is null then return jsonb_build_object('v', 1, 'none', true); end if;

  return (
    with shown as (
      select s.slug, s.name, s.doc, tab.value as tab, tab.ordinality as place
      from jsonb_array_elements(event.tabs) with ordinality tab
      join series s on s.slug = tab.value ->> 0 and s.published
    )
    select case when count(*) = 0 then jsonb_build_object('v', 1, 'none', true)
    else jsonb_strip_nulls(jsonb_build_object(
      'v', 1,
      'event', event.slug,
      'group', event.section,
      'tab', link.tab,
      'tabs', jsonb_agg(shown.tab order by shown.place),
      'series', jsonb_object_agg(shown.slug,
        jsonb_build_object('name', shown.name) || (shown.doc - 'players')),
      'players', (
        select coalesce(jsonb_object_agg(p.key, p.value), '{}')
        from shown s2 cross join lateral jsonb_each(s2.doc -> 'players') p)
    )) end
    from shown
  );
end $$;
revoke all on function public.event_past_winners(text, text[]) from public;
grant execute on function public.event_past_winners(text, text[]) to anon, authenticated, service_role;

-- What a publish would do, and with dry_run => false, does.
-- payload: {"series": [{slug, name, doc, sources}], "events": [{slug,
-- position, section, tabs, patterns, names, need}], "links": [...] or absent}.
-- It is the whole table: a row missing from it is a removal, and so is an
-- edition missing from its series. Both need allow_remove. A row last changed
-- by another hand needs overwrite. Links stay untouched when absent.
create function public.past_winners_publish(
  payload jsonb, note text, dry_run boolean default true,
  allow_remove boolean default false, overwrite boolean default false
) returns jsonb
language plpgsql security definer
set search_path = pg_catalog, past_winners, pg_temp as $$
declare
  diff jsonb;
  removed jsonb;
  foreign_rows jsonb;
  id bigint;
begin
  perform pg_advisory_xact_lock(hashtextextended('past_winners.publish', 0));
  if jsonb_typeof(payload -> 'series') is distinct from 'array'
     or jsonb_typeof(payload -> 'events') is distinct from 'array'
     or jsonb_array_length(payload -> 'series') = 0 then
    raise exception 'the payload needs series and events';
  end if;

  create temporary table wanted on commit drop as
    select 'series' as relation, x ->> 'slug' as key,
      jsonb_build_object('slug', x -> 'slug', 'name', x -> 'name', 'doc', x -> 'doc',
        'sources', coalesce(x -> 'sources', '[]'), 'published', coalesce(x -> 'published', 'true')) as data
    from jsonb_array_elements(payload -> 'series') x
    union all
    select 'events', x ->> 'slug',
      jsonb_build_object('slug', x -> 'slug', 'position', x -> 'position', 'section', x -> 'section',
        'tabs', x -> 'tabs', 'patterns', coalesce(x -> 'patterns', '[]'),
        'names', coalesce(x -> 'names', '[]'), 'need', x -> 'need', 'published', coalesce(x -> 'published', 'true'))
    from jsonb_array_elements(payload -> 'events') x
    union all
    select 'links', x ->> 'event_key',
      jsonb_build_object('event_key', x -> 'event_key', 'event_slug', x -> 'event_slug',
        'tab', x -> 'tab', 'reason', x -> 'reason')
    from jsonb_array_elements(coalesce(payload -> 'links', '[]')) x;
  update wanted set data = jsonb_strip_nulls(data);
  create unique index on wanted (relation, key);

  create temporary table present on commit drop as
    select 'series' as relation, s.slug as key, to_jsonb(s) as data, s.publish_id from series s
    union all select 'events', e.slug, to_jsonb(e), e.publish_id from events e
    union all select 'links', l.event_key, to_jsonb(l), l.publish_id from links l where payload ? 'links';
  update present set data = jsonb_strip_nulls(data - array['revision', 'publish_id', 'updated_at']);

  create temporary table changes on commit drop as
    select coalesce(w.relation, p.relation) as relation, coalesce(w.key, p.key) as key,
      case when p.key is null then 'add' when w.key is null then 'remove' else 'change' end as op,
      p.key is not null and p.publish_id is null as other_hand,
      -- Editions that were there and are not any more, by year and label.
      (select jsonb_agg(o.edition order by o.edition) from (
          select concat_ws(' ', e ->> 'year', e ->> 'label') as edition, count(*) as n
          from jsonb_array_elements(p.data -> 'doc' -> 'editions') e group by 1) o
        left join (
          select concat_ws(' ', e ->> 'year', e ->> 'label') as edition, count(*) as n
          from jsonb_array_elements(w.data -> 'doc' -> 'editions') e group by 1) n using (edition)
        where w.key is not null and o.n > coalesce(n.n, 0)) as lost_editions
    from wanted w full join present p on p.relation = w.relation and p.key = w.key
    where w.data is distinct from p.data;

  select coalesce(jsonb_agg(jsonb_strip_nulls(jsonb_build_object('relation', c.relation, 'key', c.key,
      'op', c.op, 'lost_editions', c.lost_editions)) order by c.relation, c.op, c.key), '[]'),
    coalesce(jsonb_agg(c.relation || ' ' || c.key) filter (where c.op = 'remove' or c.lost_editions is not null), '[]'),
    coalesce(jsonb_agg(c.relation || ' ' || c.key) filter (where c.other_hand), '[]')
  into diff, removed, foreign_rows from changes c;

  if dry_run or diff = '[]' then
    return jsonb_build_object('applied', false, 'changes', diff, 'removes', removed, 'other_hand', foreign_rows);
  end if;
  if removed <> '[]' and not allow_remove then
    raise exception 'this would remove: %', removed using hint = 'publish with allow_remove';
  end if;
  if foreign_rows <> '[]' and not overwrite then
    raise exception 'changed by another hand since the last publish: %', foreign_rows
      using hint = 'take the change into the tables first, or publish with overwrite';
  end if;

  insert into publishes (note, changes) values (past_winners_publish.note, diff) returning publishes.id into id;
  perform set_config('past_winners.publish_id', id::text, true);
  delete from links l using changes c where c.relation = 'links' and c.op = 'remove' and c.key = l.event_key;
  insert into series (slug, name, doc, sources, published)
    select r.slug, r.name, r.doc, r.sources, r.published
    from changes c join wanted w using (relation, key), jsonb_populate_record(null::series, w.data) r
    where c.relation = 'series'
    on conflict (slug) do update set name = excluded.name, doc = excluded.doc,
      sources = excluded.sources, published = excluded.published;
  insert into events (slug, position, section, tabs, patterns, names, need, published)
    select r.slug, r.position, r.section, r.tabs, r.patterns, r.names, r.need, r.published
    from changes c join wanted w using (relation, key), jsonb_populate_record(null::events, w.data) r
    where c.relation = 'events'
    on conflict (slug) do update set position = excluded.position, section = excluded.section,
      tabs = excluded.tabs, patterns = excluded.patterns, names = excluded.names,
      need = excluded.need, published = excluded.published;
  insert into links (event_key, event_slug, tab, reason)
    select r.event_key, r.event_slug, r.tab, r.reason
    from changes c join wanted w using (relation, key), jsonb_populate_record(null::links, w.data) r
    where c.relation = 'links' and c.op <> 'remove'
    on conflict (event_key) do update set event_slug = excluded.event_slug,
      tab = excluded.tab, reason = excluded.reason;
  delete from events e using changes c where c.relation = 'events' and c.op = 'remove' and c.key = e.slug;
  delete from series s using changes c where c.relation = 'series' and c.op = 'remove' and c.key = s.slug;
  perform past_winners.check_tabs();
  perform set_config('past_winners.publish_id', '', true);
  return jsonb_build_object('applied', true, 'publish', id, 'changes', diff);
end $$;

-- Every tab names a series that exists, and every pattern is a valid one.
create function past_winners.check_tabs() returns void
language plpgsql set search_path = pg_catalog, past_winners, pg_temp as $$
declare bad text;
begin
  select string_agg(e.slug || ' -> ' || (t ->> 0), ', ') into bad
  from events e cross join jsonb_array_elements(e.tabs) t
  where not exists (select from series s where s.slug = t ->> 0);
  if bad is not null then raise exception 'tabs without a series: %', bad; end if;
  perform '' ~ ('^(?:' || p || ')$') from events e cross join unnest(e.patterns) p;
end $$;

-- Takes the newest publish back, row by row, as new revisions.
create function public.past_winners_undo(publish bigint) returns jsonb
language plpgsql security definer
set search_path = pg_catalog, past_winners, pg_temp as $$
declare
  run past_winners.publishes;
  c record;
  old jsonb;
begin
  perform pg_advisory_xact_lock(hashtextextended('past_winners.publish', 0));
  select * into run from publishes p where p.id = publish;
  if not found or run.undone_at is not null then raise exception 'no such publish, or already undone'; end if;
  if publish <> (select max(p.id) from publishes p where p.undone_at is null) then
    raise exception 'only the newest publish can be undone';
  end if;
  if exists (
    select from jsonb_to_recordset(run.changes) x (relation text, key text, op text)
    left join series s on x.relation = 'series' and s.slug = x.key
    left join events e on x.relation = 'events' and e.slug = x.key
    left join links l on x.relation = 'links' and l.event_key = x.key
    where x.op <> 'remove' and coalesce(s.publish_id, e.publish_id, l.publish_id) is distinct from publish
  ) then raise exception 'rows of this publish were changed since'; end if;

  -- Rows that are put back count as published, not as somebody else's hand.
  perform set_config('past_winners.publish_id', publish::text, true);
  for c in
    select * from jsonb_to_recordset(run.changes) x (relation text, key text, op text)
    -- series before events before links when putting back, the reverse when taking away
    order by (op = 'add')::int,
      case when op = 'add' then array_position(array['links', 'events', 'series'], relation)
        else array_position(array['series', 'events', 'links'], relation) end
  loop
    if c.op = 'add' then
      execute format('delete from past_winners.%I where %I = $1', c.relation,
        case c.relation when 'links' then 'event_key' else 'slug' end) using c.key;
      continue;
    end if;
    select r.data into strict old from revisions r
      where r.relation = c.relation and r.key = c.key order by r.revision desc limit 1;
    if c.op = 'change' then
      case c.relation
        when 'series' then update series s set name = o.name, doc = o.doc, sources = o.sources,
          published = o.published from jsonb_populate_record(null::series, old) o where s.slug = c.key;
        when 'events' then update events e set position = o.position, section = o.section, tabs = o.tabs,
          patterns = o.patterns, names = o.names, need = o.need, published = o.published
          from jsonb_populate_record(null::events, old) o where e.slug = c.key;
        else update links l set event_slug = o.event_slug, tab = o.tab, reason = o.reason
          from jsonb_populate_record(null::links, old) o where l.event_key = c.key;
      end case;
    else
      execute format('insert into past_winners.%I select * from jsonb_populate_record(null::past_winners.%I, $1)',
        c.relation, c.relation) using old;
    end if;
  end loop;
  perform past_winners.check_tabs();
  perform set_config('past_winners.publish_id', '', true);
  update publishes p set undone_at = now() where p.id = publish;
  return jsonb_build_object('undone', publish, 'rows', jsonb_array_length(run.changes));
end $$;

revoke all on function public.past_winners_publish(jsonb, text, boolean, boolean, boolean) from public, anon, authenticated;
revoke all on function public.past_winners_undo(bigint) from public, anon, authenticated;
grant execute on function public.past_winners_publish(jsonb, text, boolean, boolean, boolean) to service_role;
grant execute on function public.past_winners_undo(bigint) to service_role;
revoke all on all functions in schema past_winners from public, anon, authenticated;
