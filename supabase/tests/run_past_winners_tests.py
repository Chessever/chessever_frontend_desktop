#!/usr/bin/env python3
"""Test the past winners migration on an isolated Unix-socket PostgreSQL.

    python3 supabase/tests/run_past_winners_tests.py [events.json [answers.json]]

Never connects to a configured database. With a JSON list of real events
([{id, name, tours: [name]}]) it also checks every name against the rules the
app has built in and prints the plan of the read.

PG_BIN chooses another PostgreSQL (production is 15). PG_PRELOAD loads a
library in every session, such as safeupdate, which the API role has.
"""
import copy
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'tool/past_winners'))
sys.dont_write_bytecode = True
import build  # noqa: E402

BIN = Path(os.environ.get('PG_BIN') or Path(shutil.which('initdb') or '/opt/homebrew/opt/postgresql@16/bin/initdb').parent)
MIGRATION = ROOT / 'supabase/migrations/20261225140000_past_winners.sql'
ROLLBACK = ROOT / 'supabase/deployment/past_winners_rollback.sql'
SETUP = """
create role anon nologin; create role authenticated nologin; create role service_role nologin bypassrls;
alter default privileges in schema public grant execute on functions to anon, authenticated, service_role;
create table public.group_broadcasts (id text primary key, name text not null);
create table public.tours (id text primary key, name text not null, group_broadcast_id text references group_broadcasts (id));
create index on public.tours (group_broadcast_id) where group_broadcast_id is not null;
"""
NONE = {'v': 1, 'none': True}


def quoted(value):
    return "'" + value.replace("'", "''") + "'"


class Database:
    def __init__(self, folder):
        self.folder = folder
        self.calls = 0
        self.env = {'PATH': os.environ['PATH'], 'LC_ALL': 'en_US.UTF-8', 'LANG': 'en_US.UTF-8'}
        preload = os.environ.get('PG_PRELOAD')
        options = f"-k {folder} -c listen_addresses='' -c fsync=off" + (f' -c session_preload_libraries={preload}' if preload else '')
        subprocess.run([BIN / 'initdb', '-D', folder / 'data', '-U', 'postgres', '-A', 'trust', '-E', 'UTF8', '--no-sync'],
                       check=True, env=self.env, stdout=subprocess.DEVNULL)
        subprocess.run([BIN / 'pg_ctl', '-D', folder / 'data', '-l', folder / 'log', '-w', '-o', options, 'start'],
                       check=True, env=self.env, stdout=subprocess.DEVNULL)
        self.psql = [str(BIN / 'psql'), '-X', '-v', 'ON_ERROR_STOP=1', '-h', str(folder), '-U', 'postgres', '-d', 'postgres', '-Atq']

    def stop(self):
        subprocess.run([BIN / 'pg_ctl', '-D', self.folder / 'data', '-m', 'immediate', 'stop'], env=self.env, stdout=subprocess.DEVNULL)

    def run(self, text):
        return subprocess.run(self.psql, input=text, env=self.env, text=True, capture_output=True)

    def sql(self, text):
        done = self.run(text)
        assert not done.returncode, done.stderr[:2000]
        return done.stdout.strip()

    def refused(self, text, words):
        done = self.run(text)
        assert done.returncode and words in done.stderr, (words, done.stdout[:300], done.stderr[:600])

    def read(self, event, titles=()):
        array = 'array[' + ','.join(map(quoted, titles)) + ']::text[]'
        out = self.sql(f"set role anon; select public.event_past_winners({quoted(event)}, {array});")
        return json.loads(out) if out else None

    def call(self, function, content, base, note='test', **flags):
        """One of the write functions, as the service role calls it."""
        if isinstance(content, int):
            head, value = '', str(content)
        else:
            self.calls += 1
            path = self.folder / f'{self.calls}.json'
            path.write_text(json.dumps(content, ensure_ascii=False), encoding='utf-8')
            head, value = f'\\set load `cat {path}`\n', ":'load'::jsonb"
        extra = ''.join(f", {name} => {'null' if value is None else str(value).lower()}" for name, value in flags.items())
        return f'{head}set role service_role; select public.past_winners_{function}({value}, {base}, {quoted(note)}{extra});'

    def report(self, *args, **flags):
        return json.loads(self.sql(self.call(*args, **flags)))

    def both(self, function, content, base, words, **flags):
        """A dry run names the problem, a real run refuses with it, and nothing is stored."""
        before = self.state()
        said = '; '.join(self.report(function, content, base, **flags)['problems'])
        assert words in said, (words, said[:600])
        self.refused(self.call(function, content, base, dry_run=False, **flags), words)
        assert self.state() == before

    def state(self):
        return self.sql("""select md5(concat(
          (select string_agg(x::text, '' order by version) from past_winners.publishes x),
          (select string_agg(x::text, '' order by slug) from past_winners.series x),
          (select string_agg(x::text, '' order by slug) from past_winners.events x),
          (select string_agg(x::text, '' order by event_key) from past_winners.links x)))""")

    def tables(self):
        """What reading sees, whatever the version."""
        return self.sql("""select md5(concat(
          (select string_agg(x::text, '' order by slug) from past_winners.series x),
          (select string_agg(x::text, '' order by slug) from past_winners.events x),
          (select string_agg(x::text, '' order by event_key) from past_winners.links x)))""")


def main():
    # The API role may not update or delete without WHERE.
    for text in re.split(r';', re.sub(r'--.*', '', MIGRATION.read_text(encoding='utf-8'))):
        words = text.split()
        if words and words[0] in ('update', 'delete'):
            assert 'where' in words, text
    folder = Path(tempfile.mkdtemp(prefix='pw-', dir='/tmp'))
    db = Database(folder)
    try:
        print(db.sql('select version()').split(' on ')[0])
        db.sql(SETUP)
        db.sql('begin;' + MIGRATION.read_text(encoding='utf-8') + 'commit;')
        load = build.payload()
        reading(db, load)
        writing(db, load)
        shapes(db, load)
        access(db)
        at_once(db, load)
        if len(sys.argv) > 1:
            real(db, load, json.loads(Path(sys.argv[1]).read_text(encoding='utf-8')))
        db.sql(ROLLBACK.read_text(encoding='utf-8'))
        assert db.sql("select count(*) from pg_proc where proname like '%past_winners%'") == '0'
        db.sql('begin;' + MIGRATION.read_text(encoding='utf-8') + 'commit;')
        print('all checks passed')
    finally:
        db.stop()
        shutil.rmtree(folder, ignore_errors=True)


def reading(db, load):
    db.sql("""insert into group_broadcasts values
      ('wrb', 'FIDE World Rapid & Blitz Championships 2026'), ('odd', 'Istanbul Festival Main Event'),
      ('youth', 'Austrian Championships 2025'), ('none', 'Tata Steel Chess 2026');
      insert into tours values ('a', 'World Rapid | Rapid | Open', 'wrb'), ('b', 'Austrian Championships 2025 | U16-Girls', 'youth'),
      ('c', 'Austrian Championships 2025 | U18 Open', 'youth'), ('d', 'Tata Steel Chess 2026 | Masters', 'none');""")
    assert db.read('wrb') is None, 'before the first version the client uses its own lists'
    first = db.report('publish', load, 0)
    assert not first['applied'] and not first['problems'], first['problems']
    assert len(first['changes']) == len(load['series']) + len(load['events'])
    assert db.sql('select count(*) from past_winners.publishes') == '0', 'a dry run writes nothing'
    assert db.report('publish', load, 0, dry_run=False)['newest'] == 1

    seen = db.read('wrb')
    assert [tab[0] for tab in seen['tabs']] == ['rapid', 'blitz', 'wrapid', 'wblitz'] and 'Magnus Carlsen' in seen['players']
    assert 'sources' not in json.dumps(seen) and 'http' not in json.dumps(seen), 'sources stay on the server'
    assert db.read('calendar~fide-24210', ['Tata Steel Chess India 2027'])['event'] == 'tata-steel-india'
    assert db.read('odd') == NONE and db.read('unknown') == NONE and db.read('') is None

    # Youth: the stored sections decide. A title may say U20: the World Junior.
    assert db.read('youth') == NONE and db.read('youth', ['Austrian Championships 2025']) == NONE
    assert db.read('calendar~x', ['Austrian Championships 2025'])['event'] == 'austrian-championship'
    assert db.read('calendar~x', ['Austrian Championships 2025 U16']) == NONE
    assert db.read('calendar~x', ['FIDE World Junior U20 Championships 2027'])['event'] == 'world-junior'

    # The link wins over the name; without an event it says none.
    links = {'links': {
        'odd': {'event': 'olympiad', 'tab': 'Women', 'reason': 'test'}, 'none': {'event': None, 'reason': 'test'},
        'youth': {'event': 'biel', 'reason': 'test'}}}
    assert db.report('patch', links, 1, dry_run=False)['applied']
    odd = db.read('odd')
    assert odd['event'] == 'olympiad' and odd['tab'] == 'Women' and odd['linked'] is True and 'linked' not in seen
    assert db.read('youth')['event'] == 'biel'
    assert db.read('none', ['Tata Steel Chess 2026', '2', '3', '4', '5', '6']) == NONE, 'an explicit none holds with any number of titles'

    # A hidden list disappears, and with it the tab that was to open first.
    assert db.report('patch', {'series': {'woly': {'hidden': True}}}, 2, dry_run=False)['changes'][0]['fields'] == ['hidden']
    odd = db.read('odd')
    assert [tab[0] for tab in odd['tabs']] == ['oly'] and 'tab' not in odd
    assert db.report('patch', {'events': {'olympiad': {'hidden': True}}}, 3, dry_run=False)['applied']
    assert db.read('odd') == NONE and db.read('x', ['Chess Olympiad 2026']) == NONE


def writing(db, load):
    newest = 4
    before = db.tables()
    # Version 1 again, two and more steps back: complete, not row by row.
    db.both('restore', 1, newest, 'allow_remove')
    report = db.report('restore', 1, newest, dry_run=False, allow_remove=True)
    assert report['applied'] and report['removes'] == ['links none', 'links odd', 'links youth'], report['removes']
    assert db.read('none')['event'] == 'tata-steel'
    assert db.report('restore', 4, 5, dry_run=False, allow_remove=True)['newest'] == 6 and db.tables() == before
    db.both('restore', 99, 6, 'there is no such version')
    # The files have no links, so a publish of them would take the links away.
    db.both('publish', load, 6, 'allow_remove')
    full = db.report('publish', load, 6, dry_run=False, allow_remove=True)
    assert full['newest'] == 7
    again = db.report('publish', load, 7, dry_run=False)
    assert not again['applied'] and not again['changes'] and db.sql('select max(version) from past_winners.publishes') == '7'

    # Made from an older version: refused, and it says what came in between.
    db.both('publish', load, 5, 'made from version 5, but the newest is 7: 6 "test", 7 "test"')
    db.both('publish', load, 'null', 'made from version null')
    db.both('publish', load, 7, 'a note', note=' ')
    # Flags sent as null are the safe side.
    changed = copy.deepcopy(load)
    changed['series']['biel']['name'] = 'Biel, new'
    assert not db.report('publish', changed, 7, dry_run=None)['applied'], 'a null dry_run is a dry run'
    del changed['series']['biel']['editions'][3]
    db.both('publish', changed, 7, 'allow_remove', allow_remove=None)

    # A new winner on Monday evening, without a deploy.
    was = db.read('wrb')
    new = {'year': 2026, 'end': '2026-12-28', 'city': 'Istanbul', 'winners': [{'name': 'New Winner', 'fed': 'NOR'}]}
    rapid = {'series': {'rapid': {'put': [new], 'players': {'New Winner': {'profile': 'Winner, New', 'fide': 123}}}}}
    report = db.report('patch', rapid, 7, 'World Rapid 2026')
    assert report['changes'][0]['gains'] == ['2026', '2026: New Winner'] and not report['removes'], report
    assert db.report('patch', rapid, 7, 'World Rapid 2026', dry_run=False)['newest'] == 8
    now = db.read('wrb')
    assert now['series']['rapid']['editions'][0] == new and now['players']['New Winner']['fide'] == 123
    assert now['series']['rapid']['editions'][1:] == was['series']['rapid']['editions'] and 'Magnus Carlsen' in now['players']
    # A wrong winner corrected in place names who disappears.
    right = {'series': {'rapid': {'put': [{**new, 'winners': [{'name': 'Right Winner'}]}]}}}
    db.both('patch', right, 8, 'allow_remove')
    fixed = db.report('patch', right, 8, dry_run=False, allow_remove=True)
    assert fixed['removes'] == ['series rapid: 2026: New Winner'], fixed['removes']
    drop = {'series': {'rapid': {'drop': [{'year': 2026}]}}}
    assert db.report('patch', drop, 9, dry_run=False, allow_remove=True)['applied']
    after = db.read('wrb')
    assert after['series'] == was['series'], 'put and drop leave the other editions alone'
    twice, year = next(
        (slug, year) for slug, row in load['series'].items() for year in {e['year'] for e in row['editions']}
        if sum(e['year'] == year and 'label' not in e for e in row['editions']) == 2)
    # The end tells editions of one year apart, so a new end needs a word.
    early = {**new, 'end': '2026-12-27', 'winners': [{'name': 'Magnus Carlsen', 'fed': 'NOR'}]}
    late = {**early, 'end': '2026-12-28'}
    ends = lambda: [(e['year'], e.get('end')) for e in db.read('wrb')['series']['rapid']['editions'][:3]]
    put = lambda edition: {'series': {'rapid': {'put': [edition]}}}
    db.sql(db.call('patch', put(early), 10, dry_run=False))
    db.refused(db.call('patch', put(late), 11, dry_run=False), 'already has 1 of 2026 with another end')
    db.refused(db.call('patch', put({**late, 'instead': '2026-12-26'}), 11), '0 editions of rapid fit')
    report = db.report('patch', put({**late, 'instead': '2026-12-27'}), 11, dry_run=False)
    assert report['changes'][0]['before'] == ['2026: end 2026-12-27'] and report['changes'][0]['after'] == ['2026: end 2026-12-28'], report
    assert ends()[:2] == [(2026, '2026-12-28'), (2025, None)] and '"instead"' not in json.dumps(db.read('wrb'))
    db.refused(db.call('patch', put({**late, 'beside': True}), 12), 'cannot stand beside')
    db.sql(db.call('patch', put({**early, 'end': '2026-06-01', 'beside': True}), 12, dry_run=False))
    assert ends() == [(2026, '2026-12-28'), (2026, '2026-06-01'), (2025, None)]
    # By year first: a winter event ends in the year after its own.
    winter = {'year': 2025, 'end': '2026-01-05', 'winners': [{'name': 'Magnus Carlsen'}], 'instead': None}
    db.sql(db.call('patch', put(winter), 13, dry_run=False))
    assert ends() == [(2026, '2026-12-28'), (2026, '2026-06-01'), (2025, '2026-01-05')]
    # What a change leaves out is shown, and a player keeps what is known.
    report = db.report('patch', {'series': {'rapid': {'put': [{'year': 2026, 'end': '2026-12-28', 'winners': [{'name': 'Magnus Carlsen'}]}],
                                                      'players': {'Magnus Carlsen': {'title': 'WGM', 'photo': None}}}}}, 14)
    assert set(report['changes'][0]['before']) == {
        '2026: Magnus Carlsen for NOR', '2026: city Istanbul', 'player Magnus Carlsen: photo fide',
        'player Magnus Carlsen: title GM'}, report['changes'][0]['before']
    assert report['changes'][0]['after'] == ['player Magnus Carlsen: title WGM']
    db.both('patch', {'series': {'rapid': {'players': {'Magnus Carlson': {'fide': 5}}}}}, 14, 'Magnus Carlson: no winner has this name')
    db.both('patch', {'series': {'rapid': {'name': 'X'}}}, 3, 'made from version 3, but the newest is 14')
    db.both('patch', {'series': {'rapid': {'name': 'X'}}}, 15, 'there is no such version')
    db.sql(db.call('restore', 10, 14, dry_run=False, allow_remove=True))
    assert db.report('restore', 10, 15)['changes'] == []
    # Tables somebody emptied by hand are put right by the same content.
    whole = db.tables()
    db.sql('truncate past_winners.series')
    assert not db.report('restore', 15, 15, dry_run=False)['applied'] and db.tables() == whole
    for patch, words in (
        (drop, '0 editions of rapid fit'), ({'series': {'nope': None}}, 'no series nope to take away'),
        ({'serie': {}}, 'unknown or broken part'), ([], 'the patch is not an object'),
        ({'series': {twice: {'put': [{'year': year, 'winners': []}]}}}, f'2 editions of {twice} fit'),
    ):
        db.refused(db.call('patch', patch, 15), words)

    # Losses of every kind are named and need the flag.
    lost = copy.deepcopy(load)
    lost['series']['oly']['editions'][2]['teams'] = [{'name': 'Nobody'}]
    lost['events']['world-rapid-blitz']['tabs'].pop()
    lost['events']['ownsixdays']['names'].pop()
    del lost['series']['hastings'], lost['events']['hastings']
    report = db.report('publish', lost, 15)
    text = ' | '.join(report['removes'])
    for words in ('series hastings', 'events hastings', 'tab wblitz', 'events ownsixdays: name ', 'series oly: 20'):
        assert words in text, (words, text)
    db.both('publish', lost, 15, 'allow_remove')
    # A new event at the top moves the others: said once, not for each.
    first = copy.deepcopy(load)
    for event in first['events'].values():
        event['position'] += 1
    first['events'] = {'new-one': {'position': 0, 'tabs': [['biel', None, None]], 'match': ['brand new open']}, **first['events']}
    report = db.report('publish', first, 15)
    assert [(c['key'], c['op']) for c in report['changes']] == [('new-one', 'add')], report['changes']
    assert report['moved'] == len(load['events'])
    db.sql(db.call('publish', load, 15, dry_run=False, allow_remove=True))


def shapes(db, load):
    """No row that gets in can break an answer; a dry run says so like a real run."""
    newest = int(db.sql('select max(version) from past_winners.publishes'))

    def bad(words, change):
        broken = copy.deepcopy(load)
        change(broken)
        db.both('publish', broken, newest, words, allow_remove=True)

    series, events = 'biel', 'biel'
    bad('links is missing', lambda p: p.pop('links'))
    bad('unknown part', lambda p: p.update(extra={}))
    bad('series or events are empty', lambda p: p.update(events={}))
    bad('editions is missing', lambda p: p['series'][series].pop('editions'))
    bad('unknown field edition', lambda p: p['series'][series].update(edition=[]))
    bad('has no editions', lambda p: p['series'][series].update(editions=[]))
    bad('series biel is not an object', lambda p: p['series'].update(biel='text'))
    bad('series biel is not an object', lambda p: p['series'].update(biel=None))
    bad('edition 1: year is a string', lambda p: p['series'][series]['editions'][0].update(year='2026'))
    bad('edition 1: year 20260', lambda p: p['series'][series]['editions'][0].update(year=20260))
    bad('edition 1: needs winners or teams', lambda p: p['series'][series]['editions'][0].pop('winners'))
    bad('is not newest first', lambda p: p['series'][series]['editions'].reverse())
    bad('the same edition twice', lambda p: p['series'][series]['editions'].insert(0, p['series'][series]['editions'][0]))
    bad('does not fit the year', lambda p: p['series'][series]['editions'][0].update(end='2062-02-11'))
    bad('does not fit the year', lambda p: p['series'][series]['editions'][0].update(end=f"{p['series'][series]['editions'][0]['year']}-02-31"))
    bad('no winner has this name', lambda p: p['series'][series]['players'].update({'Nobody': {}}))
    bad('end 28.12.2026', lambda p: p['series'][series]['editions'][0].update(end='28.12.2026'))
    bad('winner: name is missing', lambda p: p['series'][series]['editions'][0].update(winners=[{}]))
    bad('fide is a string', lambda p: next(iter(p['series'][series]['players'].values())).update(fide='12'))
    bad('not a valid key', lambda p: p['series'].update(AA_x=p['series'][series]))
    bad('shows the list nope', lambda p: p['events'][events].update(tabs=[['nope', None, None]]))
    bad('a tab is a string', lambda p: p['events'][events].update(tabs=['biel']))
    bad('a tab is [series', lambda p: p['events'][events].update(tabs=[['biel']]))
    bad('does not compile', lambda p: p['events'][events].update(match=['(']))
    bad('matches an empty name', lambda p: p['events'][events].update(match=['.*']))
    bad('can never match', lambda p: p['events'][events].update(names=['Biel 2026']))
    bad('position is a string', lambda p: p['events'][events].update(position='1'))
    bad('which does not exist', lambda p: p['links'].update(x={'event': 'nope', 'reason': 'x'}))
    bad('event is missing', lambda p: p['links'].update(x={'reason': 'x'}))
    bad('needs a reason', lambda p: p['links'].update(x={'event': None, 'reason': ' '}))
    bad('opens the tab Women', lambda p: p['links'].update(x={'event': 'biel', 'tab': 'Women', 'reason': 'x'}))
    for payload in ('text', [], None, 3):
        text = json.dumps(payload)
        db.refused(f"set role service_role; select public.past_winners_publish('{text}'::jsonb, {newest}, 'x', false)", 'not an object')
    # Two calls in one transaction, as an editor may do it.
    db.sql('begin;' + db.call('publish', load, newest) + db.call('publish', load, newest) + 'commit;')


def access(db):
    """Nobody but the service role writes, nobody reads the tables, and not even it writes them directly."""
    for role in ('anon', 'authenticated', 'service_role'):
        for table in ('publishes', 'series', 'events', 'links'):
            db.refused(f'set role {role}; select * from past_winners.{table}', 'permission denied')
        db.refused(f"set role {role}; insert into past_winners.links values ('y', null, null)", 'permission denied')
        db.refused(f"set role {role}; select past_winners.accept('{{}}', 0, 'x', false, true)", 'permission denied')
    for role in ('anon', 'authenticated'):
        db.refused(f"set role {role}; select public.past_winners_publish('{{}}', 0, 'x')", 'permission denied')
        db.refused(f"set role {role}; select public.past_winners_patch('{{}}', 0, 'x')", 'permission denied')
        db.refused(f"set role {role}; select public.past_winners_restore(1, 0, 'x')", 'permission denied')


def at_once(db, load):
    """Two people publish from the same version: the second is refused, not merged."""
    newest = int(db.sql('select max(version) from past_winners.publishes'))
    one = db.call('patch', {'series': {'biel': {'name': 'One'}}}, newest, dry_run=False)
    two = db.call('patch', {'series': {'biel': {'name': 'Two'}}}, newest, dry_run=False)
    slow = subprocess.Popen(db.psql, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, env=db.env, text=True)
    slow.stdin.write('begin;' + one + 'select pg_sleep(1); commit;')
    slow.stdin.close()
    time.sleep(0.4)
    db.refused(two, f'made from version {newest}, but the newest is {newest + 1}')
    assert slow.wait() == 0 and db.sql("select shown ->> 'name' from past_winners.series where slug = 'biel'") == 'One'
    db.sql(db.call('publish', load, newest + 1, dry_run=False))


def real(db, load, events):
    """Every real name gets the same answer from the server as from the app's own rules."""
    db.sql('truncate group_broadcasts cascade')
    rows = [(e['id'], e['name']) for e in events]
    tours = [(f"{e['id']}#{i}", name, e['id']) for e in events for i, name in enumerate(e.get('tours', []))]
    for table, data in (('group_broadcasts', rows), ('tours', tours)):
        db.sql(f'insert into {table} values ' + ',\n'.join('(' + ','.join(map(quoted, row)) + ')' for row in data) + ';')
    db.sql('analyze')
    expected = {e['id']: e.get('rule') for e in events}
    answers = json.loads(db.sql('select jsonb_object_agg(id, public.event_past_winners(id, array[name])) from group_broadcasts'))
    wrong = {id: rule for id, rule in expected.items() if id and (answers[id].get('event') != rule)}
    print(len(expected), 'real events;', sum('event' in (a or {}) for a in answers.values()), 'with winners; different from the app:',
          len(wrong), list(wrong.items())[:8])
    names = json.loads(db.sql('select jsonb_object_agg(name, past_winners.normalize(name)) from group_broadcasts'))
    print('names normalized differently from build.py:', [n for n, v in names.items() if build.normalize(n) != v][:8])
    if len(sys.argv) > 2:  # every answer, to compare with what the app has built in
        Path(sys.argv[2]).write_text(json.dumps(answers, ensure_ascii=False), encoding='utf-8')
    newest = int(db.sql('select max(version) from past_winners.publishes'))
    timed = lambda text: db.sql('\\timing on\n' + text).splitlines()[-1]
    print('dry run of everything:', timed(db.call('publish', load, newest)))
    other = copy.deepcopy(load)
    other['series']['biel']['name'] = 'Biel, timed'
    print('real run of everything:', timed(db.call('publish', other, newest, dry_run=False)))
    print('size of the stored versions:', db.sql("select count(*), pg_size_pretty(pg_total_relation_size('past_winners.publishes')) from past_winners.publishes"))
    for id, what in ((next(id for id, a in answers.items() if a and a.get('event') == 'world-rapid-blitz'), 'by name'), ('nothing here', 'unknown')):
        print(what, db.sql(f"select event_past_winners({quoted(id)}); explain (analyze, costs off, summary on) select public.event_past_winners({quoted(id)}, array['Some Open 2026'])").splitlines()[-1])
    plan = db.run("load 'auto_explain'; set auto_explain.log_min_duration = 0; set auto_explain.log_nested_statements = on; "
                  f"set auto_explain.log_analyze = on; set client_min_messages = log; select length(public.event_past_winners({quoted(next(iter(id for id, a in answers.items() if a and a.get('event') == 'world-rapid-blitz')))})::text)").stderr
    if path := os.environ.get('PLAN'):
        Path(path).write_text(plan, encoding='utf-8')
    print('answer size in bytes, median, 90 %, largest:', db.sql(
        'select percentile_disc(array[0.5, 0.9, 1]) within group (order by octet_length(public.event_past_winners(id)::text)) from group_broadcasts'))


if __name__ == '__main__':
    main()
