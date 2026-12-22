#!/usr/bin/env python3
"""Pick and run the tests worth running before a push. See scripts/quick_tests.sh.

Selected are the core set (test/ci/core_tests.txt) and the tests that reach a
file changed since origin/main through Dart imports, nearest first, up to a cap.
"""
import argparse
import json
import re
import subprocess
import sys
import time
from collections import deque
from pathlib import Path
from urllib.parse import unquote, urlparse

from bundle_tests import BINDING, write_bundles
from run_tests import PLATFORMS, ROOT, TEST_ON, load_known, parse_flutter, worker_tests

LOGS = ROOT / '.dart_tool/quick_tests'
CORE = ROOT / 'test/ci/core_tests.txt'
DIRECTIVE = re.compile(r'''^\s*(?:import|export|part)\s+(?!of\b)([^;]+);''', re.M)
QUOTED = re.compile(r'''['"]([^'"]+)['"]''')
HERE = {'darwin': 'macos', 'win32': 'windows'}.get(sys.platform, 'linux')
# A bundle a worker of the Mac's test queue (~/.local/bin/flutter), which gives
# a run of up to 25 paths four of them.
BUNDLES = 4
# Most affected files to run besides the core set. Widget tests cost ten times more.
WIDGET_CAP, PLAIN_CAP = 12, 40


def git(*arguments):
    return subprocess.run(['git', *arguments], cwd=ROOT, check=True, capture_output=True, text=True).stdout


def changed_files(base):
    start = git('merge-base', base, 'HEAD').strip()
    # Without rename detection a moved file counts as deleted and added.
    names = git('diff', '--name-only', '--no-renames', '-z', start) + git('ls-files', '-o', '--exclude-standard', '-z')
    return start, sorted(set(filter(None, names.split('\0'))))


def only_version_changed(start):
    lines = git('diff', '-U0', start, '--', 'pubspec.yaml').splitlines()
    edits = [line for line in lines if re.match(r'[+-](?![+-]{2} )', line)]
    return all(re.match(r'[+-]version:', line) for line in edits)


def local_packages():
    """Return {package name: its lib folder} for the packages in this repo."""
    config = ROOT / '.dart_tool/package_config.json'
    found = {'chessever': 'lib'}
    if config.exists():
        for package in json.loads(config.read_text())['packages']:
            uri = package['rootUri']
            root = Path(unquote(urlparse(uri).path)) if uri.startswith('file:') else config.parent / uri
            root = root.resolve()
            if root.is_relative_to(ROOT):
                found[package['name']] = (root / package.get('packageUri', '')).relative_to(ROOT).as_posix()
    return found


def import_graph():
    """Return ({file: files importing it}, {file: text}). Deleted files stay in as targets."""
    packages, importers, texts = local_packages(), {}, {}
    names = git('ls-files', '-c', '-o', '--exclude-standard', '-z', 'lib', 'test', 'third_party').split('\0')
    for name in sorted(set(names)):
        path = ROOT / name
        if not name.endswith('.dart') or not path.exists():
            continue
        texts[name] = text = path.read_text(errors='replace')
        for directive in DIRECTIVE.findall(text):
            for uri in QUOTED.findall(directive):  # conditional imports name several
                if uri.startswith('package:'):
                    package, _, rest = uri[len('package:'):].partition('/')
                    if package not in packages:
                        continue
                    target = Path(packages[package]) / rest
                elif uri.startswith('dart:') or not uri.endswith('.dart'):
                    continue
                else:
                    target = (path.parent / uri).resolve()
                    if not target.is_relative_to(ROOT):
                        continue
                    target = target.relative_to(ROOT)
                importers.setdefault(target.as_posix(), set()).add(name)
    return importers, texts


def reach(sources, importers):
    """Return {file: import steps from the nearest source}."""
    distance = dict.fromkeys(sources, 0)
    queue = deque(sources)
    while queue:
        file = queue.popleft()
        for importer in importers.get(file, ()):
            if importer not in distance:
                distance[importer] = distance[file] + 1
                queue.append(importer)
    return distance


def runs_here(text):
    match = TEST_ON.search(text)
    selector = match.group(1) if match else None
    return selector in (None, 'vm') or PLATFORMS.get(selector) == HERE


def select(changed, version_only):
    """Return (tests to run, tests left out, notes)."""
    importers, texts = import_graph()
    sources, notes = {}, []
    for name in changed:
        if name.endswith('flutter_test_config.dart'):
            folder = name.rpartition('/')[0] + '/'
            sources.update((test, 0) for test in texts if test.startswith(folder) and test.endswith('_test.dart'))
        elif name.endswith('.dart'):
            sources[name] = 0
        elif name == 'pubspec.yaml' or name == 'pubspec.lock':
            if not version_only:
                notes.append(f'{name} changed: dependencies are only checked by the core set here')
        elif not name.endswith('.md') and len(Path(name).name) > 4:
            # An asset, script or fixture: whatever names it, by path or by file name.
            sources.update((file, 0) for file, text in texts.items() if Path(name).name in text)
    distance = reach(sources, importers)
    core = [line for line in CORE.read_text().splitlines() if line and not line.startswith('#')]
    gone = [file for file in core if file not in texts]
    if gone:
        raise SystemExit(f'{CORE.relative_to(ROOT)} lists files that do not exist: {", ".join(gone)}')
    core = [file for file in core if runs_here(texts[file])]
    affected = [file for file in distance if file.startswith('test/') and file.endswith('_test.dart') and file in texts]
    hangs = {file for kind, file, _ in load_known() if kind == 'hang'}
    affected = [file for file in affected if file not in hangs]
    browser = [file for file in affected if not runs_here(texts[file])]
    if browser:
        notes.append(f'{len(browser)} affected tests need a browser or another system; GitHub runs those')
    extra = sorted((file for file in affected if file not in core and file not in browser),
                   key=lambda file: (distance[file], len(texts[file]), file))
    chosen, room = [], {True: WIDGET_CAP, False: PLAIN_CAP}
    for file in extra:
        widget = bool(BINDING.search(texts[file]))
        if room[widget]:
            room[widget] -= 1
            chosen.append(file)
    return core + chosen, [file for file in extra if file not in chosen], notes, len(core)


def run_worker_tests():
    print('+ node --test (web Worker)', flush=True)
    return subprocess.run(['node', '--test', '--test-reporter=dot', *worker_tests()], cwd=ROOT).returncode


def flutter_test(paths):
    """Run these paths. Return (failures, known failures, all tests, finished, seconds)."""
    LOGS.mkdir(parents=True, exist_ok=True)
    events = LOGS / 'events.jsonl'
    events.unlink(missing_ok=True)
    with (LOGS / 'output.txt').open('w') as output:
        # Plain `flutter`, so the queue on this Mac decides when it starts.
        code = subprocess.run(['flutter', 'test', '--no-pub', f'--concurrency={BUNDLES}',
                               '--reporter=failures-only', f'--file-reporter=json:{events}', *paths],
                              cwd=ROOT, stdout=output, stderr=subprocess.STDOUT).returncode
    lines = events.read_text(errors='replace').splitlines() if events.exists() else []
    tests, done, success = parse_flutter(lines)
    known = {(file, name) for _, file, name in load_known()}
    bad = [test for test in tests if test['result'] in ('fail', 'unfinished')]
    old = [test for test in bad if test['result'] == 'fail' and (test['file'], test['name']) in known]
    seconds = max((json.loads(line).get('time', 0) for line in lines if line.endswith('}')), default=0) / 1000
    finished = done and bool(tests) and (bool(bad) or (code == 0 and success))
    return [test for test in bad if test not in old], old, tests, finished, seconds


def main():
    parser = argparse.ArgumentParser(prog='scripts/quick_tests.sh', description=__doc__)
    parser.add_argument('--base', default='origin/main', help='compare with this instead of origin/main')
    parser.add_argument('--list', action='store_true', help='show the selection and run nothing')
    parser.add_argument('files', nargs='*', help='run just these test files, combined')
    args = parser.parse_args()
    begun = time.monotonic()

    changed, left = [], []
    if args.files:
        files = sorted({Path(file).resolve().relative_to(ROOT).as_posix() for file in args.files})
    else:
        start, changed = changed_files(args.base)
        files, left, notes, core = select(changed, only_version_changed(start))
        print(f'{len(changed)} changed files: {len(files) - core} affected test files and {core} core ones')
        for note in notes:
            print(f'Note: {note}')
        if left:
            print(f'Left to GitHub: {len(left)} more test files that reach the change less directly')
    if args.list:
        print('\n'.join(files), *(['', 'Left out:', *left] if left else []), sep='\n')
        return 0

    failed = False
    if any(name.startswith(('web_worker/', 'web/')) or name.endswith('.mjs') for name in changed):
        failed = run_worker_tests() != 0

    bad, old, tests, finished, ran = flutter_test(write_bundles(files, BUNDLES))
    total = time.monotonic() - begun
    broken = sorted({test['file'] for test in bad if test['file'].startswith('test/')})
    if finished and 0 < len(broken) <= 10:
        # Bundled files share a process. Each one's own run decides.
        print(f"Running {len(broken)} files with failures again, alone", flush=True)
        shared = bad
        bad, *_, finished, _ = flutter_test(broken)
        passed = sorted({test['file'] for test in shared} - {test['file'] for test in bad})
        if passed and finished:
            print('Failed together with other files but pass alone:', *passed, sep='\n  ')
    failed = failed or bool(bad) or not finished
    if old:
        print(f'{len(old)} tests failed that already fail on main')
    if bad:
        print(f'\nFAILED ({len(bad)}):')
        for test in bad:
            print(f"  {test['file']} :: {test['name']}")
            detail = [line for line in test['error'].splitlines() if line.strip()]
            print(*(f'      {line[:200]}' for line in detail[:8]), sep='\n')
    if not finished:
        lines = (LOGS / 'output.txt').read_text(errors='replace').splitlines()
        print('The run did not finish. Its last lines:', *lines[-30:], sep='\n  ')
    print(f"\n{'FAIL' if failed else 'PASS'}: {len(tests) - len(bad) - len(old)} of {len(tests)} tests passed "
          f'in {len(files)} files, {time.monotonic() - begun:.0f} s'
          + (f', {total - ran:.0f} s of it waiting for the test queue' if total - ran > 20 else '')
          + (' (full output: .dart_tool/quick_tests/output.txt)' if failed else ''))
    return int(failed)


if __name__ == '__main__':
    sys.exit(main())
