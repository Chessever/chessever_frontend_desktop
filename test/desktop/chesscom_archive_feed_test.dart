import 'package:flutter_test/flutter_test.dart';

import 'package:chessever/desktop/services/chesscom_archive.dart';
import 'package:chessever/desktop/services/chesscom_archive_feed.dart';

Map<String, dynamic> result(String date, int amount) => {
  'id': 'titled-tuesday-$date',
  'date': date,
  'name': 'Titled Tuesday',
  'series': 'titled-tuesday',
  'awards': [
    {
      'name': 'Player',
      'playerId': 'player',
      'category': 'placing',
      'place': 1,
      'amount': amount,
      'currency': 'USD',
    },
  ],
};

Map<String, dynamic> row(Map<String, dynamic> data) => {
  'id': data['id'],
  'series_slug': data['series'],
  'starts_on': data['date'],
  'archived_result': data,
};

void main() {
  final saved = [result('2026-12-01', 2500)];
  final next = row(result('2026-12-08', 2500));
  test(
    'a new result changes rankings and history once and preserves the cutoff',
    () async {
      final data = await refreshChesscomArchive(saved, (since) async {
        expect(since, '2026-12-01');
        return [next, next, row(result('2026-12-01', 1))];
      });
      expect(data.fallback, isFalse);
      expect(data.editions.first.id, next['id']);
      final earnings = chesscomEarnings(data.editions)['player']!;
      expect(earnings.cents, 500000);
      expect(earnings.history, hasLength(2));
      expect(earnings.wins, hasLength(2));
    },
  );
  test('network failure and empty feeds return the dated archive', () async {
    for (final empty in [true, false]) {
      final data = await refreshChesscomArchive(saved, (_) async {
        if (empty) return [];
        throw StateError('offline');
      });
      expect(data.fallback, isTrue);
      expect(data.editions.single.id, saved.single['id']);
    }
  });
  test('invalid records are isolated without losing valid sessions', () async {
    final data = await refreshChesscomArchive(
      saved,
      (_) async => [
        {...next, 'archived_result': null},
        {...next, 'starts_on': '2026-12-09'},
        row(result('2026-12-15', -1)),
        next,
      ],
    );
    expect(data.fallback, isTrue);
    expect(data.editions.map((e) => e.id), [next['id'], saved.single['id']]);
  });
}
