#!/usr/bin/env python3
"""Tests for the verdict in merge_test_results.py and the parsing it relies on.

Kept out of scripts/ci, whose test_*.py files all gate the App Store release.
"""
import json
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / 'scripts/ci'))

from merge_test_results import judge, render
from run_tests import parse_flutter, parse_node, run

A, B = 'test/a_test.dart', 'test/b_test.dart'
OK = {'flutter': 'success', 'worker': 'success'}


def test(file, name, result='pass', error=''):
    return {'file': file, 'name': name, 'result': result, 'ms': 1, 'error': error}


def record(tests, status='complete', files=None, identifier='shard-0'):
    return {'id': identifier, 'status': status, 'exit': 1, 'limit': 60, 'seconds': 1,
            'files': files or sorted({t['file'] for t in tests}), 'tests': tests}


class Verdict(unittest.TestCase):
    def test_green_when_everything_finished(self):
        self.assertTrue(judge([record([test(A, 'x'), test(B, 'y')])], [A, B], OK)['ok'])

    def test_failure_is_red_and_named(self):
        verdict = judge([record([test(A, 'x', 'fail'), test(A, 'y')])], [A], OK)
        self.assertFalse(verdict['ok'])
        self.assertIn(f'{A} :: x', render(verdict))

    def test_missing_shard_is_red(self):
        verdict = judge([record([test(A, 'x')])], [A, B], OK)
        self.assertFalse(verdict['ok'])
        self.assertEqual(verdict['missing'], [B])

    def test_no_results_at_all_is_red(self):
        self.assertFalse(judge([], [A], OK)['ok'])

    def test_crashed_or_timed_out_shard_is_red_even_when_its_tests_passed(self):
        for status in ('crash', 'timeout'):
            self.assertFalse(judge([record([test(A, 'x')], status)], [A], OK)['ok'])

    def test_failed_cancelled_or_skipped_job_is_red(self):
        for result in ('failure', 'cancelled', 'skipped'):
            jobs = {**OK, 'flutter': result}
            self.assertFalse(judge([record([test(A, 'x')])], [A], jobs)['ok'])


class Parsing(unittest.TestCase):
    ROOT = Path('/repo')

    def events(self, *tail):
        return [json.dumps(event) for event in (
            {'type': 'suite', 'time': 0, 'suite': {'id': 0, 'path': '/repo/' + A}},
            {'type': 'testStart', 'time': 1, 'test': {'id': 1, 'name': 'loading /repo/' + A, 'suiteID': 0}},
            *tail)]

    def test_bundled_test_counts_for_its_own_file(self):
        tests, *_ = parse_flutter([json.dumps(event) for event in (
            {'type': 'suite', 'time': 0, 'suite': {'id': 0, 'path': '/repo/.dart_tool/test_bundles/plain_0_test.dart'}},
            {'type': 'testStart', 'time': 1, 'test': {'id': 1, 'name': f'{B} group name', 'suiteID': 0}},
            {'type': 'testDone', 'time': 3, 'testID': 1, 'result': 'success', 'hidden': False, 'skipped': False})],
            self.ROOT)
        self.assertEqual((tests[0]['file'], tests[0]['name']), (B, 'group name'))

    def test_load_failure_gets_a_stable_name(self):
        tests, done, success = parse_flutter(self.events(
            {'type': 'error', 'time': 2, 'testID': 1, 'error': 'boom', 'stackTrace': ''},
            {'type': 'testDone', 'time': 3, 'testID': 1, 'result': 'error', 'hidden': False, 'skipped': False},
            {'type': 'done', 'time': 4, 'success': False}), self.ROOT)
        self.assertEqual((tests[0]['file'], tests[0]['name'], tests[0]['result']), (A, 'loading ' + A, 'fail'))
        self.assertEqual((done, success), (True, False))

    def test_error_after_the_test_ended_is_a_failure(self):
        done = {'type': 'testDone', 'time': 3, 'testID': 1, 'result': 'success', 'skipped': False}
        error = {'type': 'error', 'time': 4, 'testID': 1, 'error': 'late', 'stackTrace': ''}
        for hidden in (True, False):
            tests, *_ = parse_flutter(self.events({**done, 'hidden': hidden}, error), self.ROOT)
            self.assertEqual([t['result'] for t in tests], ['fail'])
            self.assertIn('late', tests[0]['error'])

    def test_error_of_a_retried_test_that_passed_is_not_a_failure(self):
        tests, *_ = parse_flutter(self.events(
            {'type': 'error', 'time': 2, 'testID': 1, 'error': 'first try', 'stackTrace': ''},
            {'type': 'testDone', 'time': 3, 'testID': 1, 'result': 'success', 'hidden': False, 'skipped': False}),
            self.ROOT)
        self.assertEqual([t['result'] for t in tests], ['pass'])

    def test_node_file_that_exits_early_is_a_failure(self):
        event = {'type': 'test', 'file': '/repo/web/a_test.mjs', 'name': '/repo/web/a_test.mjs',
                 'result': 'pass', 'ms': 1, 'error': ''}
        self.assertEqual(parse_node([json.dumps(event)], self.ROOT)[0][0]['result'], 'fail')

    def test_events_written_while_stopping_a_hung_run_are_left_out(self):
        script = ('import signal, sys, time; f = open(sys.argv[1], "a", buffering=1); f.write("before\\n");'
                  'signal.signal(signal.SIGTERM, lambda *_: (f.write("after\\n"), sys.exit(1))); time.sleep(60)')
        with tempfile.TemporaryDirectory() as folder:
            events = Path(folder) / 'events'
            self.assertEqual(run([sys.executable, '-c', script, str(events)], 2, events), (None, ['before']))
            self.assertIn('after', events.read_text())

    def test_cut_off_run_has_an_unfinished_test_and_no_total(self):
        tests, done, _ = parse_flutter([*self.events(), '{"type":"testDo'], self.ROOT)
        self.assertEqual(tests[0]['result'], 'unfinished')
        self.assertFalse(done)


if __name__ == '__main__':
    unittest.main()
