import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:chessever/desktop/events/desktop_events.dart';
import 'package:chessever/desktop/services/desktop_supabase_init.dart';
import 'package:chessever/repository/local_storage/local_storage_repository.dart';
import 'package:chessever/utils/past_winners.dart';

/// The event as the server knows it, and the names its page shows.
typedef PastWinnersQuery = ({String event, String title});

/// An event of the site's directory: its broadcast, or the page itself where
/// there is no broadcast yet.
PastWinnersQuery pastWinnersQuery(EventCardData event) => (
  event: event.groupIds.firstOrNull ?? event.slug,
  title: event.title,
);

/// What an event shows as its past winners.
///
/// Asked when About opens, never at the start of the app, and asked again
/// after ten minutes, so a new winner arrives without a release.
final pastWinnersProvider = FutureProvider.autoDispose
    .family<PastWinnersAnswer, PastWinnersQuery>((ref, query) {
      final link = ref.keepAlive();
      final timer = Timer(const Duration(minutes: 10), link.close);
      ref.onDispose(timer.cancel);
      return resolvePastWinners(
        server: () => _ask(query),
        lastAnswer: () => PastWinnersCache.read(query.event),
        keep: (answer) => PastWinnersCache.keep(query.event, answer),
        builtIn: () => _builtIn(query.title),
      );
    });

/// The server's word first, then the last good answer, then the lists that
/// came with this release. Never an error.
///
/// The page does not wait longer than [patience]. An answer that comes later
/// is kept for the next visit and does not move the open page.
Future<PastWinnersAnswer> resolvePastWinners({
  required Future<Object?> Function() server,
  required Future<Object?> Function() lastAnswer,
  required Future<void> Function(Object answer) keep,
  required Future<PastWinnersAnswer> Function() builtIn,
  Duration patience = const Duration(milliseconds: 1500),
}) async {
  Future<PastWinnersAnswer?> ask() async {
    try {
      final json = await server();
      final answer = PastWinnersAnswer.parse(json);
      if (answer != null) unawaited(keep(json!).catchError((_) {}));
      return answer;
    } catch (_) {
      return null;
    }
  }

  final fresh = await ask().timeout(patience, onTimeout: () => null);
  if (fresh != null) return fresh;
  try {
    final kept = PastWinnersAnswer.parse(await lastAnswer());
    if (kept != null) return kept;
  } catch (_) {
    // An unreadable note from an earlier visit is no answer.
  }
  try {
    return await builtIn();
  } catch (_) {
    return const PastWinnersAnswer.none();
  }
}

Future<Object?> _ask(PastWinnersQuery query) async {
  if (!DesktopSupabaseInit.isInitialized) return null;
  return Supabase.instance.client.rpc(
    'event_past_winners',
    params: {
      'p_event': query.event,
      'p_titles': [query.title],
    },
  );
}

const _folder = 'assets/data/past_winners';

Future<PastWinnersAnswer> _builtIn(String title) async {
  final index = PastWinnersIndex.parse(
    await rootBundle.loadString('$_folder/index.json'),
  );
  final event = index.eventFor([title]);
  if (event == null) return const PastWinnersAnswer.none();
  return PastWinnersAnswer.builtIn(
    event,
    PastWinners.parse(await rootBundle.loadString('$_folder/${event.file}')),
  );
}

/// The last good answers, for when the server cannot be reached.
///
/// Settings are read when the app starts, so this stays small: the newest
/// events that fit in [_room] characters, for a month at most.
abstract final class PastWinnersCache {
  static const _key = 'past_winners_answers';
  static const _room = 64 * 1024;
  static const _age = Duration(days: 30);

  static Future<Object?> read(String event) async {
    final prefs = await SharedPreferencesService.instance.ensureInitialized();
    final entry = _entries(prefs?.getString(_key))[event];
    return entry is Map ? entry['answer'] : null;
  }

  static Future<void> keep(String event, Object answer) async {
    final prefs = await SharedPreferencesService.instance.ensureInitialized();
    if (prefs == null) return;
    await prefs.setString(
      _key,
      add(prefs.getString(_key), event, answer, DateTime.now()),
    );
  }

  /// The stored text with [answer] as its newest entry.
  static String add(String? stored, String event, Object answer, DateTime now) {
    final entries = _entries(stored)..remove(event);
    entries.removeWhere((_, entry) {
      final at = entry is Map ? entry['at'] : null;
      return at is! int ||
          now.difference(DateTime.fromMillisecondsSinceEpoch(at)) > _age;
    });
    entries[event] = {'at': now.millisecondsSinceEpoch, 'answer': answer};
    var text = jsonEncode(entries);
    while (text.length > _room && entries.isNotEmpty) {
      entries.remove(entries.keys.first);
      text = jsonEncode(entries);
    }
    return text;
  }

  static Map<String, dynamic> _entries(String? stored) {
    try {
      final entries = jsonDecode(stored ?? '{}');
      return entries is Map<String, dynamic> ? entries : {};
    } catch (_) {
      return {};
    }
  }
}
