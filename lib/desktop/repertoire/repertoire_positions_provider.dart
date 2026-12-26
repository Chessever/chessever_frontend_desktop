import 'dart:convert';

// Ported from the phone app's
// `screens/my_space/providers/repertoire_positions_provider.dart`
// (chessever-frontend stable), with desktop import paths. Storage keys and
// JSON shape stay identical to the phone's.
import 'package:chessever/desktop/repertoire/my_repertoire_provider.dart';
import 'package:chessever/desktop/repertoire/repertoire_match.dart';
import 'package:chessever/desktop/repertoire/repertoire_sync_hooks.dart';
import 'package:chessever/repository/local_storage/local_storage_repository.dart';
import 'package:dartchess/dartchess.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class RepertoirePosition {
  RepertoirePosition({
    required this.fen,
    required this.title,
    required List<String> moves,
  }) : moves = List.unmodifiable(moves);

  final String fen;
  final String title;
  final List<String> moves;

  // The clock counters aren't part of the chess position. Legal en-passant
  // rights, castling rights and the side to move are part of the identity.
  static String keyOf(String fen) => repertoirePositionKey(fen);
  String get id => keyOf(fen);

  /// What this one position matches games by: every game whose mainline
  /// passes through it, whatever the move order.
  late final RepertoireMatch match = repertoirePositionMatch(fen);

  Map<String, Object?> toJson() => {'fen': fen, 'title': title, 'moves': moves};

  static RepertoirePosition? fromJson(Object? raw) {
    if (raw is! Map || raw['fen'] is! String || raw['title'] is! String) {
      return null;
    }
    final title = (raw['title'] as String).trim();
    if (title.isEmpty) return null;
    try {
      final fen = Chess.fromSetup(Setup.parseFen(raw['fen'] as String)).fen;
      return RepertoirePosition(
        fen: fen,
        title: title,
        moves: switch (raw['moves']) {
          final List moves => moves.whereType<String>().toList(),
          _ => const [],
        },
      );
    } on FormatException {
      return null;
    } on PositionSetupException {
      return null;
    }
  }
}

enum PositionSave { saved, duplicate, limit, unavailable }

// Keep positions separate from the existing named-opening data and push
// subscriptions. Older clients must not drop positions when editing openings.
final repertoirePositionsProvider = NotifierProvider.family<
  RepertoirePositionsNotifier,
  List<RepertoirePosition>,
  String?
>(RepertoirePositionsNotifier.new);

/// The device key of a scope's saved positions (the phone's).
String repertoirePositionsStorageKey(String? scope) =>
    'my_repertoire_positions_v1:${scope ?? ''}';

/// Reads a scope's saved positions as the device holds them: every row the
/// phone's `fromJson` takes, one per position.
List<RepertoirePosition> decodeRepertoirePositions(String? raw) {
  if (raw == null) return const [];
  try {
    final values = jsonDecode(raw);
    if (values is! List) return const [];
    final seen = <String>{};
    return List.unmodifiable([
      for (final value in values)
        if (RepertoirePosition.fromJson(value) case final position?)
          if (seen.add(position.id)) position,
    ]);
  } on FormatException {
    return const [];
  }
}

String encodeRepertoirePositions(Iterable<RepertoirePosition> positions) =>
    jsonEncode([for (final item in positions) item.toJson()]);

class RepertoirePositionsNotifier
    extends FamilyNotifier<List<RepertoirePosition>, String?> {
  String get _key => repertoirePositionsStorageKey(arg);
  SharedPreferences? get _prefs =>
      SharedPreferencesService.instance.prefsOrNull;
  RepertoireLocalChanges get _sync =>
      ref.read(repertoireLocalChangesProvider(arg));
  bool _writing = false;

  @override
  List<RepertoirePosition> build(String? arg) =>
      decodeRepertoirePositions(_prefs?.getString(_key));

  /// Saves [position]; without [premium] only within
  /// [freeRepertoireEntries], counted with the saved openings.
  Future<PositionSave> save(
    RepertoirePosition position, {
    required bool premium,
  }) async {
    if (state.any((item) => item.id == position.id)) {
      return PositionSave.duplicate;
    }
    if (!premium &&
        repertoireFull(
          openings: ref.read(myRepertoireProvider(arg)).openings.length,
          positions: state.length,
        )) {
      return PositionSave.limit;
    }
    if (!await _write([...state, position])) return PositionSave.unavailable;
    _sync.positionSaved(position);
    return PositionSave.saved;
  }

  /// Removes the position [id]. [undoesAdd]: the reader took their add back
  /// ([RepertoireLocalChanges.positionRemoved]).
  Future<bool> remove(String id, {bool undoesAdd = false}) async {
    final removed = state.where((item) => item.id == id).firstOrNull;
    final saved = await _write(state.where((item) => item.id != id).toList());
    if (saved && removed != null) {
      _sync.positionRemoved(removed, undoesAdd: undoesAdd);
    }
    return saved;
  }

  /// Lands what account sync pulled ([MyRepertoireNotifier.applySynced]).
  Future<void> applySynced(List<RepertoirePosition> next) async {
    final prefs = _prefs;
    if (prefs != null) {
      try {
        await prefs.setString(_key, encodeRepertoirePositions(next));
      } catch (_) {
        // The next pull rewrites the device's copy.
      }
    }
    state = List.unmodifiable(next);
  }

  Future<bool> _write(List<RepertoirePosition> next) async {
    final prefs = _prefs;
    if (prefs == null || _writing) return false;
    _writing = true;
    var savedLocally = false;
    try {
      savedLocally = await prefs.setString(
        _key,
        encodeRepertoirePositions(next),
      );
      if (!savedLocally) return false;
      // A repertoire starred for notifications carries its positions in
      // the subscription too: saving or removing one updates the same
      // rows, and a failed update leaves the saved position where it was.
      // A synced account's subscription follows its rows instead.
      final repertoire = ref.read(myRepertoireProvider(arg));
      if (repertoire.star == RepertoireStarChoice.notify &&
          !_sync.alertsFollowSync) {
        final account = arg;
        if (account == null) throw StateError('No repertoire account');
        await ref.read(repertoireAlertWriterProvider)(
          account,
          repertoireMatchOf(openings: repertoire.openings, positions: next),
          repertoire.filters,
        );
      }
      state = List.unmodifiable(next);
      // The star comes off with the last entry, as it does for openings.
      if (repertoire.star != RepertoireStarChoice.off &&
          repertoire.openings.isEmpty &&
          next.isEmpty) {
        await ref
            .read(myRepertoireProvider(arg).notifier)
            .setStar(RepertoireStarChoice.off);
      }
      return true;
    } catch (_) {
      if (savedLocally) {
        try {
          await prefs.setString(_key, encodeRepertoirePositions(state));
        } catch (_) {
          // Keep the previous visible state rather than claiming the
          // alert change succeeded.
        }
      }
      return false;
    } finally {
      _writing = false;
    }
  }
}
