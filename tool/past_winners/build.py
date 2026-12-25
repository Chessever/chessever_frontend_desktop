#!/usr/bin/env python3
"""Build assets/data/past_winners/ from the tables next to this script.

    python3 tool/past_winners/build.py          write the files
    python3 tool/past_winners/build.py --check  fail when they are out of date
    python3 tool/past_winners/build.py publish  show the difference to the server (--apply writes it)
    python3 tool/past_winners/build.py undo N   take publish N back

editions.tsv  one row per edition: who won, runner-up, score, sources
people.tsv    which player a winner is: FIDE id, flag, page, photo
series.tsv    the title of each series
events.json   which event names show which series
weekly.tsv    weekly online events, from our archive of official results (weekly.py)
own.tsv       winners from our own final standings (own.py), own_names.tsv their events
"""
import argparse
import csv
import json
import os
import re
import sys
import urllib.error
import urllib.request
import zlib
from collections import Counter
from datetime import date
from pathlib import Path

HERE = Path(__file__).parent
OUT = HERE.parents[1] / 'assets/data/past_winners'
# Few files, because the site lists every asset it has when it starts.
FILES = 20
# The lists changed Romania's code; '---' is a player without a federation.
CODES = {'ROM': 'ROU', '---': ''}
TEAMS = {
    'United States': 'USA', 'Soviet Union': 'URS', 'Poland': 'POL',
    'Yugoslavia': 'YUG', 'Armenia': 'ARM', 'Hungary': 'HUN', 'Ukraine': 'UKR',
    'Germany': 'GER', 'Uzbekistan': 'UZB', 'India': 'IND', 'Israel': 'ISR',
    'Georgia': 'GEO', 'China': 'CHN', 'Russia': 'RUS', 'France': 'FRA',
    'Italy': 'ITA', 'Slovenia': 'SLO', 'Croatia': 'CRO', 'Switzerland': 'SUI',
    'Czech Republic': 'CZE', 'Slovakia': 'SVK', 'Azerbaijan': 'AZE',
    'Netherlands': 'NED', 'Austria': 'AUT', 'England': 'ENG', 'Serbia': 'SRB',
    'Romania': 'ROU', 'Moldova': 'MDA', 'Kazakhstan': 'KAZ', 'Bulgaria': 'BUL',
    'Czechoslovakia': 'TCH', 'FIDE': 'FID',
}
# The month a series without exact dates is played in, for the winner's flag.
MONTH = {'rapid': 12, 'wrapid': 12, 'blitz': 12, 'wblitz': 12, 'london': 12, 'hastings': 12, 'tata': 1}
# Leagues that start in one year and end in the next: they go by the season.
SEASONS = {'buli', 'fncl', 'meester', 'extracz', 'buliat'}
# Notes that explain the data, not the result.
DULL = re.compile(r"edition$|^City of|Sources differ|organiser's list")


ACCENTS = {ord(letter): plain for plain, letters in {
    'a': 'áàâäãåāăą', 'c': 'çčćĉ', 'd': 'ďđð', 'e': 'éèêëēėęě', 'g': 'ğģ', 'i': 'íìîïīįı', 'k': 'ķ', 'l': 'łļľ', 'n': 'ñńňņ', 'o': 'óòôöõøőō', 'r': 'řŕ', 's': 'šșşś', 't': 'țţť', 'u': 'úùûüūůűų', 'y': 'ýÿ', 'z': 'žżź',
}.items() for letter in letters}


def normalize(name):
    """PastWinners.normalize in lib/utils/past_winners.dart."""
    plain = re.sub('[^a-z0-9]+', ' ', name.lower().replace('\u0307', '').translate(ACCENTS))
    plain = re.sub(' +', ' ', re.sub(r'\b(19|20)\d\d\b', ' ', plain)).strip()
    return re.sub(r'^((\d+(st|nd|rd|th)?|[ivxl]+|fide|gct|the) )+', '', plain)


def natural(name):
    last, _, first = name.partition(',')
    return f'{first.strip()} {last.strip()}'.strip()


def table(name):
    with open(HERE / name, encoding='utf-8', newline='') as file:
        return list(csv.DictReader(file, delimiter='\t', quoting=csv.QUOTE_NONE))


def flag(person, when):
    """The federation a player had then: the last list before, else the first after."""
    moves = [move.split(':') for move in person['federation_history'].split()]
    if not moves:
        return person['federation']
    return ([fed for since, fed in moves if since <= when] or [moves[0][1]])[-1]


def build():
    people = {row['name']: row for row in table('people.tsv')}
    editions, used, partial = {}, set(), set()
    for row in table('editions.tsv'):
        # Kept in the table until a second source confirms it.
        if 'one-source' in row['sources'].split('+'):
            partial.add(row['series'])
            continue
        year = int(re.match(r'\d{4}', row['key']).group())
        start = row['start'] if '-' in row['start'] else f"{year}-{MONTH.get(row['series'], 7):02}"
        item = {'year': year}
        cities = row['cities'].split(';')
        if row['cities']:
            item['city'] = cities[0] if len(cities) == 1 else ', '.join(cities) if len(cities) < 4 else f'{cities[0]} and {len(cities) - 1} more cities'
        if row['winners'].startswith('team:'):
            name = row['winners'][5:]
            item['teams'] = [{'name': name, 'fed': TEAMS[name]}]
        elif row['winners'].startswith('club:'):
            item['teams'] = [
                # A league's own teams, like Alpine SG Pipers, have no country.
                {k: v for k, v in re.fullmatch(r'club:(?P<name>.+?)(?: \((?P<fed>[A-Z]{3})\))?', club).groupdict().items() if v}
                for club in row['winners'].split('; ')
            ]
        else:
            item['winners'] = []
            for name in filter(None, row['winners'].split('; ')):
                used.add(name)
                fed = flag(people[name], start)
                fed = CODES.get(fed, fed)
                item['winners'].append({'name': name, 'fed': fed} if fed else {'name': name})
        for source, target in (('runner_up', 'runnerUp'), ('score', 'score')):
            if row[source] not in ('', 'N/A'):
                item[target] = re.sub(r'\b(?:team|club):([^;]+?)(?: \([A-Z]{3}\))?(?=;|$)', r'\1', row[source])
        if row['note'] and not DULL.search(row['note']):
            item['note'] = row['note']
        if row['series'] in SEASONS:
            item['label'] = f'{year}/{(year + 1) % 100:02}'
            if own_words := re.match(r'Season (\d{4}/\d\d)[,.]? ?(.*)', item.get('note', '')):
                item['label'], note = own_words.groups()
                item['note'] = note[:1].upper() + note[1:]
                if not note:
                    del item['note']
        # Lets a title show before the rest of its event is over.
        if year >= 2026 and len(row['end']) == 10:
            item['end'] = row['end']
        editions.setdefault(row['series'], []).append((row['end'] or start, row['key'], item))
    names = {row['id']: row['name'] for row in table('series.tsv')}
    known = {row['fide_id']: name for name, row in people.items() if row['fide_id']}
    own_rows = table('own.tsv')
    own = {row['series'] for row in own_rows}
    months = Counter((row['series'], row['year']) for row in own_rows)
    for row in own_rows:
        # A player we already have keeps one name and one page.
        name = known.get(row['fide_id']) or natural(row['profile_name'])
        if name not in people:
            people[name] = {'profile_name': row['profile_name'] if row['fide_id'] else '', 'title': row['title'],
                            'fide_id': row['fide_id'], 'memorial_id': '', 'memorial_route': '',
                            'photo': 'fide' if row['photo'] == 'fide' else ''}
        used.add(name)
        item = {'year': int(row['year']), 'end': row['end'],
                'winners': [{'name': name, **({'fed': row['federation']} if row['federation'] else {})}]}
        notes = []
        if months[row['series'], row['year']] > 1:
            notes.append(date.fromisoformat(row['start']).strftime('%B'))
        if row['level']:
            level = [natural(who) for who in row['level'].split('; ')]
            notes.append(f"{' and '.join(level)} had the same points, {name.split()[-1]} won on tie-break")
        if notes:
            item['note'] = '. '.join(notes)
        editions.setdefault(row['series'], []).append((row['end'], row['start'], item))
        names[row['series']] = row['name']
    rules = json.loads((HERE / 'events.json').read_text(encoding='utf-8'))['events']
    for row in table('weekly.tsv'):
        name = known.get(row['fide_id']) or row['name']
        if name not in people:
            people[name] = {'profile_name': row['profile_name'], 'title': row['title'], 'fide_id': row['fide_id'],
                            'memorial_id': '', 'memorial_route': '', 'photo': 'fide' if row['photo'] == 'fide' else ''}
        used.add(name)
        day = date.fromisoformat(row['date'])
        item = {'year': day.year, 'label': f'{day:%b} {day.day}', 'day': True, 'end': row['date'],
                'winners': [{'name': name, **({'fed': row['federation']} if row['federation'] else {})}]}
        if row['runner_up']:
            item['runnerUp'] = row['runner_up']
        editions.setdefault(row['series'], []).append((row['date'], row['date'], item))
        own.add(row['series'])
    spoken = {}
    for row in table('own_names.tsv'):
        spoken.setdefault(row['series'], set()).add(normalize(row['name']))
    groups = {row['series']: row['group'] for row in own_rows}
    rules += [
        {'id': id, 'names': sorted(spoken[id]), 'tabs': [[id, None, None]], **({'group': groups[id]} if groups[id] else {})}
        for id in sorted(groups)
    ]
    shown = {tab[0] for rule in rules for tab in rule['tabs']}
    assert shown == set(editions), shown ^ set(editions)
    players = {}
    for name in sorted(used):
        row = people[name]
        player = {
            'profile': row['profile_name'], 'title': row['title'],
            'fide': int(row['fide_id']) if row['fide_id'] else None,
            'memorial': row['memorial_id'], 'route': row['memorial_route'], 'photo': row['photo'],
        }
        players[name] = {key: value for key, value in player.items() if value}
    series = {
        id: {
            'name': names[id],
            **({'own': True} if id in own else {}),
            # Rows are missing, so titles cannot be counted.
            **({'partial': True} if id in partial else {}),
            'editions': [item for _, _, item in sorted(rows, key=lambda row: (row[2]['year'], row[0], row[1]), reverse=True)],
        }
        for id, rows in sorted(editions.items())
    }
    # Events that share a series share a file, so each series is stored once.
    home = {id: id for id in series}

    def root(id):
        while home[id] != id:
            id = home[id]
        return id

    for rule in rules:
        first, *rest = [tab[0] for tab in rule['tabs']]
        for id in rest:
            home[root(id)] = root(first)
    files = {f'{number}.json': {'series': {}, 'players': {}} for number in range(FILES)}
    place = {id: f'{zlib.crc32(root(id).encode()) % FILES}.json' for id in series}
    for id, value in series.items():
        files[place[id]]['series'][id] = value
        for item in value['editions']:
            for winner in item.get('winners', []):
                files[place[id]]['players'][winner['name']] = players[winner['name']]
    index = [{'id': rule['id'], 'file': place[rule['tabs'][0][0]], **rule} for rule in rules]
    return index, files


def payload():
    """The same data for the server: one document per series, sources beside it."""
    index, files = build()
    sources = {}
    urls = {(row['series'], row['key']): row['urls'] for row in table('urls.tsv')}
    for row in table('editions.tsv'):
        sources.setdefault(row['series'], []).append(
            {'key': row['key'], 'sources': row['sources'], **({'urls': urls[row['series'], row['key']]}
             if urls.get((row['series'], row['key'])) else {})})
    series = []
    for data in files.values():
        for slug, value in data['series'].items():
            who = {winner['name'] for item in value['editions'] for winner in item.get('winners', [])}
            series.append({
                'slug': slug, 'name': value['name'], 'sources': sources.get(slug, []),
                'doc': {**{key: part for key, part in value.items() if key != 'name'},
                        'players': {name: data['players'][name] for name in sorted(who)}},
            })
    events = [{
        'slug': rule['id'], 'position': place, 'section': rule.get('group'), 'tabs': rule['tabs'],
        'patterns': rule.get('match', []), 'names': rule.get('names', []), 'need': rule.get('need'),
    } for place, rule in enumerate(index)]
    return {'series': sorted(series, key=lambda item: item['slug']), 'events': events}


def lines(index, files):
    """One edition, player and rule per line, so a correction is a one-line diff."""
    dump = lambda value: json.dumps(value, ensure_ascii=False, separators=(',', ':'))
    join = lambda rows: ',\n'.join(rows)
    out = {'index.json': f'{{"version":1,\n"events":[\n{join(map(dump, index))}\n]}}\n'}
    for name, data in files.items():
        series = join(
            f'{dump(id)}:{{{"".join(f"{dump(key)}:{dump(part)}," for key, part in value.items() if key != "editions")}'
            f'"editions":[\n{join(map(dump, value["editions"]))}\n]}}'
            for id, value in data['series'].items())
        players = join(f'{dump(who)}:{dump(value)}' for who, value in sorted(data['players'].items()))
        out[name] = f'{{"series":{{\n{series}\n}},\n"players":{{\n{players}\n}}}}\n'
    return out


def server(function, **arguments):
    """Call one of the two write functions. The key comes from the environment only."""
    url = re.search(r'^SUPABASE_URL=(\S+)', (HERE.parents[1] / '.env.example').read_text(), re.M)[1]
    key = os.environ.get('SUPABASE_SERVICE_ROLE_KEY') or sys.exit('SUPABASE_SERVICE_ROLE_KEY is not set')
    request = urllib.request.Request(
        f'{url}/rest/v1/rpc/{function}', json.dumps(arguments).encode(),
        {'apikey': key, 'Authorization': f'Bearer {key}', 'Content-Type': 'application/json'})
    try:
        with urllib.request.urlopen(request, timeout=60) as answer:
            return json.load(answer)
    except urllib.error.HTTPError as error:
        problem = json.loads(error.read() or b'{}')
        sys.exit(f"refused: {problem.get('message', error)}\n{problem.get('hint') or ''}".strip())


def publish(options):
    """Show what would change on the server; with --apply, change it."""
    result = server('past_winners_publish', payload=payload(), note=options.note, dry_run=not options.apply,
                    allow_remove=options.allow_remove, overwrite=options.overwrite)
    for change in result['changes']:
        lost = f"  loses {', '.join(change['lost_editions'])}" if change.get('lost_editions') else ''
        print(f"{change['op']:7} {change['relation']:7} {change['key']}{lost}")
    if result['applied']:
        print(f"published as {result['publish']}; take it back with: build.py undo {result['publish']}")
    elif not result['changes']:
        print('the server already has these tables')
    else:
        print(f"{len(result['changes'])} changes, nothing written. Write them with --apply")
        for key, flag in (('removes', '--allow-remove'), ('other_hand', '--overwrite')):
            if result[key]:
                print(f"needs {flag}: {', '.join(result[key])}")


def files(options):
    texts = lines(*build())
    for text in texts.values():
        json.loads(text)
    if options.check:
        old = {path.name: path.read_text(encoding='utf-8') for path in OUT.glob('*.json')}
        sys.exit(0 if old == texts else 'assets/data/past_winners is out of date: run tool/past_winners/build.py')
    OUT.mkdir(exist_ok=True)
    for name, text in texts.items():
        (OUT / name).write_text(text, encoding='utf-8')
    print(', '.join(f'{name} {len(text.encode()) // 1024} KB' for name, text in texts.items()))


def main():
    parser = argparse.ArgumentParser(description=__doc__.split('\n')[0])
    parser.add_argument('--check', action='store_true', help='fail when the files are out of date')
    commands = parser.add_subparsers(dest='command')
    step = commands.add_parser('publish', help='show, or with --apply write, the difference to the server')
    step.add_argument('--note', default='tables of tool/past_winners')
    for flag in ('--apply', '--allow-remove', '--overwrite'):
        step.add_argument(flag, action='store_true')
    commands.add_parser('undo', help='take the newest publish back').add_argument('publish', type=int)
    options = parser.parse_args()
    if options.command == 'publish':
        publish(options)
    elif options.command == 'undo':
        print(server('past_winners_undo', publish=options.publish))
    else:
        files(options)


if __name__ == '__main__':
    main()
