import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:chessever/desktop/services/chesscom_archive.dart';
import 'package:chessever/desktop/services/desktop_supabase_init.dart';

typedef ChesscomArchiveData = ({List<ChesscomEdition> editions, bool fallback});

final chesscomArchiveProvider = FutureProvider.autoDispose<ChesscomArchiveData>(
  (ref) async {
    final refresh = Timer(const Duration(minutes: 30), ref.invalidateSelf);
    ref.onDispose(refresh.cancel);
    return loadChesscomArchive();
  },
);

// Keep historical sources, game links, bonus awards and Chess.com Open in
// the audited archive. New published editions are served by Events.
Future<ChesscomArchiveData> loadChesscomArchive() async {
  final data =
      jsonDecode(
            await rootBundle.loadString(
              'assets/site_pages/chesscom_events.json',
            ),
          )
          as Map<String, dynamic>;
  final saved = (data['editions'] as List).cast<Map<String, dynamic>>();
  return refreshChesscomArchive(saved, _publishedResults);
}

Future<List<Map<String, dynamic>>> _publishedResults(String since) async {
  if (!DesktopSupabaseInit.isInitialized) {
    throw StateError('Events is offline');
  }
  const pageSize = 100;
  final rows = <Map<String, dynamic>>[];
  while (true) {
    final page = await Supabase.instance.client
        .from('event_series_editions')
        .select('id,series_slug,starts_on,archived_result')
        .eq('published', true)
        .eq('date_verified', true)
        .inFilter('series_slug', chesscomCompetitions.keys.toList())
        .gte('starts_on', since)
        .not('archived_result', 'is', null)
        .order('starts_on', ascending: false)
        .order('id')
        .range(rows.length, rows.length + pageSize - 1)
        .timeout(const Duration(seconds: 8));
    rows.addAll(page);
    if (page.length < pageSize) return rows;
  }
}

Future<ChesscomArchiveData> refreshChesscomArchive(
  List<Map<String, dynamic>> saved,
  Future<List<Map<String, dynamic>>> Function(String since) fetch,
) async {
  final baseline = {
    for (final row in saved) row['id'] as String: ChesscomEdition.fromJson(row),
  };
  final since = saved
      .map((e) => e['date'] as String)
      .reduce((a, b) => a.compareTo(b) > 0 ? a : b);
  final byId = {...baseline};
  var fallback = false;
  try {
    // Include the cutoff itself so an empty response (e.g. a missing public
    // read grant) cannot silently look like a successfully refreshed archive.
    final rows = await fetch(since);
    if (rows.isEmpty) fallback = true;
    for (final row in rows) {
      try {
        final result = row['archived_result'] as Map<String, dynamic>;
        if (row['id'] != result['id'] ||
            row['series_slug'] != result['series'] ||
            row['starts_on'] != result['date'] ||
            result['dateVerified'] == false ||
            !chesscomCompetitions.containsKey(result['series']) ||
            (result['awards'] as List).any(
              (a) => a['currency'] != 'USD' || (a['amount'] as num) <= 0,
            )) {
          fallback = true;
          continue;
        }
        final edition = ChesscomEdition.fromJson(result);
        if (edition.awards.isEmpty && edition.resultWinner == null) continue;
        byId.putIfAbsent(edition.id, () => edition);
      } on Object {
        // A malformed edition should never hide unrelated results.
        fallback = true;
      }
    }
  } on Object {
    fallback = true;
  }
  final editions =
      byId.values.toList()..sort((a, b) {
        final date = b.date.compareTo(a.date);
        return date == 0 ? a.id.compareTo(b.id) : date;
      });
  return (editions: editions, fallback: fallback);
}
