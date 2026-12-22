#!/usr/bin/env python3
"""Merge the results of run_tests.py into one verdict.

Red (exit 1) when a test fails that test/ci/known_failures.txt does not list,
or when any test file in the checkout has no finished result: a group that
crashed, ran out of time or never started must never look like a pass.
"""
import argparse
import json
import os
import sys
from collections import Counter
from pathlib import Path

from run_tests import KNOWN, dart_tests, load_known, worker_tests


def judge(records, known, expected, jobs):
    """Return the verdict as a dict. `jobs` maps each needed job to its result."""
    hangs = {file for kind, file, _ in known if kind == 'hang'}
    # Counted, so a second failing test of the same name is still new.
    allowed = Counter((file, name) for kind, file, name in known if kind != 'hang')
    flaky = {(file, name) for kind, file, name in known if kind == 'flaky'}
    problems, new, old, hung, finished = [], [], [], [], set()
    totals, seen = Counter(), Counter()

    for job, result in sorted(jobs.items()):
        if result != 'success':
            problems.append(f'Job "{job}" ended as: {result}')
    for record in sorted(records, key=lambda r: r['id']):
        status, files = record['status'], record['files']
        excused = status == 'timeout' and len(files) == 1 and files[0] in hangs
        if excused:
            hung.append(files[0])
            finished.update(files)
        elif status == 'timeout':
            problems.append(f"{record['id']} ran out of time after {record['limit']} s")
        elif status != 'complete':
            problems.append(f"{record['id']} crashed (exit {record['exit']}) before reporting a total")
        for test in record['tests']:
            key = (test['file'], test['name'])
            seen[key] += 1
            if test['result'] == 'unfinished' or (
                    # Stopping a hung file fails the test that was running.
                    excused and 'did not complete' in test['error']):
                if not excused:
                    problems.append(f'Did not finish: {key[0]} :: {key[1]}')
                continue
            totals[test['result']] += 1
            if status == 'complete':
                finished.add(test['file'])
            if test['result'] != 'fail':
                continue
            if allowed[key] > 0:
                allowed[key] -= 1
                old.append(key)
            else:
                new.append(test)
    missing = sorted(set(expected) - finished)
    if missing:
        problems.append(f'{len(missing)} test files have no finished result')
    if not totals['pass']:
        problems.append('No test passed at all')
    stale = sorted(key for key, count in allowed.items()
                   if count > 0 and key not in flaky and key[0] in finished)
    return {'ok': not problems and not new, 'problems': problems, 'new': new, 'known': sorted(old),
            'hung': sorted(hung), 'recovered': sorted(finished & hangs - set(hung)),
            'missing': missing, 'totals': totals,
            'passing': [key for key in stale if seen[key]],
            'gone': [key for key in stale if not seen[key]]}


def label(key):
    return f'{key[0]} :: {key[1]}'


def render(verdict, elsewhere, added):
    totals = verdict['totals']
    lines = ['PASS: no new failures' if verdict['ok'] else
             f"FAIL: {len(verdict['new'])} new failures"
             + (', and the run is INCOMPLETE' if verdict['problems'] else ''),
             f"{totals['pass']} passed, {totals['fail']} failed ({len(verdict['known'])} known, "
             f"{len(verdict['new'])} new), {totals['skip']} skipped, "
             f"{len(verdict['hung'])} known hangs"]

    def section(title, items):
        if items:
            lines.extend(['', f'{title} ({len(items)}):', *(f'  {item}' for item in items)])

    section('RUN PROBLEMS', verdict['problems'])
    if verdict['new']:
        lines.extend(['', f"NEW FAILURES ({len(verdict['new'])}):"])
        for test in verdict['new']:
            lines.append(f"  {test['file']} :: {test['name']}")
            detail = [line for line in test['error'].splitlines() if line.strip()]
            lines.extend(f'      {line[:200]}' for line in detail[:8])
    missing = verdict['missing']
    section('FILES WITHOUT A FINISHED RESULT',
            missing[:40] + ([f'... and {len(missing) - 40} more'] if len(missing) > 40 else []))
    section('This branch adds to the known-failures list', added)
    section('Known failures that passed: remove them from test/ci/known_failures.txt',
            [label(key) for key in verdict['passing']])
    section('Known failures whose test is gone: remove them from the list',
            [label(key) for key in verdict['gone']])
    section('Known hangs that finished: remove them from the list', verdict['recovered'])
    section('Known hangs', verdict['hung'])
    section('Not run here, needs another platform', elsewhere)
    section('Known failures', [label(key) for key in verdict['known']])
    return '\n'.join(lines) + '\n'


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('results', type=Path)
    parser.add_argument('--out', type=Path, required=True)
    parser.add_argument('--main-list', type=Path, help="main's known_failures.txt")
    args = parser.parse_args()

    records = [json.loads(path.read_text()) for path in sorted(args.results.rglob('*.json'))]
    jobs = {name: job['result'] for name, job in json.loads(os.environ['NEEDS']).items()}
    known = load_known()
    tests = dart_tests()
    verdict = judge(records, known, tests['linux'] + tests['browser'] + worker_tests(), jobs)
    added = []
    if args.main_list and args.main_list.exists():
        extra = Counter(known) - Counter(load_known(args.main_list))
        added = sorted(f'{kind} {file}' + (f' :: {name}' if name else '')
                       for kind, file, name in extra.elements())
    report = render(verdict, tests['macos'] + tests['windows'], added)
    args.out.write_text(report)
    print(report)
    if summary := os.environ.get('GITHUB_STEP_SUMMARY'):
        with open(summary, 'a') as file:
            file.write(f"```text\n{report[:900_000].replace('```', chr(39) * 3)}```\n")
    return 0 if verdict['ok'] else 1


if __name__ == '__main__':
    sys.exit(main())
