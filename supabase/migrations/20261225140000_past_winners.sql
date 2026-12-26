-- Who won a recurring event before, served by event.
--
-- Additive only: a schema of its own, and functions in public. No existing
-- table, policy or function changes. The tables are closed to every client;
-- the one way to read is public.event_past_winners(). Writing always stores a
-- complete new version, through past_winners.accept(), with the service role.
-- Never write into the tables by hand: the next version replaces them.
--
-- Apply this file in one transaction.
set local lock_timeout = '3s';

create schema past_winners;
revoke all on schema past_winners from public, anon, authenticated;

-- Every accepted version, complete:
-- {"series": {slug: {name, own, partial, editions, players, sources, hidden}},
--  "events": {slug: {position, group, tabs, match, names, need, hidden}},
--  "links": {event key: {event, tab, reason}}}
create table past_winners.publishes (
  version bigint primary key,
  created_at timestamptz not null default now(),
  note text not null,
  report jsonb not null,
  payload jsonb not null
);

-- The three tables below hold what the newest version unpacks to, without
-- hidden rows, sources and reasons: only what an answer is made of.

-- One list of winners: "World Rapid Championship".
create table past_winners.series (
  slug text primary key,
  shown jsonb not null, -- name, own, partial, editions
  players jsonb not null
);

-- A recurring event: the lists it shows, and the names it goes by.
create table past_winners.events (
  slug text primary key,
  position integer not null,
  section text,
  tabs jsonb not null, -- [[series, speed or null, group or null], ...]
  patterns text[] not null,
  names text[] not null,
  need text
);

-- The explicit word on one event; it wins over the names. A calendar event
-- gets another key once it has a broadcast: then it needs its link again.
create table past_winners.links (
  -- group_broadcasts.id, or the calendar's own key ("calendar~fide-21369")
  event_key text primary key,
  event_slug text, -- null: this event shows no winners
  tab text -- the tab to open first: "Women", "Blitz"
);

alter table past_winners.publishes enable row level security;
alter table past_winners.series enable row level security;
alter table past_winners.events enable row level security;
alter table past_winners.links enable row level security;
revoke all on all tables in schema past_winners from public, anon, authenticated;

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
  nothing constant jsonb := jsonb_build_object('v', 1, 'none', true);
  link past_winners.links;
  event past_winners.events;
  linked boolean;
  titles text[];
  title text;
begin
  if p_event is null or length(p_event) not between 1 and 300
     or not exists (select from events) then
    return null;
  end if;

  select * into link from links l where l.event_key = p_event;
  linked := found;
  if linked then
    select * into event from events e where e.slug = link.event_slug;
  else
    titles := array(
      select left(u.name, 300) from unnest(p_titles) with ordinality u (name, place)
      where u.place <= 4 and u.name is not null order by u.place);
    -- A youth event can carry the plain name of the national championship.
    -- Where no sections are stored, the client looks at the ones on its page.
    if (select bool_and(t.name ~* '\y(u|under|sub)[- ]?\d{1,2}\y')
        from public.tours t where t.group_broadcast_id = p_event) then
      return nothing;
    end if;
    -- Each name once, the page's own first; exact names before patterns.
    for title in
      select n.name from (
        select past_winners.normalize(u.name) as name, u.place
        from unnest(titles) with ordinality u (name, place)
        union all
        select past_winners.normalize(left(g.name, 300)), 100
        from public.group_broadcasts g where g.id = p_event
      ) n where n.name <> '' group by n.name order by min(n.place)
    loop
      select * into event from events e
        where title = any (e.names) order by e.position limit 1;
      exit when found;
      select * into event from events e
        where (e.need is null or strpos(title, e.need) > 0)
          and exists (select from unnest(e.patterns) p where title ~ ('^(?:' || p || ')$'))
        order by e.position limit 1;
      exit when found;
    end loop;
  end if;
  if event.slug is null then return nothing; end if;

  return (
    with shown as (
      select s.slug, s.shown, s.players, tab.value as tab, tab.ordinality as place
      from jsonb_array_elements(event.tabs) with ordinality tab
      join series s on s.slug = tab.value ->> 0
    )
    select case when count(*) = 0 then nothing
    else jsonb_strip_nulls(jsonb_build_object(
      'v', 1,
      'event', event.slug,
      'group', event.section,
      -- Somebody chose this event's winners: a client's own doubts, like
      -- "youth sections only", do not count.
      'linked', nullif(linked, false),
      'tab', max(link.tab) filter (where link.tab in (shown.tab ->> 1, shown.tab ->> 2)),
      'tabs', jsonb_agg(shown.tab order by shown.place),
      'series', jsonb_object_agg(shown.slug, shown.shown),
      'players', (
        select coalesce(jsonb_object_agg(p.key, p.value), '{}')
        from shown s2 cross join lateral jsonb_each(s2.players) p)
    )) end
    from shown
  );
end $$;
revoke all on function public.event_past_winners(text, text[]) from public;
grant execute on function public.event_past_winners(text, text[]) to anon, authenticated, service_role;

-- What is wrong with the shape of a payload, in words. Nothing below has to
-- look at shapes again, and no row that gets through can break an answer.
create function past_winners.faults(payload jsonb) returns setof text
language plpgsql set search_path = pg_catalog, past_winners, pg_temp as $$
declare
  part text;
  row_key text;
  item jsonb;
  field text;
  tab_or_name jsonb;
  n bigint;
  -- field: the JSON types it may have
  known constant jsonb := '{
    "series": {"name": ["string"], "own": ["boolean"], "partial": ["boolean"], "editions": ["array"],
      "players": ["object"], "sources": ["array"], "hidden": ["boolean"]},
    "events": {"position": ["number"], "group": ["string", "null"], "tabs": ["array"], "match": ["array"],
      "names": ["array"], "need": ["string", "null"], "hidden": ["boolean"]},
    "links": {"event": ["string", "null"], "tab": ["string", "null"], "reason": ["string"]},
    "edition": {"year": ["number"], "label": ["string"], "city": ["string"], "runnerUp": ["string"],
      "score": ["string"], "note": ["string"], "end": ["string"], "day": ["boolean"],
      "winners": ["array"], "teams": ["array"]},
    "winner": {"name": ["string"], "fed": ["string"]},
    "player": {"profile": ["string"], "title": ["string"], "fide": ["number"], "memorial": ["string"],
      "route": ["string"], "photo": ["string"]}}';
  needed constant jsonb := '{"series": ["name", "editions", "players"], "events": ["position", "tabs"],
    "links": ["event", "reason"], "edition": ["year"], "winner": ["name"], "player": []}';
begin
  if payload is null then
    return next 'there is no such version, or no content at all';
    return;
  end if;
  if jsonb_typeof(payload) <> 'object' then
    return next 'the payload is not an object';
    return;
  end if;
  for row_key in select k from jsonb_object_keys(payload) k where k not in ('series', 'events', 'links') loop
    return next format('unknown part %L', row_key);
  end loop;
  foreach part in array array['series', 'events', 'links'] loop
    if jsonb_typeof(payload -> part) is distinct from 'object' then
      return next format('%s is missing or not an object', part);
      return;
    end if;
  end loop;
  if payload -> 'series' = '{}' or payload -> 'events' = '{}' then
    return next 'series or events are empty';
  end if;

  -- Fields and their types, for rows, editions, winners and players alike.
  n := 0;
  for field in
    with rows as (
      select p.part as kind, format('%s %s', p.part, r.key) as place, r.value as row
      from unnest(array['series', 'events', 'links']) p (part) cross join jsonb_each(payload -> p.part) r
    ), editions as (
      select 'edition', format('%s, edition %s', r.place, e.ordinality), e.value
      from rows r cross join lateral jsonb_array_elements(
        case when jsonb_typeof(r.row -> 'editions') = 'array' then r.row -> 'editions' else '[]' end) with ordinality e
      where r.kind = 'series'
    ), players as (
      select 'player', format('%s, player %s', r.place, e.key), e.value
      from rows r cross join lateral jsonb_each(
        case when jsonb_typeof(r.row -> 'players') = 'object' then r.row -> 'players' else '{}' end) e
      where r.kind = 'series'
    ), winners as (
      select 'winner', e.place || ', winner', w
      from editions e (kind, place, row) cross join unnest(array['winners', 'teams']) f (name)
      cross join lateral jsonb_array_elements(
        case when jsonb_typeof(e.row -> f.name) = 'array' then e.row -> f.name else '[]' end) w
    ), everything (kind, place, row) as (
      select * from rows union all select * from editions union all select * from players union all select * from winners
    )
    select format('%s is not an object', a.place) from everything a where jsonb_typeof(a.row) <> 'object'
    union all
    select format('%s: %s is missing', a.place, f.name)
    from everything a cross join lateral jsonb_array_elements_text(needed -> a.kind) f (name)
    where jsonb_typeof(a.row) = 'object' and not a.row ? f.name
    union all
    select format('%s: %s', a.place, case when known -> a.kind ? f.key
      then format('%s is a %s', f.key, jsonb_typeof(f.value)) else format('unknown field %s', f.key) end)
    from everything a cross join lateral jsonb_each(case when jsonb_typeof(a.row) = 'object' then a.row else '{}' end) f
    where not coalesce(known -> a.kind -> f.key ? jsonb_typeof(f.value), false)
  loop
    n := n + 1;
    return next field;
  end loop;
  -- What follows reads the fields, so it needs their types to be right.
  if n > 0 then return; end if;

  for row_key, item in select * from jsonb_each(payload -> 'series') loop
    if row_key !~ '^[a-z0-9]{2,40}$' then return next format('series %L: not a valid key', row_key); end if;
    if length(btrim(item ->> 'name')) not between 1 and 120 then return next format('series %s: name', row_key); end if;
    if item -> 'editions' = '[]' then return next format('series %s has no editions', row_key); end if;
    return query
      select format('series %s, edition %s: %s', row_key, e.ordinality, f.wrong)
      from jsonb_array_elements(item -> 'editions') with ordinality e
      cross join lateral (values
        (case when (e.value ->> 'year') !~ '^(1[89]|20)\d\d$' then 'year ' || (e.value ->> 'year') end),
        (case when e.value ->> 'end' !~ '^\d{4}-(0[1-9]|1[0-2])-(0[1-9]|[12]\d|3[01])$' then 'end ' || (e.value ->> 'end') end),
        -- A winter event ends in the year after the one it is named after.
        (case when e.value ->> 'end' ~ '^\d{4}-(0[1-9]|1[0-2])-(0[1-9]|[12]\d|3[01])$' and e.value ->> 'year' ~ '^\d{4}$'
          and (left(e.value ->> 'end', 4)::integer - (e.value ->> 'year')::integer not in (0, 1)
            or right(e.value ->> 'end', 2)::integer
              > extract(day from (left(e.value ->> 'end', 7) || '-01')::date + interval '1 month - 1 day'))
          then format('end %s does not fit the year %s', e.value ->> 'end', e.value ->> 'year') end),
        (case when e.value -> 'day' = 'true' and not e.value ? 'end' then 'a day needs its end' end),
        (case when (e.value ? 'winners') = (e.value ? 'teams') then 'needs winners or teams' end),
        (case when exists (
          select from jsonb_array_elements(coalesce(e.value -> 'winners', e.value -> 'teams', '[]')) w
          where btrim(w ->> 'name') = '') then 'a winner without a name' end)
      ) f (wrong) where f.wrong is not null;
    return query
      select format('series %s, player %s: fide %s', row_key, p.key, p.value ->> 'fide')
      from jsonb_each(item -> 'players') p where p.value ->> 'fide' !~ '^\d{1,10}$'
      union all
      select format('series %s, player %s: no winner has this name', row_key, p.key)
      from jsonb_each(item -> 'players') p
      where to_jsonb(p.key) not in (select jsonb_path_query(item -> 'editions', '$[*].winners[*].name'))
      union all
      select format('series %s has the same edition twice: %s', row_key, min(e ->> 'year'))
      from jsonb_array_elements(item -> 'editions') e group by e having count(*) > 1
      union all
      select format('series %s is not newest first: %s before %s', row_key, o.this, o.next)
      from (
        select concat_ws(' ', e.value ->> 'year', e.value ->> 'end') as this,
          lead(concat_ws(' ', e.value ->> 'year', e.value ->> 'end')) over w as next,
          (e.value ->> 'year')::numeric as year, lead((e.value ->> 'year')::numeric) over w as next_year,
          e.value ->> 'end' as last, lead(e.value ->> 'end') over w as next_last
        from jsonb_array_elements(item -> 'editions') with ordinality e window w as (order by e.ordinality)
      ) o where o.year < o.next_year or o.year = o.next_year and o.last collate "C" < o.next_last collate "C";
  end loop;

  for row_key, item in select * from jsonb_each(payload -> 'events') loop
    if row_key !~ '^[a-z0-9-]{2,60}$' then return next format('event %L: not a valid key', row_key); end if;
    if item ->> 'position' !~ '^\d{1,6}$' then return next format('event %s: position', row_key); end if;
    if jsonb_array_length(item -> 'tabs') not between 1 and 8 then return next format('event %s: 1 to 8 tabs', row_key); end if;
    for tab_or_name in select * from jsonb_array_elements(item -> 'tabs') loop
      if jsonb_typeof(tab_or_name) <> 'array' then
        return next format('event %s: a tab is a %s', row_key, jsonb_typeof(tab_or_name));
      elsif jsonb_array_length(tab_or_name) <> 3 or jsonb_typeof(tab_or_name -> 0) <> 'string'
         or jsonb_typeof(tab_or_name -> 1) not in ('string', 'null') or jsonb_typeof(tab_or_name -> 2) not in ('string', 'null') then
        return next format('event %s: a tab is [series, speed or null, group or null], not %s', row_key, tab_or_name);
      elsif not payload -> 'series' ? (tab_or_name ->> 0) then
        return next format('event %s shows the list %s, which does not exist', row_key, tab_or_name ->> 0);
      end if;
    end loop;
    for field, tab_or_name in
      select f.name, x from unnest(array['match', 'names']) f (name)
      cross join lateral jsonb_array_elements(coalesce(item -> f.name, '[]')) x
    loop
      if jsonb_typeof(tab_or_name) <> 'string' then
        return next format('event %s: %s holds a %s', row_key, field, jsonb_typeof(tab_or_name));
      elsif field = 'names' and tab_or_name #>> '{}' is distinct from past_winners.normalize(tab_or_name #>> '{}') then
        return next format('event %s: the name %s can never match, normalize it', row_key, tab_or_name);
      elsif field = 'match' then
        begin
          if '' ~ ('^(?:' || (tab_or_name #>> '{}') || ')$') then
            return next format('event %s: the pattern %s matches an empty name', row_key, tab_or_name);
          end if;
        exception when others then
          return next format('event %s: the pattern %s does not compile: %s', row_key, tab_or_name, sqlerrm);
        end;
      end if;
    end loop;
  end loop;

  for row_key, item in select * from jsonb_each(payload -> 'links') loop
    if length(row_key) not between 1 and 300 then return next format('link %L: not a valid key', row_key); end if;
    if btrim(item ->> 'reason') = '' then return next format('link %s needs a reason', row_key); end if;
    if item ->> 'event' is not null and not payload -> 'events' ? (item ->> 'event') then
      return next format('link %s names the event %s, which does not exist', row_key, item ->> 'event');
    elsif item ->> 'tab' is not null and not exists (
      select from jsonb_array_elements(coalesce(payload -> 'events' -> (item ->> 'event') -> 'tabs', '[]')) t
      where jsonb_typeof(t) = 'array' and item ->> 'tab' in (t ->> 1, t ->> 2)
    ) then
      return next format('link %s opens the tab %s, which its event does not have', row_key, item ->> 'tab');
    end if;
  end loop;
end $$;

-- What must not get lost unasked: editions, their winners, tabs and names.
create function past_winners.facts(part text, item jsonb) returns setof text
language sql immutable set search_path = pg_catalog as $$
  select concat_ws(' ', e ->> 'year', e ->> 'label') || w.name
  from jsonb_array_elements(case when part = 'series' then item -> 'editions' end) e
  cross join lateral (
    select '' as name
    union all
    select ': ' || (x ->> 'name') from jsonb_array_elements(coalesce(e -> 'winners', e -> 'teams')) x
  ) w
  union all
  select 'tab ' || (t ->> 0) from jsonb_array_elements(case when part = 'events' then item -> 'tabs' end) t
  union all
  select 'name ' || n from jsonb_array_elements_text(case when part = 'events' then coalesce(item -> 'names', '[]') end) n
  union all
  select 'pattern ' || n from jsonb_array_elements_text(case when part = 'events' then coalesce(item -> 'match', '[]') end) n
$$;

-- Everything else a row says. A change shows it before and after, so that
-- nobody has to guess what a new edition or a player's new entry leaves out.
create function past_winners.details(part text, item jsonb) returns setof text
language sql immutable set search_path = pg_catalog as $$
  select format('%s: %s', f.key, f.value #>> '{}') from jsonb_each(item) f
  where f.key not in ('editions', 'players', 'sources', 'tabs', 'names', 'match', 'position')
  union all
  select format('%s: %s', concat_ws(' ', e ->> 'year', e ->> 'label'), d.said)
  from jsonb_array_elements(case when part = 'series' then item -> 'editions' end) e
  cross join lateral (
    select format('%s %s', f.key, f.value #>> '{}') from jsonb_each(e) f
    where f.key not in ('year', 'label', 'winners', 'teams')
    union all
    select format('%s for %s', x ->> 'name', x ->> 'fed')
    from jsonb_array_elements(coalesce(e -> 'winners', e -> 'teams')) x where x ? 'fed'
  ) d (said)
  union all
  select format('player %s: %s %s', p.key, f.key, f.value #>> '{}')
  from jsonb_each(case when part = 'series' then item -> 'players' end) p cross join lateral jsonb_each(p.value) f
  union all
  select 'source ' || x::text from jsonb_array_elements(case when part = 'series' then item -> 'sources' end) x
$$;

-- What reading sees of a version.
create function past_winners.unpack(payload jsonb) returns void
language plpgsql set search_path = pg_catalog, past_winners, pg_temp as $$
begin
  delete from links l where l.event_key is not null;
  delete from events e where e.slug is not null;
  delete from series s where s.slug is not null;
  insert into series (slug, shown, players)
    select x.key, jsonb_strip_nulls(jsonb_build_object('name', x.value -> 'name', 'own', x.value -> 'own',
      'partial', x.value -> 'partial', 'editions', x.value -> 'editions')), x.value -> 'players'
    from jsonb_each(unpack.payload -> 'series') x where x.value -> 'hidden' is distinct from 'true';
  insert into events (slug, position, section, tabs, patterns, names, need)
    select x.key, (x.value ->> 'position')::integer, x.value ->> 'group', x.value -> 'tabs',
      array(select jsonb_array_elements_text(coalesce(x.value -> 'match', '[]'))),
      array(select jsonb_array_elements_text(coalesce(x.value -> 'names', '[]'))), x.value ->> 'need'
    from jsonb_each(unpack.payload -> 'events') x where x.value -> 'hidden' is distinct from 'true';
  insert into links (event_key, event_slug, tab)
    select x.key, x.value ->> 'event', x.value ->> 'tab' from jsonb_each(unpack.payload -> 'links') x;
end $$;

-- The one place that decides. A dry run answers with the report; a real run
-- refuses with the same problems, or stores the next version and unpacks it.
create function past_winners.accept(
  payload jsonb, base_version bigint, note text, dry_run boolean, allow_remove boolean
) returns jsonb
language plpgsql set search_path = pg_catalog, past_winners, pg_temp as $$
declare
  writing constant boolean := accept.dry_run is false; -- null is a dry run
  newest bigint;
  present jsonb;
  problems jsonb;
  changes jsonb := '[]';
  removes jsonb := '[]';
  moved integer := 0;
  report jsonb;
begin
  if writing then perform pg_advisory_xact_lock(hashtextextended('past_winners.publish', 0)); end if;
  select p.version, p.payload into newest, present from publishes p order by p.version desc limit 1;
  newest := coalesce(newest, 0);
  present := coalesce(present, '{"series": {}, "events": {}, "links": {}}');

  select coalesce(jsonb_agg(f), '[]') into problems from past_winners.faults(accept.payload) f;
  if problems = '[]' then
    select coalesce(jsonb_agg(jsonb_strip_nulls(jsonb_build_object('part', d.part, 'key', d.key, 'op', d.op,
        'fields', d.fields, 'loses', d.loses, 'gains', d.gains, 'before', d.before, 'after', d.after)) order by d.part, d.op, d.key)
        filter (where d.fields is distinct from '["position"]'), '[]'),
      coalesce(jsonb_agg(case when d.op = 'remove' then d.part || ' ' || d.key
        else format('%s %s: %s', d.part, d.key, (select string_agg(l, ', ') from jsonb_array_elements_text(d.loses) l)) end
        order by d.part, d.key) filter (where d.op = 'remove' or d.loses is not null), '[]'),
      count(*) filter (where d.fields = '["position"]')
    into changes, removes, moved
    from (
      select r.part, r.key, case when r.o is null then 'add' when r.n is null then 'remove' else 'change' end as op,
        c.fields, c.loses, c.gains, c.before, c.after
      from (
        select p.part, x.key, jsonb_strip_nulls(x.o) as o, jsonb_strip_nulls(x.n) as n
        from unnest(array['series', 'events', 'links']) p (part)
        cross join lateral (
          select key, o.value as o, n.value as n
          from jsonb_each(present -> p.part) o full join jsonb_each(accept.payload -> p.part) n using (key)) x
      ) r
      left join lateral (
        select
          (select jsonb_agg(k order by k) from (
            select jsonb_object_keys(r.o) union select jsonb_object_keys(r.n)) f (k)
           where r.o -> k is distinct from r.n -> k) as fields,
          (select jsonb_agg(f order by f) from (
            select past_winners.facts(r.part, r.o) except all select past_winners.facts(r.part, r.n)) f (f)) as loses,
          (select jsonb_agg(f order by f) from (
            select past_winners.facts(r.part, r.n) except all select past_winners.facts(r.part, r.o)) f (f)) as gains,
          (select jsonb_agg(f order by f) from (
            select past_winners.details(r.part, r.o) except all select past_winners.details(r.part, r.n)) f (f)) as before,
          (select jsonb_agg(f order by f) from (
            select past_winners.details(r.part, r.n) except all select past_winners.details(r.part, r.o)) f (f)) as after
      ) c on r.o is not null and r.n is not null
      where r.o is distinct from r.n
    ) d;
    if removes <> '[]' and accept.allow_remove is not true then
      problems := problems || jsonb_build_array('something would get lost: allow_remove is needed');
    end if;
  end if;
  if accept.base_version is distinct from newest then
    problems := problems || jsonb_build_array(format('made from version %s, but the newest is %s%s',
      coalesce(accept.base_version::text, 'null'), newest,
      (select ': ' || string_agg(format('%s "%s"', p.version, p.note), ', ' order by p.version)
       from publishes p where p.version > accept.base_version)));
  end if;
  if coalesce(length(btrim(accept.note)), 0) not between 1 and 500 then
    problems := problems || jsonb_build_array('a note of 1 to 500 characters is needed');
  end if;

  report := jsonb_build_object('applied', false, 'newest', newest, 'changes', changes,
    'removes', removes, 'moved', moved, 'problems', problems);
  if not writing then return report; end if;
  if problems <> '[]' then
    raise exception 'refused: %', left((select string_agg(p, '; ') from jsonb_array_elements_text(problems) p), 4000)
      using detail = left(removes::text, 4000);
  end if;
  if changes = '[]' and moved = 0 then
    -- Nothing new to store, but tables somebody touched are put right.
    perform past_winners.unpack(accept.payload);
    return report;
  end if;

  insert into publishes (version, note, report, payload)
    values (newest + 1, btrim(accept.note), report - array['applied', 'problems'], accept.payload);
  perform past_winners.unpack(accept.payload);
  return report || jsonb_build_object('applied', true, 'newest', newest + 1);
end $$;

-- A version with a small correction in it:
-- {"links": {key: {...} or null}, "events": {...}, "series": {slug: {...}}}
-- null takes a row away, a field replaces the field of that row. In a series,
-- "players" adds to what is known of each player, and two lists of editions:
-- "drop": [{year, label, end}] takes the one edition away that fits, and
-- "put": [edition, ...] adds it, or replaces the one of the same year, label
-- and end. With another end it is refused, unless it says which is meant:
-- "instead": the end of the one it replaces (null: it has none), or
-- "beside": true for one more edition in that year.
create function past_winners.patched(patch jsonb, base_version bigint) returns jsonb
language plpgsql set search_path = pg_catalog, past_winners, pg_temp as $$
declare
  result jsonb;
  part text;
  k text;
  item jsonb;
  old jsonb;
  op text;
  edition jsonb;
  instead jsonb;
  beside boolean;
  hits bigint; -- editions of the same year, label and end
  others bigint; -- of the same year and label, with another end
  place bigint;
begin
  -- Exactly the version it names: accept() then refuses it when that is not
  -- the newest. No such version gives null, which accept() refuses too.
  select p.payload into result from publishes p where p.version = patched.base_version;
  if not found then return null; end if;
  if jsonb_typeof(patch) is distinct from 'object' then raise exception 'refused: the patch is not an object'; end if;
  for part, item in select * from jsonb_each(patch) loop
    if part not in ('series', 'events', 'links') or jsonb_typeof(item) <> 'object' then
      raise exception 'refused: unknown or broken part % in the patch', part;
    end if;
  end loop;

  for part, k, item in
    select p.key, r.key, r.value from jsonb_each(patch) p cross join lateral jsonb_each(p.value) r
  loop
    old := result -> part -> k;
    if jsonb_typeof(item) = 'null' then
      if old is null then raise exception 'refused: there is no % % to take away', part, k; end if;
      result := result #- array[part, k];
      continue;
    end if;
    if jsonb_typeof(item) <> 'object' then raise exception 'refused: % % in the patch is not an object', part, k; end if;
    old := coalesce(old, '{}') || (item - case when part = 'series' then array['put', 'drop', 'players'] else '{}' end);
    if part = 'series' then
      foreach op in array array['drop', 'put'] loop
        if not item ? op then continue; end if;
        if jsonb_typeof(item -> op) <> 'array' or jsonb_typeof(coalesce(old -> 'editions', '[]')) <> 'array' then
          raise exception 'refused: % of % is not a list', op, k;
        end if;
        for edition in select * from jsonb_array_elements(item -> op) loop
          if jsonb_typeof(edition) <> 'object' or jsonb_typeof(edition -> 'year') is distinct from 'number' then
            raise exception 'refused: % of % holds something without a year', op, k;
          end if;
          instead := edition -> 'instead';
          beside := edition -> 'beside' = 'true';
          edition := edition - array['instead', 'beside'];
          select count(*) filter (where t.same), min(t.at) filter (where t.same), count(*) filter (where not t.same)
          into hits, place, others from (
            select e.ordinality - 1 as at, case
              when op = 'drop' then not edition ? 'end' or e.value -> 'end' is not distinct from edition -> 'end'
              when instead is not null then coalesce(e.value -> 'end', 'null') = instead
              else e.value -> 'end' is not distinct from edition -> 'end' end as same
            from jsonb_array_elements(coalesce(old -> 'editions', '[]')) with ordinality e
            where e.value -> 'year' = edition -> 'year' and e.value -> 'label' is not distinct from edition -> 'label'
          ) t;
          if hits > 1 or hits = 0 and (op = 'drop' or instead is not null) then
            raise exception 'refused: % editions of % fit %', hits, k, item -> op;
          elsif op = 'put' and beside and hits = 1 then
            raise exception 'refused: % already has this edition, so it cannot stand beside it: %', k, edition;
          elsif op = 'put' and hits = 0 and others > 0 and beside is not true then
            raise exception 'refused: % already has % of % with another end', k, others, edition -> 'year'
              using hint = 'say "instead": the end of the one it replaces, or "beside": true for one more';
          end if;
          if hits = 1 and op = 'put' and instead is null then
            old := jsonb_set(old, array['editions', place::text], edition);
            continue;
          end if;
          if hits = 1 then old := old #- array['editions', place::text]; end if;
          if op = 'drop' then continue; end if;
          -- Newest first: by year, and within a year by the last day.
          select min(e.ordinality) - 1 into place
          from jsonb_array_elements(coalesce(old -> 'editions', '[]')) with ordinality e
          where e.value -> 'year' < edition -> 'year'
            or e.value -> 'year' = edition -> 'year'
              and coalesce(e.value ->> 'end', '') collate "C" <= coalesce(edition ->> 'end', '') collate "C";
          old := case when place is null
            then jsonb_set(old, '{editions}', coalesce(old -> 'editions', '[]') || jsonb_build_array(edition))
            else jsonb_insert(old, array['editions', place::text], edition) end;
        end loop;
      end loop;
      -- Who won nothing any more goes; a misspelled name in the patch stays,
      -- so that faults() names it.
      if jsonb_typeof(coalesce(old -> 'players', '{}')) = 'object' and jsonb_typeof(coalesce(item -> 'players', '{}')) = 'object' then
        old := jsonb_set(old, '{players}', (
          select coalesce(jsonb_object_agg(key, case
            when jsonb_typeof(n.value) = 'object' then jsonb_strip_nulls(coalesce(o.value, '{}') || n.value)
            else coalesce(n.value, o.value) end), '{}')
          from jsonb_each(coalesce(old -> 'players', '{}')) o
          full join jsonb_each(coalesce(item -> 'players', '{}')) n using (key)
          where n.value is not null
            or to_jsonb(key) in (select jsonb_path_query(old -> 'editions', '$[*].winners[*].name'))));
      elsif item ? 'players' then
        old := jsonb_set(old, '{players}', item -> 'players');
      end if;
    end if;
    result := jsonb_set(result, array[part, k], old);
  end loop;
  return result;
end $$;

-- The three ways to write. All go through past_winners.accept(), all are a
-- dry run unless dry_run is false, and all name the version they were made
-- from: when another one came in between, they are refused.

-- A complete payload.
create function public.past_winners_publish(
  payload jsonb, base_version bigint, note text, dry_run boolean default true, allow_remove boolean default false
) returns jsonb
language sql security definer set search_path = pg_catalog, pg_temp as $$
  select past_winners.accept(payload, base_version, note, dry_run, allow_remove)
$$;

-- A small correction of the version it names, which must be the newest.
create function public.past_winners_patch(
  patch jsonb, base_version bigint, note text, dry_run boolean default true, allow_remove boolean default false
) returns jsonb
language sql security definer set search_path = pg_catalog, pg_temp as $$
  select past_winners.accept(past_winners.patched(patch, base_version), base_version, note, dry_run, allow_remove)
$$;

-- An earlier version once more, as the next one.
create function public.past_winners_restore(
  version bigint, base_version bigint, note text, dry_run boolean default true, allow_remove boolean default false
) returns jsonb
language sql security definer set search_path = pg_catalog, pg_temp as $$
  select past_winners.accept(
    (select p.payload from past_winners.publishes p where p.version = past_winners_restore.version),
    base_version, note, dry_run, allow_remove)
$$;

revoke all on function public.past_winners_publish(jsonb, bigint, text, boolean, boolean) from public, anon, authenticated;
revoke all on function public.past_winners_patch(jsonb, bigint, text, boolean, boolean) from public, anon, authenticated;
revoke all on function public.past_winners_restore(bigint, bigint, text, boolean, boolean) from public, anon, authenticated;
grant execute on function public.past_winners_publish(jsonb, bigint, text, boolean, boolean) to service_role;
grant execute on function public.past_winners_patch(jsonb, bigint, text, boolean, boolean) to service_role;
grant execute on function public.past_winners_restore(bigint, bigint, text, boolean, boolean) to service_role;
revoke all on all functions in schema past_winners from public, anon, authenticated;
