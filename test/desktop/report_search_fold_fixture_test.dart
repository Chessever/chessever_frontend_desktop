import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:chessever/desktop/reports/reports_query.dart';

/// Offline checks of `test/fixtures/report_search_fold.json`, the Reports
/// search fold fixture (Trello #1535, contract §3.1). The live matrix
/// (`reports_search_matrix_live_test.dart`, fold step) compares the same
/// fixture with production's `report_search_fold` and with the matrix's own
/// SQL fold.
void main() {
  final fixture =
      jsonDecode(
            File('test/fixtures/report_search_fold.json').readAsStringSync(),
          )
          as Map<String, dynamic>;
  final cases = (fixture['cases'] as List).cast<Map<String, dynamic>>();

  List<String> words(String folded) =>
      folded.isEmpty ? const [] : folded.split(' ');

  test('the fold fixture is well-formed', () {
    expect(cases.length, greaterThan(40));
    final inputs = <String>{};
    for (final entry in cases) {
      final input = entry['input'];
      final fold = entry['fold'];
      final foldDe = entry['fold_de'] ?? fold;
      expect(input, isA<String>(), reason: '$entry');
      expect(fold, isA<String>(), reason: '$entry');
      expect(foldDe, isA<String>(), reason: '$entry');
      expect(inputs.add(input as String), isTrue, reason: 'duplicate $input');
      expect(
        entry.keys.toSet().difference({
          'input',
          'fold',
          'fold_de',
          'client_distinct_words',
        }),
        isEmpty,
        reason: '$entry',
      );
      for (final value in [fold as String, foldDe as String]) {
        // One space between words, none at the ends.
        expect(value, isNot(startsWith(' ')), reason: input);
        expect(value, isNot(endsWith(' ')), reason: input);
        expect(value, isNot(contains('  ')), reason: input);
        // Lower case, no combining mark U+0300-036F, none of the letters the
        // fold spells out, no ä ö ü in the German form.
        expect(value, value.toLowerCase(), reason: input);
        expect(
          RegExp('[\u0300-\u036f]').hasMatch(value),
          isFalse,
          reason: input,
        );
        expect(
          RegExp('[ßẞæœþøđðłŀıħŧ]').hasMatch(value),
          isFalse,
          reason: input,
        );
        // Every word is letters and digits only.
        for (final word in words(value)) {
          expect(
            RegExp(r'^[\p{L}\p{N}]+$', unicode: true).hasMatch(word),
            isTrue,
            reason: '$input: "$word"',
          );
        }
      }
      expect(RegExp('[äöü]').hasMatch(foldDe), isFalse, reason: input);
      // The German form only differs where an umlaut was spelled out, and it
      // has the same number of words.
      expect(words(foldDe).length, words(fold).length, reason: input);
      final distinct = words(fold).toSet().length;
      final client = entry['client_distinct_words'];
      if (client != null) {
        expect(client, isA<int>(), reason: input);
        expect(client as int, greaterThanOrEqualTo(distinct), reason: input);
      }
    }
    // The cases the contract names are all here.
    for (final letter in [
      'ß',
      'ẞ',
      'æ',
      'œ',
      'þ',
      'ø',
      'đ',
      'ð',
      'ł',
      'ŀ',
      'ı',
      'İ',
      'ħ',
      'ŧ',
      'ș',
      'ş',
      'ă',
      'é',
      'ü',
      'ö',
      'ä',
      'й',
      'ё',
      'ό',
      '\u00a0',
      '\u3000',
      '\u2019',
      '-',
    ]) {
      expect(
        cases.any(
          (entry) => (entry['input'] as String).toLowerCase().contains(
            letter.toLowerCase(),
          ),
        ),
        isTrue,
        reason: 'no fixture input holds "$letter"',
      );
    }
    expect(
      cases.any(
        (entry) => RegExp(
          r'\p{Script=Han}',
          unicode: true,
        ).hasMatch(entry['input'] as String),
      ),
      isTrue,
    );
  });

  // The server refuses a query with more than 16 distinct fold words; the
  // client cuts the text before the 17th word it counts. The client's count
  // must split where the fold splits, and may only count more distinct words
  // than the fold (then it cuts earlier), never fewer.
  group('the client counts words as the fold splits them', () {
    // ASCII words no fixture folds to, so they never repeat a fixture word.
    final fillers = [
      for (var i = 0; i < 17; i++)
        'zq${String.fromCharCode(97 + i)}${String.fromCharCode(97 + i)}x',
    ];
    for (final entry in cases) {
      final input = entry['input'] as String;
      final fold = entry['fold'] as String;
      final counted =
          (entry['client_distinct_words'] as int?) ??
          words(fold).toSet().length;
      test(jsonEncode(input), () {
        final room = kReportsQueryMaxWords - counted;
        expect(room, greaterThanOrEqualTo(0));
        final full = [input, ...fillers.take(room)].join(' ');
        // The client turns control characters into spaces and trims.
        final sent =
            full.replaceAll(RegExp(r'[\u0000-\u001F\u007F]'), ' ').trim();
        expect(sent.runes.length, lessThanOrEqualTo(kReportsQueryMaxLength));
        // Exactly 16 counted words: nothing is cut.
        expect(ReportsQuery(q: full).q, sent);
        // One word more: the cut drops exactly that word.
        final over = '$full ${fillers[room]}';
        expect(ReportsQuery(q: over).q, sent);
      });
    }
  });
}
