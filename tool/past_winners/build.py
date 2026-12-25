#!/usr/bin/env python3
"""Build assets/data/past_winners/ from the tables next to this script.

    python3 tool/past_winners/build.py          write the files
    python3 tool/past_winners/build.py --check  fail when they are out of date

editions.tsv  one row per edition: who won, runner-up, score, sources
people.tsv    which player a winner is: FIDE id, flag, page, photo
series.tsv    the title of each series
events.json   which event names show which series
"""
import csv
import json
import re
import sys
import zlib
from pathlib import Path

HERE = Path(__file__).parent
OUT = HERE.parents[1] / 'assets/data/past_winners'
# Few files, because the site lists every asset it has when it starts.
FILES = 12
# The lists changed Romania's code; '---' is a player without a federation.
CODES = {'ROM': 'ROU', '---': ''}
TEAMS = {
    'United States': 'USA', 'Soviet Union': 'URS', 'Poland': 'POL',
    'Yugoslavia': 'YUG', 'Armenia': 'ARM', 'Hungary': 'HUN', 'Ukraine': 'UKR',
    'Germany': 'GER', 'Uzbekistan': 'UZB', 'India': 'IND', 'Israel': 'ISR',
    'Georgia': 'GEO', 'China': 'CHN', 'Russia': 'RUS',
}
# The month a series without exact dates is played in, for the winner's flag.
MONTH = {'rapid': 12, 'wrapid': 12, 'blitz': 12, 'wblitz': 12, 'london': 12, 'hastings': 12, 'tata': 1}
# Notes that explain the data, not the result.
DULL = re.compile(r"edition$|^City of|Sources differ|organiser's list")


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
    editions, used = {}, set()
    for row in table('editions.tsv'):
        # Kept in the table until a second source confirms it.
        if 'one-source' in row['sources'].split('+'):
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
                dict(zip(('name', 'fed'), re.fullmatch(r'club:(.+) \(([A-Z]{3})\)', club).groups()))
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
                item[target] = row[source]
        if row['note'] and not DULL.search(row['note']):
            item['note'] = row['note']
        # Lets a title show before the rest of its event is over.
        if year >= 2026 and len(row['end']) == 10:
            item['end'] = row['end']
        editions.setdefault(row['series'], []).append((row['end'] or start, row['key'], item))
    names = {row['id']: row['name'] for row in table('series.tsv')}
    own = set()
    rules = json.loads((HERE / 'events.json').read_text(encoding='utf-8'))['events']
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


if __name__ == '__main__':
    texts = lines(*build())
    for text in texts.values():
        json.loads(text)
    if '--check' in sys.argv:
        old = {path.name: path.read_text(encoding='utf-8') for path in OUT.glob('*.json')}
        sys.exit(0 if old == texts else 'assets/data/past_winners is out of date: run tool/past_winners/build.py')
    OUT.mkdir(exist_ok=True)
    for name, text in texts.items():
        (OUT / name).write_text(text, encoding='utf-8')
    print(', '.join(f'{name} {len(text.encode()) // 1024} KB' for name, text in texts.items()))
