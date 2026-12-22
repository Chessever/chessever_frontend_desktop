#!/usr/bin/env python3
"""Merge the results of run_tests.py into one verdict.

Red (exit 1) when a test fails that test/ci/known_failures.txt does not list,
or when any test file in the checkout has no finished result: a group that
crashed, ran out of time or never started must never look like a pass. Lines a
branch adds to the list are reported and do not excuse anything until merged.
"""
import argparse
import json
import os
import subprocess
import sys
import tempfile
from collections import Counter
from pathlib import Path

from run_tests import KNOWN, ROOT, dart_tests, load_known, worker_tests

# Suites with their own toolchain, which `flutter test` in this repo never ran.
SEPARATE = ('third_party/chessground/test (Flutter package)', 'tool/board_3d/test (npm project)',
            'supabase/functions/**/*_test.ts (Deno)', 'supabase/functions, scripts/ci, tools (Python)')


def judge(records, known, expected, jobs):
    """Return the verdict as a dict. `jobs` maps each needed job to its result."""
    hangs = {file: name for kind, file, name in known if kind == 'hang'}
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
        # Only the listed test may hang; one that hangs earlier is a new problem.
        stuck = [test['name'] for test in record['tests'] if test['result'] == 'unfinished']
        excused = status == 'timeout' and len(files) == 1 and stuck == [hangs.get(files[0])]
        if excused:
            hung.append((files[0], stuck[0]))
            finished.update(files)
        elif status == 'timeout':
            problems.append(f"{record['id']} ran out of time after {record['limit']} s")
        elif status != 'complete':
            problems.append(f"{record['id']} crashed (exit {record['exit']}) before reporting a total")
        for test in record['tests']:
            key = (test['file'], test['name'])
            seen[key, test['result']] += 1
            if test['result'] == 'unfinished':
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
            'hung': sorted(hung), 'missing': missing, 'totals': totals,
            'recovered': sorted(key for key in hangs.items() if key[0] in finished and key not in hung),
            'skipped': sorted(key for key, result in seen if result == 'skip'),
            'passing': [key for key in stale if seen[key, 'pass']],
            'gone': [key for key in stale if not any(seen[key, r] for r in ('pass', 'fail', 'skip'))]}


def git(*arguments):
    return subprocess.run(['git', *arguments], cwd=ROOT, check=True, capture_output=True, text=True).stdout


def split_known(known, base):
    """Split the list into what the base commit already excused and what is new."""
    allowed, kept, added = Counter((file, name) for _, file, name in base), [], []
    for entry in known:
        if allowed[entry[1:]] > 0:
            allowed[entry[1:]] -= 1
            kept.append(entry)
        else:
            added.append(entry)
    return kept, added


def label(key):
    return f'{key[0]} :: {key[1]}'


def render(verdict, elsewhere, added=(), deleted=()):
    totals = verdict['totals']
    lines = ['PASS: no new failures' if verdict['ok'] else
             f"FAIL: {len(verdict['new'])} new failures"
             + (', and the run is INCOMPLETE' if verdict['problems'] else ''),
             f"{totals['pass']} passed, {totals['fail']} failed ({len(verdict['known'])} known, "
             f"{len(verdict['new'])} new), {totals['skip']} skipped, "
             f"{len(verdict['hung'])} known hangs"]

    def section(title, items, most=None):
        if items:
            more = [f'  ... and {len(items) - most} more'] if most and len(items) > most else []
            lines.extend(['', f'{title} ({len(items)}):', *(f'  {item}' for item in items[:most]), *more])

    section('RUN PROBLEMS', verdict['problems'])
    if verdict['new']:
        lines.extend(['', f"NEW FAILURES ({len(verdict['new'])}):"])
        for test in verdict['new']:
            lines.append(f"  {test['file']} :: {test['name']}")
            detail = [line for line in test['error'].splitlines() if line.strip()]
            lines.extend(f'      {line[:200]}' for line in detail[:8])
    section('FILES WITHOUT A FINISHED RESULT', verdict['missing'], most=40)
    section('Lines this branch adds to the known-failures list, which excuse nothing until merged',
            [f'{kind} {file} :: {name}' for kind, file, name in added])
    section('Test files this branch removes or renames', deleted)
    section('Known failures that passed: remove them from test/ci/known_failures.txt',
            [label(key) for key in verdict['passing']])
    section('Known failures whose test is gone: remove them from the list',
            [label(key) for key in verdict['gone']])
    section('Known hangs that did not hang there: check the list',
            [label(key) for key in verdict['recovered']])
    section('Known hangs', [label(key) for key in verdict['hung']])
    section('Not run here, needs another platform', elsewhere)
    section('Not part of this suite', SEPARATE)
    section('Known failures', [label(key) for key in verdict['known']])
    section('Skipped', [label(key) for key in verdict['skipped']])
    return '\n'.join(lines) + '\n'


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('results', type=Path)
    parser.add_argument('--out', type=Path, required=True)
    parser.add_argument('--main', default='origin/main', help='what this commit is compared with')
    args = parser.parse_args()

    records = [json.loads(path.read_text()) for path in sorted(args.results.rglob('*.json'))]
    jobs = {name: job['result'] for name, job in json.loads(os.environ['NEEDS']).items()}
    base = git('merge-base', args.main, 'HEAD').strip()
    listed = KNOWN.relative_to(ROOT).as_posix()
    known, added = load_known(), []
    if git('ls-tree', base, '--', listed):  # absent only before this file first reaches main
        with tempfile.NamedTemporaryFile('w', suffix='.txt') as file:
            file.write(git('show', f'{base}:{listed}'))
            file.flush()
            known, added = split_known(known, load_known(file.name))
    deleted = git('diff', '--name-status', '--diff-filter=DR', '-M', base, 'HEAD', '--', 'test').splitlines()
    tests = dart_tests()
    verdict = judge(records, known, tests['linux'] + tests['browser'] + worker_tests(), jobs)
    report = render(verdict, tests['macos'] + tests['windows'], added, deleted)
    args.out.write_text(report)
    print(report)
    if summary := os.environ.get('GITHUB_STEP_SUMMARY'):
        with open(summary, 'a') as file:
            file.write(f"```text\n{report[:900_000].replace('```', chr(39) * 3)}```\n")
    return 0 if verdict['ok'] else 1


if __name__ == '__main__':
    sys.exit(main())
