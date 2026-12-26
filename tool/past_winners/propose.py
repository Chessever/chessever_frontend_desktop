#!/usr/bin/env python3
"""List finished events whose winner is missing, with the winner our own standings show.

    python3 tool/past_winners/propose.py [--days 30] [--out FOLDER]

It only reads, with the app's public key, and writes nothing to the server or
the tables. A person checks each proposal against the official result: our
standings are one source, and a play-off or a wrong game can change the winner.
With --out each clear proposal also becomes a patch for `build.py correct`.
"""
import argparse
import json
import re
import ssl
import urllib.parse
import urllib.request
from collections import Counter
from datetime import date, timedelta
from pathlib import Path

import build

YOUTH = re.compile(r'\b(u|under|sub)[- ]?\d{1,2}\b', re.I)
SIDE = re.compile(r'\b([b-h]|group [b-h]|open [b-h]|challengers?|futures?|amateurs?|reserves?|seniors?|juniors?|boards? .*|u ?\d{4}|.*\d{4}.*)\b', re.I)
KNOCKOUT = re.compile(r'knock|final|stage|bracket|elimination|play-?in|play-?off', re.I)
RESULTS = {'1-0': (1, 0), '0-1': (0, 1), '½-½': (.5, .5), '1/2-1/2': (.5, .5)}


def get(path):
    env = (build.HERE.parents[1] / '.env.example').read_text()
    url, key = (re.search(rf'^{name}=(\S+)', env, re.M)[1] for name in ('SUPABASE_URL', 'SUPABASE_ANON_KEY'))
    rows, trust = [], ssl.create_default_context(cafile='/etc/ssl/cert.pem' if Path('/etc/ssl/cert.pem').exists() else None)
    while True:
        request = urllib.request.Request(f'{url}/rest/v1/{path}&limit=1000&offset={len(rows)}',
                                         headers={'apikey': key, 'Authorization': f'Bearer {key}'})
        with urllib.request.urlopen(request, timeout=60, context=trust) as answer:
            page = json.load(answer)
        rows += page
        if len(page) < 1000:
            return rows


def rule_for(name, rules):
    plain = build.normalize(name)
    for rule in rules:
        if plain in rule.get('names', []) or (rule.get('need', '') in plain and any(
                re.fullmatch(pattern, plain) for pattern in rule.get('match', []))):
            return rule
    return None


def section(event, tour):
    """What a section's name says beyond the event's own name."""
    name = tour['name']
    if '|' in name:
        return name.split('|', 1)[1].strip()
    return name[len(event):].strip(' -:|') if name.lower().startswith(event.lower()) else ''


def tab_for(event, tour, tabs):
    """The one title this section decides, or none when that is not plain."""
    # An event with one section says "Women" in its own name only.
    plain = set(build.normalize(section(event, tour) or event).split())
    women = bool(plain & {'women', 'womens', 'girls', 'femenino', 'ladies'})
    fits = [tab for tab in tabs
            if (tab[2] in ('Women', 'Girls')) == women or len(tabs) == 1 and tab[2] is None and not women
            if not tab[1] or build.normalize(tab[1]) in ' '.join(sorted(plain)) or len(tabs) == 1]
    speeds = plain & {'rapid', 'blitz'}
    fits = [tab for tab in fits if not speeds or tab[1] and tab[1].lower() in speeds]
    return fits[0] if len(fits) == 1 else None


def standings(tour):
    """[name, FIDE id, federation, points, games] from the finished games."""
    points, games, who, open_games = Counter(), Counter(), {}, 0
    quoted = urllib.parse.quote(tour)
    rows = get(f'games?select=status,players,round_id&tour_id=eq.{quoted}&order=id')
    for row in rows:
        pair = row['players'] or []
        if len(pair) != 2:
            return None, 0, 0
        result = RESULTS.get(row['status'])
        open_games += result is None
        for player, score in zip(pair, result or (0, 0)):
            key = player.get('fideId') or player.get('name')
            who.setdefault(key, player)
            points[key] += score
            games[key] += result is not None
    table = [(who[key], points[key], games[key]) for key in sorted(who, key=lambda key: -points[key])]
    return table, len({row['round_id'] for row in rows}), open_games


def judge(tour):
    """(winner, points, rounds, others level at the top) or a reason why not."""
    if KNOCKOUT.search(tour.get('format') or ''):
        return None, 'a knockout or stages: read the official result'
    table, rounds, missing = standings(tour['id'])
    if not table or len(table) < 6 or rounds < 5:
        return None, 'too few players or rounds in our data'
    planned = re.search(r'(\d+)[- ]?(?:round|runde|rondas|ronde)', tour.get('format') or '', re.I)
    if planned and int(planned[1]) != rounds:
        return None, f'{planned[1]} rounds planned, we have {rounds}'
    top = table[0][1]
    level = [player for player, points, _ in table if points == top]
    behind = [player for player, points, games in table if points < top and points + rounds - games >= top]
    if behind:
        return None, f'{len(behind)} players with missing games could have passed'
    if len(level) > 1:
        return None, f"level at the top with {top:g}/{rounds}: {', '.join(p.get('name') or '?' for p in level[:5])}"
    return (level[0], top, rounds), f'clear, {missing} games without a result' if missing else 'clear'


def natural(name):
    last, _, first = name.partition(',')
    return f'{first.strip()} {last.strip()}'.strip()


def main():
    parser = argparse.ArgumentParser(description=__doc__.split('\n')[0])
    parser.add_argument('--days', type=int, default=30, help='how far back to look')
    parser.add_argument('--out', type=Path, help='a folder for the patches; keep it outside the repository')
    options = parser.parse_args()
    today = date.today()
    index, files = build.build(everything=True)
    lists = {slug: row for data in files.values() for slug, row in data['series'].items()}
    known = {}
    for data in files.values():
        for name, player in data['players'].items():
            if 'fide' in player:
                known[player['fide']] = (name, player)
    events = get('group_broadcasts?select=id,name,date_start,date_end&order=date_end'
                 f'&date_end=gte.{today - timedelta(days=options.days)}&date_end=lt.{today}')
    ready = open_ = 0
    for event in events:
        rule = rule_for(event['name'], index) if event['id'] else None
        if not rule:
            continue
        end, year = event['date_end'][:10], int(event['date_start'][:4])

        def has(tab):
            return any(
                abs((date.fromisoformat(row['end']) - date.fromisoformat(end)).days) <= 4 if 'end' in row
                else row['year'] == year for row in lists[tab[0]]['editions'])

        tabs = [tab for tab in rule['tabs'] if not has(tab)]
        if not tabs:
            continue
        print(f"\n{event['name']}  ({event['date_start'][:10]} to {end})")
        tours = get(f"tours?select=id,name,format:info->>format,is_mirror&order=id&group_broadcast_id=eq.{urllib.parse.quote(event['id'])}")
        tours = [tour for tour in tours if not tour['is_mirror']]
        for tab in tabs:
            title = lists[tab[0]]['name']
            newest = lists[tab[0]]['editions'][0]
            if 'teams' in newest:
                print(f'  {title}: a team event, read the official result')
                open_ += 1
                continue
            fitting = [tour for tour in tours if tab_for(event['name'], tour, rule['tabs']) == tab
                       and not YOUTH.search(tour['name']) and not SIDE.fullmatch(section(event['name'], tour))]
            if len(fitting) != 1:
                print(f"  {title}: {len(fitting)} of our {len(tours)} sections could be the one, read the official result")
                open_ += 1
                continue
            found, why = judge(fitting[0])
            if not found:
                print(f'  {title}: {why}')
                open_ += 1
                continue
            player, points, rounds = found
            name, details = known.get(player.get('fideId')) or (natural(player.get('name') or '?'), {
                key: value for key, value in (('profile', player.get('name')), ('title', player.get('title')),
                                              ('fide', player.get('fideId'))) if value})
            fed = player.get('fed')
            print(f'  {title}: {name} ({fed or "?"}) {points:g}/{rounds}, {why}. Check it, a play-off counts more')
            ready += 1
            if options.out:
                options.out.mkdir(parents=True, exist_ok=True)
                edition = {'year': year, 'end': end, 'winners': [{'name': name, **({'fed': fed} if fed else {})}]}
                path = options.out / f'{tab[0]}-{end}.json'
                path.write_text(json.dumps({'series': {tab[0]: {'put': [edition], 'players': {name: details}}}},
                                           ensure_ascii=False, indent=1) + '\n', encoding='utf-8')
                print(f'    {path}')
    print(f'\n{ready} proposals, {open_} to read by hand, from {len(events)} events that ended in the last {options.days} days')


if __name__ == '__main__':
    main()
