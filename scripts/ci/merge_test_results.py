#!/usr/bin/env python3
"""Merge the results of run_tests.py into one verdict.

Red (exit 1) when a test fails, when any test file in the checkout has no
finished result (a group that crashed, ran out of time or never started must
never look like a pass), or when the suite outgrew its budget.
"""
import argparse
import json
import os
import sys
from collections import Counter
from pathlib import Path

from run_tests import BUDGET, dart_tests, over_budget, worker_tests


def judge(records, expected, jobs):
    """Return the verdict as a dict. `jobs` maps each needed job to its result."""
    problems, failed, finished, totals, skipped = [], [], set(), Counter(), []
    for job, result in sorted(jobs.items()):
        if result != 'success':
            problems.append(f'Job "{job}" ended as: {result}')
    for record in sorted(records, key=lambda r: r['id']):
        status = record['status']
        if status == 'timeout':
            problems.append(f"{record['id']} ran out of time after {record['limit']} s")
        elif status != 'complete':
            problems.append(f"{record['id']} crashed (exit {record['exit']}) before reporting a total")
        for test in record['tests']:
            if test['result'] == 'unfinished':
                problems.append(f"Did not finish: {test['file']} :: {test['name']}")
                continue
            totals[test['result']] += 1
            if status == 'complete':
                finished.add(test['file'])
            if test['result'] == 'fail':
                failed.append(test)
            elif test['result'] == 'skip':
                skipped.append(f"{test['file']} :: {test['name']}")
    missing = sorted(set(expected) - finished)
    if missing:
        problems.append(f'{len(missing)} test files have no finished result')
    if not totals['pass']:
        problems.append('No test passed at all')
    seconds = sum(test['ms'] or 0 for record in records for test in record['tests']) / 1000
    return {'ok': not problems and not failed, 'problems': problems, 'failed': failed,
            'missing': missing, 'totals': totals, 'skipped': sorted(skipped), 'seconds': seconds}


def render(verdict, elsewhere=()):
    totals = verdict['totals']
    lines = ['PASS' if verdict['ok'] else f"FAIL: {len(verdict['failed'])} failures"
             + (', and the run is INCOMPLETE or over budget' if verdict['problems'] else ''),
             f"{totals['pass']} passed, {totals['fail']} failed, {totals['skip']} skipped, "
             f"{verdict['seconds']:.0f} s of test time (budget {BUDGET['seconds']} s)"]

    def section(title, items, most=40):
        if items:
            more = [f'  ... and {len(items) - most} more'] if len(items) > most else []
            lines.extend(['', f'{title} ({len(items)}):', *(f'  {item}' for item in items[:most]), *more])

    section('PROBLEMS', verdict['problems'])
    if verdict['failed']:
        lines.extend(['', f"FAILURES ({len(verdict['failed'])}):"])
        for test in verdict['failed']:
            lines.append(f"  {test['file']} :: {test['name']}")
            detail = [line for line in test['error'].splitlines() if line.strip()]
            lines.extend(f'      {line[:200]}' for line in detail[:8])
    section('FILES WITHOUT A FINISHED RESULT', verdict['missing'])
    section('Not run here, needs another platform', elsewhere)
    section('Skipped', verdict['skipped'])
    return '\n'.join(lines) + '\n'


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('results', type=Path)
    parser.add_argument('--out', type=Path, required=True)
    args = parser.parse_args()

    records = [json.loads(path.read_text()) for path in sorted(args.results.rglob('*.json'))]
    jobs = {name: job['result'] for name, job in json.loads(os.environ['NEEDS']).items()}
    tests = dart_tests()
    verdict = judge(records, tests['linux'] + tests['browser'] + worker_tests(), jobs)
    verdict['problems'] += over_budget(verdict['seconds'])
    verdict['ok'] = verdict['ok'] and not verdict['problems']
    report = render(verdict, tests['macos'] + tests['windows'])
    args.out.write_text(report)
    print(report)
    if summary := os.environ.get('GITHUB_STEP_SUMMARY'):
        with open(summary, 'a') as file:
            file.write(f"```text\n{report[:900_000].replace('```', chr(39) * 3)}```\n")
    return 0 if verdict['ok'] else 1


if __name__ == '__main__':
    sys.exit(main())
