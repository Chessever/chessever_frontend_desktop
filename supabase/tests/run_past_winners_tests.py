#!/usr/bin/env python3
"""Test the past winners migration on an isolated Unix-socket PostgreSQL.

    python3 supabase/tests/run_past_winners_tests.py [events.json [answers.json]]

Never connects to a configured database. With a JSON list of real events
([{id, name, tours: [name]}]) it also checks every name against the rules the
app has built in and prints the plan of the read.
"""
import json
import os
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'tool/past_winners'))
sys.dont_write_bytecode = True
import build  # noqa: E402

BIN = Path(shutil.which('initdb') or '/opt/homebrew/opt/postgresql@16/bin/initdb').parent
MIGRATION = ROOT / 'supabase/migrations/20261225140000_past_winners.sql'
SETUP = """
create role anon nologin; create role authenticated nologin; create role service_role nologin bypassrls;
create table public.group_broadcasts (id text primary key, name text not null);
create table public.tours (id text primary key, name text not null, group_broadcast_id text references group_broadcasts (id));
create index on public.tours (group_broadcast_id);
"""


def quoted(value):
    return "'" + value.replace("'", "''") + "'"


def main():
    folder = Path(tempfile.mkdtemp(prefix='pw-', dir='/tmp'))
    env = {'PATH': os.environ['PATH'], 'LC_ALL': 'en_US.UTF-8', 'LANG': 'en_US.UTF-8', 'PGOPTIONS': ''}
    data, log = folder / 'data', folder / 'log'
    subprocess.run([BIN / 'initdb', '-D', data, '-U', 'postgres', '-A', 'trust', '-E', 'UTF8', '--no-sync'],
                   check=True, env=env, stdout=subprocess.DEVNULL)
    subprocess.run([BIN / 'pg_ctl', '-D', data, '-l', log, '-w', '-o', f"-k {folder} -c listen_addresses='' -c fsync=off", 'start'],
                   check=True, env=env, stdout=subprocess.DEVNULL)
    psql = [str(BIN / 'psql'), '-X', '-v', 'ON_ERROR_STOP=1', '-h', str(folder), '-U', 'postgres', '-d', 'postgres', '-Atq']

    def sql(text, plan=False):
        done = subprocess.run(psql, input=text, env=env, text=True, capture_output=True)
        if done.returncode:
            raise SystemExit(done.stderr)
        return done.stderr if plan else done.stdout.strip()

    def refused(text, words):
        done = subprocess.run(psql, input=text, env=env, text=True, capture_output=True)
        assert done.returncode and words in done.stderr, (words, done.stdout[:300], done.stderr[:300])

    def read(event, titles=()):
        array = 'array[' + ','.join(map(quoted, titles)) + ']::text[]'
        out = sql(f"set role anon; select public.event_past_winners({quoted(event)}, {array});")
        return json.loads(out) if out else None

    def publish(load, note, **flags):
        (folder / 'load.json').write_text(json.dumps(load, ensure_ascii=False), encoding='utf-8')
        extra = ''.join(f', {name} => {str(value).lower()}' for name, value in flags.items())
        return (f"\\set load `cat {folder}/load.json`\nset role service_role; "
                f"select public.past_winners_publish(:'load'::jsonb, {quoted(note)}{extra});")

    try:
        sql(SETUP)
        sql('begin;' + MIGRATION.read_text(encoding='utf-8') + 'commit;')
        checks(sql, refused, read, publish)
        if len(sys.argv) > 1:
            real(sql, read, json.loads(Path(sys.argv[1]).read_text(encoding='utf-8')), folder)
        print('all checks passed')
    finally:
        subprocess.run([BIN / 'pg_ctl', '-D', data, '-m', 'immediate', 'stop'], env=env, stdout=subprocess.DEVNULL)
        shutil.rmtree(folder, ignore_errors=True)


def checks(sql, refused, read, publish):
    sql("""insert into group_broadcasts values
      ('wrb', 'FIDE World Rapid & Blitz Championships 2026'), ('odd', 'Istanbul Festival Main Event'),
      ('youth', 'Austrian Championships 2025'), ('none', 'Tata Steel Chess 2026');
      insert into tours values ('a', 'World Rapid | Rapid | Open', 'wrb'), ('b', 'Austrian Championships 2025 | U16-Girls', 'youth'),
      ('c', 'Austrian Championships 2025 | U18 Open', 'youth'), ('d', 'Tata Steel Chess 2026 | Masters', 'none');""")
    load = build.payload()
    preview = json.loads(sql(publish(load, 'first')))
    assert not preview['applied'] and len(preview['changes']) == len(load['series']) + len(load['events'])
    assert sql('select count(*) from past_winners.series') == '0', 'a dry run writes nothing'
    first = json.loads(sql(publish(load, 'first', dry_run=False)))
    assert first['applied'] and not json.loads(sql(publish(load, 'again')))['changes'], 'a second publish changes nothing'

    # The rules, by the name we store and by the title the page shows.
    seen = read('wrb')
    assert [tab[0] for tab in seen['tabs']] == ['rapid', 'blitz', 'wrapid', 'wblitz'] and 'Magnus Carlsen' in seen['players']
    assert 'sources' not in json.dumps(seen) and 'http' not in json.dumps(seen), 'sources stay on the server'
    assert read('calendar~fide-24210', ['Tata Steel Chess India 2027'])['event'] == 'tata-steel-india'
    assert read('odd') == {'v': 1, 'none': True} and read('youth')['none'], 'unknown and youth events show none'
    assert read('unknown') == {'v': 1, 'none': True}

    # The link wins over the name; without an event it says none.
    sql("""insert into past_winners.links (event_key, event_slug, tab, reason) values
      ('odd', 'olympiad', 'Women', 'test'), ('none', null, null, 'test'), ('youth', 'biel', null, 'test');""")
    assert read('odd')['event'] == 'olympiad' and read('odd')['tab'] == 'Women'
    assert read('none') == {'v': 1, 'none': True} and read('youth')['event'] == 'biel'
    refused("insert into past_winners.links (event_key, event_slug, reason) values ('x', 'nothing', 'test')", 'links_event_slug_fkey')

    # Nobody but the service role writes, and nobody reads the tables.
    for role in ('anon', 'authenticated'):
        refused(f'set role {role}; select * from past_winners.series', 'permission denied')
        refused(f"set role {role}; insert into past_winners.links values ('y', null, null, 'x')", 'permission denied')
        refused(f"set role {role}; select public.past_winners_publish('{{}}', 'x')", 'permission denied')
        refused(f'set role {role}; select public.past_winners_undo(1)', 'permission denied')

    # An unpublished series disappears, a hidden event shows none.
    sql("update past_winners.series set published = false where slug = 'woly'")
    assert [tab[0] for tab in read('odd')['tabs']] == ['oly']
    sql("update past_winners.series set published = true where slug = 'woly'")

    # A correction, a lost edition, a removal, and the way back.
    before = read('wrb')
    changed = json.loads(json.dumps(load))
    rapid = next(item for item in changed['series'] if item['slug'] == 'rapid')
    rapid['doc']['editions'].insert(0, {'year': 2026, 'end': '2026-12-28', 'winners': [{'name': 'Magnus Carlsen', 'fed': 'NOR'}]})
    sql("update past_winners.series set name = 'By hand' where slug = 'blitz'")
    refused(publish(changed, 'x', dry_run=False), 'changed by another hand')
    assert json.loads(sql(publish(changed, 'x')))['other_hand'] == ['series blitz']
    sql(publish(load, 'take the hand change back', dry_run=False, overwrite=True))
    result = json.loads(sql(publish(changed, 'rapid 2026', dry_run=False)))
    assert [(c['op'], c['key']) for c in result['changes']] == [('change', 'rapid')], result['changes']
    assert read('wrb')['series']['rapid']['editions'][0]['year'] == 2026
    lost = json.loads(json.dumps(changed))
    del next(item for item in lost['series'] if item['slug'] == 'blitz')['doc']['editions'][3]
    refused(publish(lost, 'x', dry_run=False), 'this would remove')
    gone = json.loads(json.dumps(changed))
    gone['events'] = [item for item in gone['events'] if item['slug'] != 'hastings']
    gone['series'] = [item for item in gone['series'] if item['slug'] != 'hastings']
    refused(publish(gone, 'x', dry_run=False), 'this would remove')
    away = json.loads(sql(publish(gone, 'without hastings', dry_run=False, allow_remove=True)))['publish']
    assert sql("select count(*) from past_winners.series where slug = 'hastings'") == '0'
    refused(f"set role service_role; select public.past_winners_undo({away - 1})", 'only the newest')
    sql(f'set role service_role; select public.past_winners_undo({away});')
    assert sql("select count(*) from past_winners.series where slug = 'hastings'") == '1'
    sql(f"set role service_role; select public.past_winners_undo({result['publish']});")
    assert read('wrb') == before, 'undo gives the earlier answer back'
    assert sql("select count(*) >= 2 from past_winners.revisions where relation = 'series' and key = 'rapid'") == 't'
    broken = json.loads(json.dumps(load))
    broken['events'][0]['patterns'] = ['(']
    refused(publish(broken, 'x', dry_run=False), 'invalid regular expression')
    assert not json.loads(sql(publish(load, 'same')))['changes'], 'the tables and the server agree again'


def real(sql, read, events, folder):
    """Every real name gets the same answer from the server as from the app's own rules."""
    sql('truncate group_broadcasts cascade; truncate past_winners.links;')
    rows = [(e['id'], e['name']) for e in events]
    tours = [(f"{e['id']}#{i}", name, e['id']) for e in events for i, name in enumerate(e.get('tours', []))]
    for table, data in (('group_broadcasts', rows), ('tours', tours)):
        path = folder / f'{table}.sql'
        path.write_text(f'insert into {table} values ' + ',\n'.join('(' + ','.join(map(quoted, row)) + ')' for row in data) + ';')
        sql(path.read_text())
    sql('analyze')
    expected = {e['id']: e.get('rule') for e in events}
    got = json.loads(sql("select jsonb_object_agg(id, coalesce(public.event_past_winners(id) ->> 'event', '')) from group_broadcasts"))
    wrong = {id: (expected[id], got[id]) for id in expected if (expected[id] or '') != got[id]}
    print(len(expected), 'real events;', sum(1 for v in got.values() if v), 'with winners; different from the app:', len(wrong), list(wrong.items())[:8])
    names = json.loads(sql('select jsonb_object_agg(name, past_winners.normalize(name)) from group_broadcasts'))
    print('names normalized differently from build.py:', [n for n, v in names.items() if build.normalize(n) != v][:8])
    if len(sys.argv) > 2:  # every answer, to compare with what the app has built in
        Path(sys.argv[2]).write_text(sql("select jsonb_object_agg(id, public.event_past_winners(id)) from group_broadcasts"), encoding='utf-8')
    some = next(id for id, v in got.items() if v == 'world-rapid-blitz')
    print(sql(f"explain (analyze, buffers, costs off) select public.event_past_winners({quoted(some)})"))
    print(sql("load 'auto_explain'; set auto_explain.log_min_duration = 0; set auto_explain.log_nested_statements = on; "
              f"set auto_explain.log_analyze = on; set client_min_messages = log; select length(public.event_past_winners({quoted(some)})::text)", plan=True))
    sizes = sql("select percentile_disc(array[0.5, 0.9, 1]) within group (order by length(public.event_past_winners(id)::text)) from group_broadcasts where id in (select id from group_broadcasts order by id limit 6000)")
    print('answer size in bytes, median, 90 %, largest:', sizes)


if __name__ == '__main__':
    main()
