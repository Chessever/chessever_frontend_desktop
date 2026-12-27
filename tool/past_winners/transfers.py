#!/usr/bin/env python3
"""Add FIDE's official federation changes to the flag histories in people.tsv.

    python3 tool/past_winners/transfers.py <folder> [--write]

The rating lists we took the histories from hold top players only, so a change
after somebody left them is missing. The folder holds FIDE's yearly lists,
https://ratings.fide.com/a_transfers.php?year=2014 saved as y2014.json, 2000 to
today, and ?list=1, the players under FIDE's flag, as flag.json. Without --write it only shows which winners' flags would change. Run it
again after adding people.
"""
import csv
import json
import sys
from pathlib import Path

import build

# Before FIDE's lists begin: from the old rating lists, or the national title won.
START = {
    '3405400': '1986-07:CHI',  # Morovic, Croatia only in 2000 and 2001
    '409081': '1995-01:CRO',  # Lalić, England in between
    '4100638': '1976-01:RUS',  # Sveshnikov, Latvia in between
    '13900820': '2009-01:GER',  # Zilberman, German champion
    '2012642': '1995-01:UZB 1996-01:USA',  # Serper
    '1002627': '1989-01:POL 1990-01:NED',  # Bos-Swiecik, Dutch champion
}


def main():
    folder, write = Path(sys.argv[1]), '--write' in sys.argv
    moves = {}
    for path in sorted(folder.glob('y20*.json')):
        for id, _, new, old, day, *_ in json.loads(path.read_text(encoding='utf-8', errors='ignore'))['data']:
            if day[:4] >= '1990' and new and old:
                moves.setdefault(id, []).append((day[:7], old, new))
    for row in json.loads((folder / 'flag.json').read_text(encoding='utf-8', errors='ignore'))['data']:
        id, _, _, _, old, left, new, joined = row
        moves.setdefault(id, []).append((left[:7], old, 'FID'))
        if new and joined:
            moves[id].append((joined[:7], 'FID', new))
    with open(build.HERE / 'people.tsv', encoding='utf-8', newline='') as file:
        reader = csv.DictReader(file, delimiter='\t', quoting=csv.QUOTE_NONE)
        columns, people = reader.fieldnames, list(reader)
    before = {row['name']: dict(row) for row in people}
    changed = 0
    for row in people:
        found = sorted(set(moves.get(row['fide_id'], [])))
        history = [tuple(move.split(':')) for move in (START.get(row['fide_id']) or row['federation_history']).split()]
        if not found:
            if not history or history[-1][1] == row['federation'] or row['federation'] in ('FID', 'NON'):
                continue
            # The lists are complete since 2000, so this change is older.
            if history[-1][0] < '2000-01':
                found = [('2000-01', history[-1][1], row['federation'])]
        if found and (not history or history[0][0] > found[0][0]):
            history.insert(0, ('1900-01', found[0][1]))
        history = sorted({**dict(history), **{day: new for day, _, new in found}}.items())
        short = [move for i, move in enumerate(history) if i == 0 or move[1] != history[i - 1][1]]
        # A change since then that no list names: say so instead of guessing.
        if short[-1][1] != row['federation']:
            print(f"open: {row['name']} ends as {short[-1][1]}, but is {row['federation']} now")
        row['federation_history'] = ' '.join(':'.join(move) for move in short)
        changed += row['federation_history'] != before[row['name']]['federation_history']
    now = {row['name']: row for row in people}
    flags = 0
    for row in build.table('editions.tsv'):
        if row['winners'].startswith(('team:', 'club:')):
            continue
        start = row['start'] if '-' in row['start'] else f"{row['key'][:4]}-{build.MONTH.get(row['series'], 7):02}"
        for name in filter(None, row['winners'].split('; ')):
            old, new = build.flag(before[name], start), build.flag(now[name], start)
            if old != new:
                flags += 1
                print(f"{name}, {row['series']} {row['key']} ({start}): {old} -> {new}   {now[name]['federation_history']}")
    print(changed, 'histories longer,', flags, 'flags different')
    if write:
        with open(build.HERE / 'people.tsv', 'w', encoding='utf-8', newline='') as file:
            file.write('\t'.join(columns) + '\n')
            file.writelines('\t'.join(row[column] for column in columns) + '\n' for row in people)


if __name__ == '__main__':
    main()
