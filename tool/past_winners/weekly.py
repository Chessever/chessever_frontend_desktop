#!/usr/bin/env python3
"""Turn our archive of weekly online events into weekly.tsv.

    python3 tool/past_winners/weekly.py <event_series_editions.json>

The archive holds the organiser's official results. Rows already in the table
stay as they are; only new dates are added.
"""
import csv
import json
import sys
from pathlib import Path

HERE = Path(__file__).parent
SERIES = {'titled-tuesday': 'weektt', 'freestyle-friday': 'weekff'}
COLUMNS = ['series', 'date', 'name', 'fide_id', 'federation', 'title', 'runner_up', 'score', 'photo', 'profile_name']


def main():
    path = HERE / 'weekly.tsv'
    rows = []
    if path.exists():
        with open(path, encoding='utf-8', newline='') as file:
            rows = list(csv.DictReader(file, delimiter='\t', quoting=csv.QUOTE_NONE))
    have = {(row['series'], row['date']) for row in rows}
    for edition in json.loads(Path(sys.argv[1]).read_text()):
        id, date = SERIES.get(edition['series_slug']), edition['starts_on']
        placed = [x for x in edition['archived_result']['awards'] if x.get('category') == 'placing']
        first, second = ([x for x in placed if x['place'] == place] for place in (1, 2))
        if not id or not edition['published'] or (id, date) in have:
            continue
        if len(first) != 1:
            print('no clear winner:', edition['id'], [x['name'] for x in first])
            continue
        won = first[0]
        rows.append({'series': id, 'date': date, 'name': won['name'], 'fide_id': won.get('fideId') or '',
                     'federation': won.get('federation') or '', 'title': won.get('title') or '',
                     'runner_up': second[0]['name'] if len(second) == 1 else '',
                     'score': won.get('score') or '', 'photo': '?', 'profile_name': ''})
    rows.sort(key=lambda row: (row['series'], row['date']))
    path.write_text('\t'.join(COLUMNS) + '\n' + ''.join('\t'.join(str(row[c]) for c in COLUMNS) + '\n' for row in rows), encoding='utf-8')
    print(len(rows), 'editions')


if __name__ == '__main__':
    main()
