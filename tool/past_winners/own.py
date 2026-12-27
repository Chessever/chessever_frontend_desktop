#!/usr/bin/env python3
"""Turn decided editions of our own events into own.tsv.

    python3 tool/past_winners/own.py <decided.json> <recurring.json>

A decided edition is one whose final standings leave no doubt: every round
played, and nobody who could still have passed the winner even if each missing
game had been a win. OWN names the series read by eye, with the group whose
winner counts.
"""
import csv
import json
import re
import sys
from pathlib import Path

HERE = Path(__file__).parent
# name in our data: (id, title, group shown, the group's name in our data)
OWN = {
    'kazchess masters': ('ownkazchess', 'KazChess Masters', '', ''),
    'maplewood invitational': ('ownmaplewood', 'Maplewood Invitational', '', ''),
    'festival salamanca cuna del ajedrez moderno': ('ownsalamanca', 'Festival Salamanca', '', ''),
    'charlotte fall norm invitational': ('owncharlottefall', 'Charlotte Fall Norm Invitational', 'GM A', 'GM'),
    'magistral internacional la nucia': ('ownlanucia', 'Magistral La Nucía', '', ''),
    'lankaran open': ('ownlankaran', 'Lankaran Open', 'Group A', 'Group A'),
    'saint charbel chess cup': ('owncharbel', 'Saint Charbel Chess Cup', 'Main group', ''),
    'nato chess championship': ('ownnato', 'NATO Chess Championship', '', ''),
    'swiss young masters': ('ownswissyoung', 'Swiss Young Masters', '', ''),
    'wood green invitational': ('ownwoodgreen', 'Wood Green Invitational', '', ''),
    'andranik margaryan memorial': ('ownmargaryan', 'Andranik Margaryan Memorial', '', ''),
    'sixdays budapest': ('ownsixdays', 'SixDays Budapest', 'GM group', 'GM'),
    'budapest one week': ('ownoneweek', 'Budapest One Week', 'GM group', 'GM'),
    'gambit closed tournament': ('owngambit', 'Gambit Closed Tournament', '', ''),
    'toronto open': ('owntoronto', 'Toronto Open', '', ''),
    'wiener advent open': ('ownwieneradvent', 'Wiener Advent Open', '', ''),
    'encuentro nacional de ajedrez puebla': ('ownpuebla', 'Encuentro Nacional de Ajedrez Puebla', 'Expertos', 'Expertos'),
    'torneo internacional el campello': ('owncampello', 'Torneo Internacional El Campello', '', ''),
    'australasian masters': ('ownaustralasian', 'Australasian Masters', '', ''),
    'trusts open': ('owntrusts', 'Trusts Open', '', ''),
    'menchik memorial': ('ownmenchik', 'Menchik Memorial', '', ''),
    'mediterranean flower wgm': ('ownmedflower', 'Mediterranean Flower WGM', '', ''),
    'botswana metropolitan championship finals': ('ownbotswana', 'Botswana Metropolitan Championship', '', ''),
}
COLUMNS = ['series', 'name', 'group', 'year', 'start', 'end', 'profile_name', 'fide_id',
           'federation', 'title', 'score', 'level', 'event', 'photo']


def main():
    decided, recurring = (json.loads(Path(path).read_text()) for path in sys.argv[1:3])
    old = {}
    path = HERE / 'own.tsv'
    if path.exists():
        with open(path, encoding='utf-8', newline='') as file:
            old = {row['event']: row for row in csv.DictReader(file, delimiter='\t', quoting=csv.QUOTE_NONE)}
    rows, names = [], []
    ids = [id for id, *_ in OWN.values()]
    for series, (id, title, group, section) in OWN.items():
        for item in sorted((x for x in decided if x['series'] == series), key=lambda x: x['start']):
            if section and section.lower() not in item['section'].lower():
                continue
            # Names, numbers and photos checked by hand win over the broadcast's.
            kept = old.get(item['id'], {})
            for field, value in (('player', 'profile_name'), ('fide', 'fide_id'), ('fed', 'federation'), ('title', 'title')):
                item[field] = kept.get(value) or item[field]
            rows.append([id, title, group, item['year'], item['start'], item['end'], item['player'],
                         item['fide'] or '', item['fed'] or '', item['title'] or '',
                         f"{item['score']:g}/{item['rounds']}", '; '.join(item['level']), item['id'],
                         kept.get('photo', '?')])
        for editions in recurring[series].values():
            names += [[id, edition[1]] for edition in editions]
    # Editions and names entered by hand stay.
    decided_now = {row[12] for row in rows}
    rows += [[row[column] for column in COLUMNS] for event, row in old.items() if event not in decided_now]
    rows.sort(key=lambda row: (ids.index(row[0]), row[4]))
    with open(HERE / 'own_names.tsv', encoding='utf-8', newline='') as file:
        names += [[row['series'], row['name']] for row in csv.DictReader(file, delimiter='\t', quoting=csv.QUOTE_NONE)]
    path.write_text('\t'.join(COLUMNS) + '\n' + ''.join('\t'.join(map(str, row)) + '\n' for row in rows), encoding='utf-8')
    (HERE / 'own_names.tsv').write_text('series\tname\n' + ''.join(f'{id}\t{re.sub(chr(9), " ", name)}\n' for id, name in sorted(set(map(tuple, names)))), encoding='utf-8')
    print(len(rows), 'editions,', len({row[0] for row in rows}), 'series')


if __name__ == '__main__':
    main()
