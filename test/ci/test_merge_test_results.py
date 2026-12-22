#!/usr/bin/env python3
"""Tests for the verdict in merge_test_results.py and the parsing it relies on.

Kept out of scripts/ci, whose test_*.py files all gate the App Store release.
"""
import json
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / 'scripts/ci'))

from merge_test_results import judge, render
from run_tests import parse_flutter

A, B = 'test/a_test.dart', 'test/b_test.dart'
OK = {'flutter': 'success', 'worker': 'success'}


def test(file, name, result='pass', error=''):
    return {'file': file, 'name': name, 'result': result, 'ms': 1, 'error': error}


def record(tests, status='complete', files=None, identifier='shard-0'):
    return {'id': identifier, 'status': status, 'exit': 1, 'limit': 60, 'seconds': 1,
            'files': files or sorted({t['file'] for t in tests}), 'tests': tests}


class Verdict(unittest.TestCase):
    def test_green_when_everything_finished(self):
        self.assertTrue(judge([record([test(A, 'x'), test(B, 'y')])], [], [A, B], OK)['ok'])

    def test_new_failure_is_red_and_named(self):
        verdict = judge([record([test(A, 'x', 'fail'), test(A, 'y')])], [], [A], OK)
        self.assertFalse(verdict['ok'])
        self.assertIn(f'{A} :: x', render(verdict, [], []))

    def test_known_failure_is_green(self):
        records = [record([test(A, 'x', 'fail'), test(A, 'y')])]
        for kind in ('fail', 'flaky'):
            self.assertTrue(judge(records, [(kind, A, 'x')], [A], OK)['ok'])

    def test_second_failure_of_the_same_name_is_new(self):
        records = [record([test(A, 'x', 'fail'), test(A, 'x', 'fail'), test(A, 'y')])]
        self.assertFalse(judge(records, [('fail', A, 'x')], [A], OK)['ok'])

    def test_missing_shard_is_red(self):
        verdict = judge([record([test(A, 'x')])], [], [A, B], OK)
        self.assertFalse(verdict['ok'])
        self.assertEqual(verdict['missing'], [B])

    def test_no_results_at_all_is_red(self):
        self.assertFalse(judge([], [], [A], OK)['ok'])

    def test_crashed_or_timed_out_shard_is_red_even_when_its_tests_passed(self):
        for status in ('crash', 'timeout'):
            self.assertFalse(judge([record([test(A, 'x')], status)], [], [A], OK)['ok'])

    def test_failed_cancelled_or_skipped_job_is_red(self):
        for result in ('failure', 'cancelled', 'skipped'):
            jobs = {**OK, 'flutter': result}
            self.assertFalse(judge([record([test(A, 'x')])], [], [A], jobs)['ok'])

    def test_hang_entry_excuses_a_timeout_but_not_a_failure(self):
        good = record([test(A, 'x')])
        known = [('hang', B, None)]
        stuck = record([test(B, 'y', 'unfinished')], 'timeout', [B], 'hang-b')
        self.assertTrue(judge([good, stuck], known, [A, B], OK)['ok'])
        failed = record([test(B, 'z', 'fail'), test(B, 'y', 'unfinished')], 'timeout', [B], 'hang-b')
        self.assertFalse(judge([good, failed], known, [A, B], OK)['ok'])

    def test_fixed_known_failure_is_reported_but_green(self):
        verdict = judge([record([test(A, 'x')])], [('fail', A, 'x'), ('fail', A, 'old')], [A], OK)
        self.assertTrue(verdict['ok'])
        self.assertEqual((verdict['passing'], verdict['gone']), ([(A, 'x')], [(A, 'old')]))


class Parsing(unittest.TestCase):
    ROOT = Path('/repo')

    def events(self, *tail):
        return [json.dumps(event) for event in (
            {'type': 'suite', 'time': 0, 'suite': {'id': 0, 'path': '/repo/' + A}},
            {'type': 'testStart', 'time': 1, 'test': {'id': 1, 'name': 'loading /repo/' + A, 'suiteID': 0}},
            *tail)]

    def test_load_failure_gets_a_stable_name(self):
        tests, done, success = parse_flutter(self.events(
            {'type': 'error', 'time': 2, 'testID': 1, 'error': 'boom', 'stackTrace': ''},
            {'type': 'testDone', 'time': 3, 'testID': 1, 'result': 'error', 'hidden': False, 'skipped': False},
            {'type': 'done', 'time': 4, 'success': False}), self.ROOT)
        self.assertEqual((tests[0]['file'], tests[0]['name'], tests[0]['result']), (A, 'loading ' + A, 'fail'))
        self.assertEqual((done, success), (True, False))

    def test_cut_off_run_has_an_unfinished_test_and_no_total(self):
        tests, done, _ = parse_flutter([*self.events(), '{"type":"testDo'], self.ROOT)
        self.assertEqual(tests[0]['result'], 'unfinished')
        self.assertFalse(done)


if __name__ == '__main__':
    unittest.main()
