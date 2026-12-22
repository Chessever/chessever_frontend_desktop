#!/usr/bin/env python3
"""Run one group of the test suite for .github/workflows/tests.yml.

Groups: `shard` (one slice of the ordinary Flutter tests), `browser` (tests
marked @TestOn('browser')), `hangs` (files listed as `hang` in
test/ci/known_failures.txt, each alone with a time limit) and `worker` (the
Node tests of the web Worker).

Writes <out>/<id>.json with one entry per test. merge_test_results.py turns
those into a verdict. This script exits 0 when the group ran to the end, also
when tests failed, and 1 when it crashed or ran out of time.
"""
import argparse
import json
import os
import re
import signal
import subprocess
import sys
import tempfile
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
KNOWN = ROOT / 'test/ci/known_failures.txt'
KINDS = ('fail', 'flaky', 'hang')
# @TestOn selector -> where the file runs. An unknown selector stops the run.
PLATFORMS = {None: 'linux', 'vm': 'linux', 'linux': 'linux', 'browser': 'browser',
             'mac-os': 'macos', 'windows': 'windows'}
TEST_ON = re.compile(r'''^@TestOn\(\s*['"](.+?)['"]\s*\)''', re.M)


def load_known(path=KNOWN):
    """Return [(kind, file, name)]."""
    entries = []
    for number, line in enumerate(Path(path).read_text().splitlines(), 1):
        if not line.strip() or line.startswith('#'):
            continue
        kind, _, rest = line.partition(' ')
        file, separator, name = rest.partition(' :: ')
        if kind not in KINDS or not file or not separator:
            raise SystemExit(f'{path}:{number}: cannot read: {line}')
        entries.append((kind, file, name))
    return entries


def dart_tests(root=ROOT):
    """Return {platform: [files]} for every Dart test in the checkout."""
    found = {platform: [] for platform in set(PLATFORMS.values())}
    for path in sorted((root / 'test').rglob('*_test.dart')):
        match = TEST_ON.search(path.read_text())
        selector = match.group(1) if match else None
        if selector not in PLATFORMS:
            raise SystemExit(f'{path}: add @TestOn({selector!r}) to PLATFORMS in {__file__}')
        found[PLATFORMS[selector]].append(path.relative_to(root).as_posix())
    return found


def worker_tests(root=ROOT):
    names = subprocess.run(
        ['git', 'ls-files', '*.test.mjs', '*_test.mjs'],
        cwd=root, check=True, capture_output=True, text=True).stdout.split()
    # tool/board_3d has its own npm project and lockfile.
    return sorted(name for name in names if not name.startswith('tool/'))


def split(files, total, root=ROOT):
    """Spread files over shards: a fixed cost to compile each, plus its size."""
    shards = [[0, []] for _ in range(total)]
    cost = {file: 20_000 + (root / file).stat().st_size for file in files}
    for file in sorted(files, key=lambda f: (-cost[f], f)):
        lightest = min(shards, key=lambda shard: shard[0])
        lightest[0] += cost[file]
        lightest[1].append(file)
    return [sorted(shard[1]) for shard in shards]


BUNDLED = re.compile(r'^(test/\S+_test\.dart) (?=\S)')


def identify(test, suites, root):
    """Return (file, name); in a bundle the file is the outermost group."""
    name = one_line(test['name'].replace(f'{root}/', ''))
    bundled = BUNDLED.match(name)
    return (bundled.group(1), name[bundled.end():]) if bundled else (suites.get(test['suiteID'], '?'), name)


def one_line(text):
    return ' '.join(str(text).split())


def relative(path, root=ROOT):
    path = str(path or '').removeprefix('file://')
    return path.removeprefix(f'{root}/')


def parse_flutter(lines, root=ROOT):
    """Turn package:test JSON events into (tests, saw_done, success)."""
    suites, started, errors, printed, ended, tests = {}, {}, {}, {}, {}, []
    done = success = None
    for line in lines:
        try:
            event = json.loads(line)
        except ValueError:
            continue  # a line cut short when the run was stopped
        if not isinstance(event, dict):
            continue
        kind = event.get('type')
        if kind == 'suite':
            suites[event['suite']['id']] = relative(event['suite'].get('path'), root)
        elif kind == 'testStart':
            started[event['test']['id']] = (event['test'], event['time'])
        elif kind == 'error':
            message = f"{event['error']}\n{event.get('stackTrace', '')}"
            errors.setdefault(event['testID'], []).append(message)
            late = ended.get(event['testID'])
            if late:
                # It failed after it had finished, or its process died then.
                if late not in tests:
                    tests.append(late)
                late.update(result='fail', error=f"{late['error']}\nAfter the test ended: {message}"[-3000:])
        elif kind == 'print' and 'EXCEPTION CAUGHT' in event['message']:
            # testWidgets prints the exception; its error only says "see above".
            # The last one ended the test, earlier ones are often harmless.
            printed[event['testID']] = event['message']
        elif kind == 'testDone':
            test, begun = started.pop(event['testID'])
            failed = event['result'] != 'success'
            file, name = identify(test, suites, root)
            ended[event['testID']] = record = {
                'file': file,
                'name': name,
                'result': 'fail' if failed else 'skip' if event['skipped'] else 'pass',
                'ms': event['time'] - begun,
                'error': '\n'.join([*filter(None, [printed.get(event['testID'])]),
                                    *errors.get(event['testID'], [])])[:3000] if failed else '',
            }
            if failed or not event['hidden']:
                tests.append(record)
        elif kind == 'done':
            done, success = True, event.get('success')
    for test, _ in started.values():
        file, name = identify(test, suites, root)
        tests.append({'file': file, 'name': name, 'result': 'unfinished', 'ms': 0, 'error': ''})
    return tests, bool(done), success


def parse_node(lines, root=ROOT):
    tests, done = [], False
    for line in lines:
        try:
            event = json.loads(line)
        except ValueError:
            continue
        if event['type'] == 'done':
            done = True
            continue
        test = {'file': relative(event['file'], root),
                'name': one_line(relative(event['name'], root)),
                'result': event['result'], 'ms': event['ms'], 'error': event['error'][:3000]}
        if test['name'] == test['file'] and test['result'] != 'fail':
            # Node passes a file that exits before it reports any test.
            test.update(result='fail', error='The file ended without reporting a test.')
        tests.append(test)
    success = not any(test['result'] == 'fail' for test in tests)
    return tests, done, success


def read_lines(path):
    return path.read_text(errors='replace').splitlines() if path.exists() else []


def run(command, limit, events):
    """Return (exit code, event lines); the code is None when time ran out.

    After a timeout the lines end where the command was stopped, because
    stopping it makes tests that were fine report errors.
    """
    print('+', ' '.join(command[:9]), '...' if len(command) > 9 else '', flush=True)
    process = subprocess.Popen(command, cwd=ROOT, start_new_session=True)
    try:
        return process.wait(timeout=limit), read_lines(events)
    except subprocess.TimeoutExpired:
        lines = read_lines(events)
        for sign, grace in ((signal.SIGTERM, 15), (signal.SIGKILL, 15)):
            try:
                os.killpg(process.pid, sign)
            except ProcessLookupError:
                break
            try:
                process.wait(timeout=grace)
            except subprocess.TimeoutExpired:
                pass
        return None, lines


def execute(identifier, files, limit, out, platform=(), node=False):
    with tempfile.TemporaryDirectory() as folder:
        events = Path(folder) / 'events.jsonl'
        if node:
            command = ['node', '--test', '--test-reporter=spec', '--test-reporter-destination=stdout',
                       '--test-reporter=./scripts/ci/node_test_reporter.mjs',
                       f'--test-reporter-destination={events}', *files]
        else:
            command = ['flutter', 'test', '--no-pub', f'--concurrency={os.cpu_count() or 2}',
                       '--reporter=failures-only', f'--file-reporter=json:{events}',
                       *platform, *files]
        begun = time.monotonic()
        code, lines = run(command, limit, events) if files else (0, [])
    tests, done, success = (parse_node if node else parse_flutter)(lines)
    if code is None:
        status = 'timeout'
    elif done and tests and (code, success, any(test['result'] == 'fail' for test in tests)) in (
            (0, True, False), (1, False, True)):
        status = 'complete'
    else:
        status = 'crash'
    seconds = round(time.monotonic() - begun)
    record = {'id': identifier, 'status': status, 'exit': code, 'limit': limit,
              'seconds': seconds, 'files': files, 'tests': tests}
    out.mkdir(parents=True, exist_ok=True)
    (out / f'{identifier}.json').write_text(json.dumps(record))
    print(f'{identifier}: {status}, exit {code}, {len(files)} files, {len(tests)} tests, {seconds} s')
    return status


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('group', choices=('shard', 'browser', 'hangs', 'worker'))
    parser.add_argument('--index', type=int, default=0)
    parser.add_argument('--total', type=int, default=1)
    parser.add_argument('--limit', type=int, default=1200, help='seconds')
    parser.add_argument('--out', type=Path, default=ROOT / 'build/test-results')
    args = parser.parse_args()

    if args.group == 'worker':
        return execute('worker', worker_tests(), args.limit, args.out, node=True) != 'complete'
    tests = dart_tests()
    hangs = sorted({file for kind, file, _ in load_known() if kind == 'hang'})
    if args.group == 'hangs':
        statuses = [execute(f'hang-{Path(file).stem}', [file], args.limit, args.out)
                    for file in hangs if file in tests['linux']]
        return any(status == 'crash' for status in statuses)
    if args.group == 'browser':
        return execute('browser', tests['browser'], args.limit, args.out,
                       platform=('--platform=chrome', '--wasm')) != 'complete'
    files = split([file for file in tests['linux'] if file not in hangs], args.total)[args.index]
    return execute(f'shard-{args.index}', files, args.limit, args.out) != 'complete'


if __name__ == '__main__':
    sys.exit(main())
